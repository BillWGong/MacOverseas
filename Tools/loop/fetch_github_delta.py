#!/usr/bin/env python3
"""Zero-token incremental GitHub Issues/PRs + local manual inbox fetcher for MacOverseas Loop 1."""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

DEFAULT_REPO = "yushu-ing/MacOverseas"
DEFAULT_STATE_DIR = Path.home() / ".yushu" / "macoverseas-loop"

HIGH_RISK_PREFIXES = (
    "Helper/",
    "Vendor/enableMacosAI/",
)
HIGH_RISK_FILES = {
    "Sources/BuiltInEngines.swift",
    "Sources/NetworkProber.swift",
    "Sources/AIHandoff.swift",
    "Entitlements.plist",
    "Info.plist",
    "build.sh",
    "Tools/package.sh",
}


def utc_now_iso() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def load_json(path: Path, default: Any) -> Any:
    if not path.exists():
        return default
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except Exception:
        return default


def save_json(path: Path, data: Any) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(path.suffix + ".tmp")
    tmp.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    tmp.replace(path)


def gh_api(endpoint: str) -> Any:
    proc = subprocess.run(
        ["gh", "api", endpoint],
        capture_output=True,
        text=True,
        timeout=30,
    )
    if proc.returncode != 0:
        raise RuntimeError(f"gh api {endpoint} failed ({proc.returncode}): {proc.stderr.strip()}")
    return json.loads(proc.stdout)


def is_high_risk_path(file_path: str) -> bool:
    if file_path in HIGH_RISK_FILES:
        return True
    return any(file_path.startswith(prefix) for prefix in HIGH_RISK_PREFIXES)


def load_blacklist(state_dir: Path) -> dict[str, dict[str, Any]]:
    raw = load_json(state_dir / "blacklist.json", {"github_users": {}})
    users = raw.get("github_users", {})
    return {k.lower(): v for k, v in users.items() if isinstance(k, str)}


def parse_manual_inbox(state_dir: Path) -> tuple[str, list[dict[str, Any]]]:
    inbox_path = state_dir / "manual-inbox.md"
    if not inbox_path.exists():
        return "", []
    content = inbox_path.read_text(encoding="utf-8")
    digest = hashlib.sha256(content.encode("utf-8")).hexdigest()
    # Mask multiline HTML comments while preserving line numbers
    stripped = re.sub(
        r"<!--.*?-->",
        lambda m: "\n" * m.group(0).count("\n"),
        content,
        flags=re.S,
    )
    items: list[dict[str, Any]] = []
    for idx, line in enumerate(stripped.splitlines(), start=1):
        m = re.match(r"^\s*-\s*\[\s\]\s+(.+?)\s*$", line)
        if m:
            text = m.group(1).strip()
            if text:
                items.append({"line": idx, "text": text})
    return digest, items


def run_check(repo: str, state_dir: Path) -> int:
    cursor_path = state_dir / "github-cursor.json"
    snapshot_path = state_dir / "github-pending-snapshot.json"
    cursor = load_json(
        cursor_path,
        {"issues": {}, "prs": {}, "manual_inbox_sha256": "", "last_checked_at": None},
    )
    blacklist = load_blacklist(state_dir)

    errors: list[str] = []
    changed_issues: list[dict[str, Any]] = []
    changed_prs: list[dict[str, Any]] = []
    next_issues_state: dict[str, Any] = {}
    next_prs_state: dict[str, Any] = {}

    try:
        open_items = gh_api(f"repos/{repo}/issues?state=open&per_page=100")
    except Exception as exc:
        print(
            json.dumps(
                {
                    "ok": False,
                    "repo": repo,
                    "checked_at": utc_now_iso(),
                    "has_updates": False,
                    "error": str(exc),
                },
                ensure_ascii=False,
                indent=2,
            )
        )
        return 1

    prev_issues = cursor.get("issues", {})
    prev_prs = cursor.get("prs", {})

    for item in open_items:
        num = str(item["number"])
        is_pr = "pull_request" in item
        author = (item.get("user") or {}).get("login", "unknown")
        bl_entry = blacklist.get(author.lower())
        updated_at = item.get("updated_at", "")
        comments_count = int(item.get("comments", 0))
        labels = [lb.get("name", "") for lb in item.get("labels", []) if isinstance(lb, dict)]

        if not is_pr:
            curr_sig = {
                "updated_at": updated_at,
                "comments_count": comments_count,
                "title": item.get("title", ""),
            }
            next_issues_state[num] = curr_sig
            prev_sig = prev_issues.get(num)
            if (
                prev_sig is None
                or prev_sig.get("updated_at") != updated_at
                or prev_sig.get("comments_count") != comments_count
            ):
                comments: list[dict[str, Any]] = []
                if comments_count > 0:
                    try:
                        raw_comments = gh_api(f"repos/{repo}/issues/{num}/comments?per_page=30")
                        for c in raw_comments[-10:]:
                            comments.append(
                                {
                                    "id": c.get("id"),
                                    "author": (c.get("user") or {}).get("login", "unknown"),
                                    "created_at": c.get("created_at"),
                                    "body": (c.get("body") or "")[:1500],
                                }
                            )
                    except Exception as exc:
                        errors.append(f"issue #{num} comments: {exc}")

                changed_issues.append(
                    {
                        "number": int(num),
                        "change_type": "new" if prev_sig is None else "updated",
                        "title": item.get("title", ""),
                        "author": author,
                        "is_blacklisted": bl_entry is not None,
                        "blacklist_reason": (bl_entry or {}).get("reason"),
                        "labels": labels,
                        "created_at": item.get("created_at"),
                        "updated_at": updated_at,
                        "url": item.get("html_url"),
                        "body": (item.get("body") or "")[:4000],
                        "comments_count": comments_count,
                        "recent_comments": comments,
                    }
                )
        else:
            prev_sig = prev_prs.get(num)
            need_detail = (
                prev_sig is None
                or prev_sig.get("updated_at") != updated_at
                or prev_sig.get("comments_count") != comments_count
            )
            if not need_detail:
                next_prs_state[num] = prev_sig
                continue

            try:
                pr_detail = gh_api(f"repos/{repo}/pulls/{num}")
            except Exception as exc:
                errors.append(f"pr #{num} detail: {exc}")
                continue

            head_sha = (pr_detail.get("head") or {}).get("sha", "")
            head_ref = (pr_detail.get("head") or {}).get("ref", "")
            head_repo = ((pr_detail.get("head") or {}).get("repo") or {}).get("full_name", "")
            review_comments_count = int(pr_detail.get("review_comments", 0))
            is_draft = bool(pr_detail.get("draft", False))
            is_loop_self_pr = head_repo.lower() == repo.lower() and head_ref.startswith("loop/")

            curr_sig = {
                "updated_at": updated_at,
                "head_sha": head_sha,
                "comments_count": comments_count,
                "review_comments_count": review_comments_count,
                "draft": is_draft,
            }
            next_prs_state[num] = curr_sig

            # Skip our own untouched loop/* Draft PRs unless someone else commented or updated them
            if is_loop_self_pr and prev_sig is None and comments_count == 0 and review_comments_count == 0:
                continue
            if (
                prev_sig is not None
                and prev_sig.get("head_sha") == head_sha
                and prev_sig.get("comments_count") == comments_count
                and prev_sig.get("review_comments_count") == review_comments_count
            ):
                continue

            changed_files: list[str] = []
            high_risk_files: list[str] = []
            try:
                raw_files = gh_api(f"repos/{repo}/pulls/{num}/files?per_page=50")
                for f in raw_files:
                    fn = f.get("filename", "")
                    if fn:
                        changed_files.append(fn)
                        if is_high_risk_path(fn):
                            high_risk_files.append(fn)
            except Exception as exc:
                errors.append(f"pr #{num} files: {exc}")

            changed_prs.append(
                {
                    "number": int(num),
                    "change_type": "new" if prev_sig is None else "updated",
                    "title": pr_detail.get("title", ""),
                    "author": author,
                    "is_blacklisted": bl_entry is not None,
                    "blacklist_reason": (bl_entry or {}).get("reason"),
                    "is_draft": is_draft,
                    "is_loop_self_pr": is_loop_self_pr,
                    "head_ref": head_ref,
                    "head_sha": head_sha,
                    "head_repo": head_repo,
                    "additions": pr_detail.get("additions", 0),
                    "deletions": pr_detail.get("deletions", 0),
                    "changed_files_count": pr_detail.get("changed_files", len(changed_files)),
                    "changed_files": changed_files[:30],
                    "touches_high_risk_paths": len(high_risk_files) > 0,
                    "high_risk_files": high_risk_files,
                    "labels": labels,
                    "updated_at": updated_at,
                    "url": pr_detail.get("html_url"),
                    "body": (pr_detail.get("body") or "")[:4000],
                    "comments_count": comments_count,
                    "review_comments_count": review_comments_count,
                }
            )

    inbox_sha, manual_items = parse_manual_inbox(state_dir)
    has_manual_updates = len(manual_items) > 0

    has_updates = bool(changed_issues or changed_prs or has_manual_updates)
    snapshot = {
        "repo": repo,
        "checked_at": utc_now_iso(),
        "issues": next_issues_state,
        "prs": next_prs_state,
        "manual_inbox_sha256": inbox_sha,
    }
    save_json(snapshot_path, snapshot)

    result = {
        "ok": True,
        "repo": repo,
        "checked_at": snapshot["checked_at"],
        "has_updates": has_updates,
        "counts": {
            "changed_issues": len(changed_issues),
            "changed_prs": len(changed_prs),
            "pending_manual_inbox_items": len(manual_items),
            "total_open_issues": len(next_issues_state),
            "total_open_prs": len(next_prs_state),
        },
        "changed_issues": changed_issues,
        "changed_prs": changed_prs,
        "manual_inbox_items": manual_items,
        "errors": errors,
    }
    print(json.dumps(result, ensure_ascii=False, indent=2))
    return 0


def run_ack(state_dir: Path) -> int:
    snapshot_path = state_dir / "github-pending-snapshot.json"
    cursor_path = state_dir / "github-cursor.json"
    if not snapshot_path.exists():
        print(json.dumps({"ok": False, "error": "No pending snapshot found; run check first."}, ensure_ascii=False))
        return 1
    snapshot = load_json(snapshot_path, {})
    cursor = {
        "repo": snapshot.get("repo", DEFAULT_REPO),
        "last_checked_at": snapshot.get("checked_at", utc_now_iso()),
        "last_acked_at": utc_now_iso(),
        "issues": snapshot.get("issues", {}),
        "prs": snapshot.get("prs", {}),
        "manual_inbox_sha256": snapshot.get("manual_inbox_sha256", ""),
    }
    save_json(cursor_path, cursor)
    print(json.dumps({"ok": True, "cursor_path": str(cursor_path), "acked_at": cursor["last_acked_at"]}, ensure_ascii=False))
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description="Incremental GitHub Issues/PRs fetcher for MacOverseas.")
    parser.add_argument("command", choices=["check", "ack"], help="check=read-only delta, ack=commit cursor")
    parser.add_argument("--repo", default=DEFAULT_REPO, help="GitHub repo in owner/name format")
    parser.add_argument("--state-dir", default=str(DEFAULT_STATE_DIR), help="Persistent local state directory")
    args = parser.parse_args()

    state_dir = Path(os.path.expanduser(args.state_dir))
    state_dir.mkdir(parents=True, exist_ok=True)
    if args.command == "check":
        return run_check(args.repo, state_dir)
    return run_ack(state_dir)


if __name__ == "__main__":
    sys.exit(main())

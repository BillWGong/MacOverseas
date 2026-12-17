#!/usr/bin/env python3
"""Feishu notification dispatcher for MacOverseas Loops.

Reads local private config from ~/.yushu/macoverseas-loop/notify-config.json (never committed).
Supports:
- mode="webhook": direct Feishu custom bot webhook (optional HMAC-SHA256 secret signing)
- mode="feishu_mcp": outputs structured im_v1_message_create parameters for the calling Agent
- mode="unconfigured": appends notification cleanly to pending-notifications.md without failing
"""

from __future__ import annotations

import argparse
import base64
import hashlib
import hmac
import json
import os
import sys
import time
import urllib.error
import urllib.request
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

DEFAULT_STATE_DIR = Path.home() / ".yushu" / "macoverseas-loop"

LEVEL_TEMPLATE = {
    "info": ("blue", "ℹ️"),
    "action_required": ("orange", "🔔"),
    "high_risk": ("red", "🚨"),
    "warning": ("yellow", "⚠️"),
}


def utc_now_iso() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def load_config(state_dir: Path) -> dict[str, Any]:
    cfg_path = state_dir / "notify-config.json"
    if not cfg_path.exists():
        return {"mode": "unconfigured"}
    try:
        return json.loads(cfg_path.read_text(encoding="utf-8"))
    except Exception:
        return {"mode": "unconfigured"}


def build_card(title: str, body: str, level: str, loop_name: str) -> dict[str, Any]:
    template, icon = LEVEL_TEMPLATE.get(level, ("blue", "ℹ️"))
    header_title = f"{icon} [{loop_name}] {title}"
    return {
        "config": {"wide_screen_mode": True},
        "header": {
            "template": template,
            "title": {"tag": "plain_text", "content": header_title},
        },
        "elements": [
            {"tag": "markdown", "content": body.strip()},
            {
                "tag": "note",
                "elements": [
                    {
                        "tag": "plain_text",
                        "content": f"MacOverseas 半自动维护 Loop · {utc_now_iso()} · 仅草稿/Draft PR，等你确认后发布",
                    }
                ],
            },
        ],
    }


def gen_webhook_sign(timestamp: str, secret: str) -> str:
    string_to_sign = f"{timestamp}\n{secret}"
    hmac_code = hmac.new(string_to_sign.encode("utf-8"), digestmod=hashlib.sha256).digest()
    return base64.b64encode(hmac_code).decode("utf-8")


def send_webhook(webhook_url: str, secret: str, card: dict[str, Any]) -> tuple[bool, str]:
    payload: dict[str, Any] = {"msg_type": "interactive", "card": card}
    if secret:
        ts = str(int(time.time()))
        payload["timestamp"] = ts
        payload["sign"] = gen_webhook_sign(ts, secret)
    data = json.dumps(payload, ensure_ascii=False).encode("utf-8")
    req = urllib.request.Request(
        webhook_url,
        data=data,
        headers={"Content-Type": "application/json; charset=utf-8"},
        method="POST",
    )
    try:
        with urllib.request.urlopen(req, timeout=15) as resp:
            resp_text = resp.read().decode("utf-8", errors="ignore")
            parsed = json.loads(resp_text) if resp_text else {}
            code = parsed.get("code", parsed.get("StatusCode", 0))
            if code != 0:
                return False, f"Feishu webhook returned code={code}: {resp_text[:300]}"
            return True, resp_text[:300]
    except urllib.error.URLError as exc:
        return False, f"HTTP error: {exc}"
    except Exception as exc:
        return False, str(exc)


def append_local_queue(state_dir: Path, title: str, body: str, level: str, loop_name: str, reason: str) -> Path:
    queue_path = state_dir / "pending-notifications.md"
    queue_path.parent.mkdir(parents=True, exist_ok=True)
    entry = (
        f"\n---\n\n"
        f"## [{utc_now_iso()}] [{loop_name}] ({level}) {title}\n\n"
        f"> 本地队列原因：{reason}\n\n"
        f"{body.strip()}\n"
    )
    with queue_path.open("a", encoding="utf-8") as f:
        f.write(entry)
    return queue_path


def main() -> int:
    parser = argparse.ArgumentParser(description="Send or queue Feishu notifications for MacOverseas Loops.")
    parser.add_argument("--title", default="MacOverseas Loop 通知", help="Notification title")
    parser.add_argument("--body", default="", help="Markdown notification body")
    parser.add_argument("--body-file", default="", help="Read notification body from file")
    parser.add_argument("--level", choices=list(LEVEL_TEMPLATE.keys()), default="action_required")
    parser.add_argument("--loop", default="MacOverseas", help="Loop tag, e.g. Loop1/Loop2/Loop3")
    parser.add_argument("--state-dir", default=str(DEFAULT_STATE_DIR))
    parser.add_argument("--test", action="store_true", help="Send a connectivity test message")
    args = parser.parse_args()

    state_dir = Path(os.path.expanduser(args.state_dir))
    state_dir.mkdir(parents=True, exist_ok=True)

    if args.test:
        title = "飞书通知连通性测试"
        body = "Mac外区伴侣（MacOverseas）自动化 Loop 飞书推送已连通！后续新 Issue/PR 草稿与巡检摘要将推送至此。"
        level = "info"
    else:
        title = args.title
        body = Path(args.body_file).read_text(encoding="utf-8") if args.body_file else args.body
        level = args.level

    if not body.strip():
        print(json.dumps({"ok": False, "error": "Notification body is empty."}, ensure_ascii=False))
        return 1

    cfg = load_config(state_dir)
    mode = (cfg.get("mode") or "unconfigured").strip().lower()
    card = build_card(title, body, level, args.loop)

    if mode == "webhook" and cfg.get("webhook_url"):
        ok, detail = send_webhook(cfg["webhook_url"], cfg.get("webhook_secret", ""), card)
        if ok:
            print(json.dumps({"ok": True, "status": "sent_webhook", "detail": detail}, ensure_ascii=False))
            return 0
        qpath = append_local_queue(state_dir, title, body, level, args.loop, f"webhook failed: {detail}")
        print(
            json.dumps(
                {
                    "ok": False,
                    "status": "webhook_failed_queued_locally",
                    "error": detail,
                    "queue_path": str(qpath),
                },
                ensure_ascii=False,
            )
        )
        return 0

    if mode == "feishu_mcp" and cfg.get("receive_id") and cfg.get("receive_id_type"):
        print(
            json.dumps(
                {
                    "ok": True,
                    "status": "dispatch_via_feishu_mcp",
                    "mcp_tool": "im_v1_message_create",
                    "mcp_arguments": {
                        "params": {"receive_id_type": cfg["receive_id_type"]},
                        "data": {
                            "receive_id": cfg["receive_id"],
                            "msg_type": "interactive",
                            "content": json.dumps(card, ensure_ascii=False),
                        },
                    },
                },
                ensure_ascii=False,
                indent=2,
            )
        )
        return 0

    qpath = append_local_queue(
        state_dir,
        title,
        body,
        level,
        args.loop,
        "notify-config.json 尚未填写 webhook_url 或 feishu_mcp receive_id",
    )
    print(
        json.dumps(
            {
                "ok": True,
                "status": "queued_locally",
                "queue_path": str(qpath),
                "hint": f"Configure {state_dir / 'notify-config.json'} to enable live Feishu push.",
            },
            ensure_ascii=False,
        )
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())

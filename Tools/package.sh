#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$ROOT/Info.plist")"
OUT_DIR="${1:-$ROOT/dist/release-$VERSION}"
mkdir -p "$OUT_DIR"

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT

APP_STAGE="$STAGE/Mac外区伴侣.app"
bash "$ROOT/build.sh" "$APP_STAGE"

ZIP_NAME="MacOverseas-${VERSION}-macOS-Universal.zip"
SHA_NAME="MacOverseas-${VERSION}-SHA256.txt"
rm -f "$OUT_DIR/$ZIP_NAME" "$OUT_DIR/$SHA_NAME"

ditto -c -k --sequesterRsrc --keepParent "$APP_STAGE" "$OUT_DIR/$ZIP_NAME"
(cd "$OUT_DIR" && shasum -a 256 "$ZIP_NAME" > "$SHA_NAME")

echo "Packaged: $OUT_DIR/$ZIP_NAME"
cat "$OUT_DIR/$SHA_NAME"

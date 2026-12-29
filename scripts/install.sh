#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
"$ROOT_DIR/scripts/build_app.sh"

pkill -x LiteShot >/dev/null 2>&1 || true
pkill -x Freeze >/dev/null 2>&1 || true
sleep 0.3

rm -rf "/Applications/LiteShot.app"
TARGET="/Applications/Freeze.app"
rm -rf "$TARGET"
cp -R "$ROOT_DIR/build/Freeze.app" "$TARGET"

echo "==> Installed to $TARGET"
echo "    Launch with: open /Applications/Freeze.app"

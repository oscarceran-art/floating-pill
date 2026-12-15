#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TEMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/floating-pill-openbot.XXXXXX")"
trap 'rm -rf "$TEMP_DIR"' EXIT

npm install --prefix "$TEMP_DIR" --no-save --package-lock=false \
    open-bot-avatar@0.5.2 esbuild@0.28.2

cp "$ROOT/Tools/open-bot-avatar-live.js" "$TEMP_DIR/entry.js"
cp "$ROOT/Resources/OpenBotAvatars/avatar-catalog.json" "$TEMP_DIR/"
cd "$TEMP_DIR"
./node_modules/.bin/esbuild entry.js \
    --bundle \
    --format=iife \
    --platform=browser \
    --target=safari15 \
    --outfile="$ROOT/Resources/OpenBotAvatars/open-bot-avatar-live.js"

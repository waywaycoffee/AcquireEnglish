#!/bin/sh
# Usage: node build.mjs && ./render.sh  (macOS Google Chrome)
cd "$(dirname "$0")"
CH="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
for f in *.html; do
  "$CH" --headless=new --disable-gpu --hide-scrollbars --force-device-scale-factor=2 \
    --window-size=390,844 --screenshot="../confirm/${f%.html}.png" "file://$PWD/$f" >/dev/null 2>&1
done

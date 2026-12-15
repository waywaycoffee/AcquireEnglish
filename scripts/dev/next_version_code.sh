#!/bin/bash
# 先锁本机，再用 GitHub 计数分支串行分配跨机器构建号。
# 参数为最低版本名，未指定或落后时自动递增 patch。
set -euo pipefail

REPO="$(cd "$(dirname "$0")/../.." && pwd)"

ADB="${ADB:-/Users/way/Library/Android/sdk/platform-tools/adb}"
PKG="com.acquire.english"
if [[ -z "${ADB_SERIAL:-}" && -x "$ADB" ]]; then
  ADB_SERIAL="$("$ADB" devices 2>/dev/null | tr -d '\r' | awk '$2=="device"{print $1; exit}')"
fi
if [[ -z "${ADB_SERIAL:-}" ]]; then
  ADB_SERIAL=""  # 没有在线设备时不带 -s，交给调用方处理
fi
LOCK_DIR="/tmp/acquireenglish-version.lock"


waited=0
while ! mkdir "$LOCK_DIR" 2>/dev/null; do
  if [[ -f "$LOCK_DIR/pid" ]] && ! kill -0 "$(cat "$LOCK_DIR/pid" 2>/dev/null)" 2>/dev/null; then
    rm -rf "$LOCK_DIR"
    continue
  fi
  waited=$(( waited + 2 ))
  if (( waited >= 300 )); then
    echo "取号锁等待超时" >&2
    exit 1
  fi
  sleep 2
done
echo $$ > "$LOCK_DIR/pid"
trap 'rm -rf "$LOCK_DIR"' EXIT

DEVICE=""
if [[ -n "$ADB_SERIAL" ]]; then
  DEVICE="$("$ADB" -s "$ADB_SERIAL" shell dumpsys package "$PKG" | tr -d '\r')"
fi
FROM_DEVICE="$(printf '%s\n' "$DEVICE" | sed -n 's/.*versionCode=\([0-9]*\).*/\1/p' | sed -n '1p')"
DEVICE_NAME="$(printf '%s\n' "$DEVICE" | sed -n 's/.*versionName=//p' | sed -n '1p')"
python3 "$REPO/scripts/dev/reserve_android_version.py" "${1:-}" "${FROM_DEVICE:-0}" "$DEVICE_NAME"

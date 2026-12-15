#!/bin/bash
# 统一版本号分配：versionCode 是本仓库的构建号，唯一权威来源。
#
# 规则：
#   - apps/mobile/version_code.txt 保存上一次分配的构建号；
#   - 每次构建先取号：next = max(文件里的号, 设备已装版本号) + 1；
#   - pubspec.yaml 写 version: <semver>+<构建号>，semver 由人按语义递增，构建号禁止手写；
#   - 禁止使用 9.9.999 / 99999 这类虚高号强行覆盖别人的安装。
#
# 用法：scripts/dev/next_version_code.sh [semver]
#   不带 semver 时沿用 pubspec 里现有的版本名。
set -eu

REPO="$(cd "$(dirname "$0")/../.." && pwd)"
MOBILE="$REPO/apps/mobile"
COUNTER="$MOBILE/version_code.txt"
ADB="${ADB:-/Users/way/Library/Android/sdk/platform-tools/adb}"
PKG="com.acquire.english"
if [[ -z "${ADB_SERIAL:-}" ]]; then
  ADB_SERIAL="$("$ADB" devices 2>/dev/null | tr -d '\r' | awk '$2=="device"{print $1; exit}')"
fi
if [[ -z "${ADB_SERIAL:-}" ]]; then
  ADB_SERIAL=""  # 没有在线设备时不带 -s，交给调用方处理
fi
LOCK_DIR="/tmp/acquireenglish-version.lock"

[[ -f "$COUNTER" ]] || echo 0 > "$COUNTER"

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

FROM_FILE="$(tr -dc '0-9' < "$COUNTER")"
FROM_FILE="${FROM_FILE:-0}"

FROM_DEVICE=0
if "$ADB" devices 2>/dev/null | tr -d "\r" | grep -q "device$"; then
  FROM_DEVICE="$("$ADB" ${ADB_SERIAL:+-s "$ADB_SERIAL"} shell dumpsys package "$PKG" 2>/dev/null | tr -d "\r" \
    | sed -n 's/.*versionCode=\([0-9]*\).*/\1/p' | head -1)"
  FROM_DEVICE="${FROM_DEVICE:-0}"
fi

BASE=$FROM_FILE
if (( FROM_DEVICE > BASE )); then BASE=$FROM_DEVICE; fi
NEXT=$(( BASE + 1 ))

echo "$NEXT" > "$COUNTER"

SEMVER="${1:-}"
if [[ -z "$SEMVER" ]]; then
  SEMVER="$(grep -m1 '^version:' "$MOBILE/pubspec.yaml" | awk '{print $2}' | cut -d+ -f1)"
fi
[[ -n "$SEMVER" ]] || SEMVER="0.2.0"

# BSD sed (macOS) needs -i ''; GNU sed (Git Bash) treats that as an empty script.
if /usr/bin/sed --version >/dev/null 2>&1; then
  /usr/bin/sed -i "s/^version: .*/version: ${SEMVER}+${NEXT}/" "$MOBILE/pubspec.yaml"
else
  /usr/bin/sed -i '' "s/^version: .*/version: ${SEMVER}+${NEXT}/" "$MOBILE/pubspec.yaml"
fi
echo "${SEMVER}+${NEXT}"

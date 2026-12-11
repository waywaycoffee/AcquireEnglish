#!/bin/bash
# 多会话并行开发时，串行化「构建 APK → 装机」这一段，避免互相覆盖产物与安装。
#
# 用法：
#   scripts/dev/apk_build_queue.sh [version]     # version 形如 0.2.503+100001
#
# 行为：
#   1. 用目录锁 /tmp/acquireenglish-apk.lock 排队，一次只允许一个会话进入；
#   2. 进入后仍会等待其他会话已在跑的 flutter build apk 结束（别的会话不一定用这把锁）；
#   3. 构建 → 把产物复制到 ~/acquireenglish-builds/ 固定命名 → 校验 versionCode；
#   4. 装机前再检查一次是否有别的新装入侵，装完回读 versionCode 确认是自己的版本。
set -euo pipefail

REPO="$(cd "$(dirname "$0")/../.." && pwd)"
MOBILE="$REPO/apps/mobile"
FLUTTER="${FLUTTER:-/Users/way/development/arm/flutter/bin/flutter}"
ADB="${ADB:-/Users/way/Library/Android/sdk/platform-tools/adb}"
AAPT="${AAPT:-/Users/way/Library/Android/sdk/build-tools/36.0.0/aapt}"
OUT_DIR="$HOME/acquireenglish-builds"
LOCK_DIR="/tmp/acquireenglish-apk.lock"
PKG="com.acquire.english"
MAX_WAIT=${MAX_WAIT:-3600}

VERSION="${1:-}"

log() { printf '[%s] %s\n' "$(date +%H:%M:%S)" "$*"; }

acquire_lock() {
  local waited=0
  while ! mkdir "$LOCK_DIR" 2>/dev/null; do
    if [[ -f "$LOCK_DIR/pid" ]] && ! kill -0 "$(cat "$LOCK_DIR/pid" 2>/dev/null)" 2>/dev/null; then
      log "清理失效锁 $(cat "$LOCK_DIR/pid" 2>/dev/null)"
      rm -rf "$LOCK_DIR"
      continue
    fi
    (( waited += 5 ))
    (( waited >= MAX_WAIT )) && { log "等待锁超时"; exit 1; }
    log "另一个会话正在构建/装机，排队等待（已等 ${waited}s）"
    sleep 5
  done
  echo $$ > "$LOCK_DIR/pid"
  trap 'rm -rf "$LOCK_DIR"' EXIT
}

wait_other_builds() {
  local waited=0
  while pgrep -f "flutter_tools.snapshot build apk" >/dev/null 2>&1; do
    (( waited += 10 ))
    (( waited >= MAX_WAIT )) && { log "等待其他构建超时"; exit 1; }
    log "检测到其他会话的 flutter build apk 在跑，等待中（已等 ${waited}s）"
    sleep 10
  done
}

acquire_lock

if [[ -n "$VERSION" ]]; then
  log "设置版本 $VERSION"
  /usr/bin/sed -i '' "s/^version: .*/version: $VERSION/" "$MOBILE/pubspec.yaml"
fi
VERSION="$(grep -m1 '^version:' "$MOBILE/pubspec.yaml" | awk '{print $2}')"
CODE="${VERSION##*+}"

wait_other_builds

log "构建 $VERSION"
( cd "$MOBILE" && "$FLUTTER" build apk --release --flavor prod --no-pub \
    --target-platform android-arm64 )

APK="$MOBILE/build/app/outputs/flutter-apk/app-prod-release.apk"
mkdir -p "$OUT_DIR"
SNAP="$OUT_DIR/acquireenglish-$VERSION.apk"
cp "$APK" "$SNAP"
BUILT_CODE="$("$AAPT" dump badging "$SNAP" | sed -n "s/.*versionCode='\([0-9]*\)'.*/\1/p" | head -1)"
log "产物已复制：$SNAP（versionCode=$BUILT_CODE）"
[[ "$BUILT_CODE" == "$CODE" ]] || { log "产物版本号与 pubspec 不一致，终止"; exit 1; }

if ! "$ADB" devices | grep -q "device$"; then
  log "没有在线设备，跳过装机"
  exit 0
fi

INSTALLED="$("$ADB" shell dumpsys package "$PKG" | sed -n 's/.*versionCode=\([0-9]*\).*/\1/p' | head -1)"
if [[ -n "$INSTALLED" && "$INSTALLED" -gt "$CODE" ]]; then
  log "设备上已是更高版本 $INSTALLED > $CODE，跳过装机（避免降级失败）"
  exit 0
fi

log "安装"
"$ADB" install -r "$SNAP" | tail -1
AFTER="$("$ADB" shell dumpsys package "$PKG" | sed -n 's/.*versionCode=\([0-9]*\).*/\1/p' | head -1)"
if [[ "$AFTER" == "$CODE" ]]; then
  log "装机完成，设备版本 $AFTER"
else
  log "装机后设备版本为 $AFTER，不是本次产物（可能被并行会话覆盖），已保留 APK：$SNAP"
  exit 2
fi
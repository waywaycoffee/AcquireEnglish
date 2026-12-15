#!/bin/bash
# 多会话并行开发时，串行化「取号 -> 构建 APK -> 装机」这一段。
#
# 用法：
#   scripts/dev/apk_build_queue.sh              # 沿用 pubspec 的版本名，自动取新构建号
#   scripts/dev/apk_build_queue.sh 0.2.504      # 指定版本名，自动取新构建号
#
# 行为：
#   1. 目录锁 /tmp/acquireenglish-apk.lock 排队，一次只允许一个会话进入；
#   2. 进锁后调 next_version_code.sh 取号（构建号 = max(仓库计数, 设备已装) + 1）；
#   3. 等别的会话在跑的 flutter build apk 结束（别人未必用这把锁）；
#   4. 构建 -> 复制到 ~/acquireenglish-builds/ -> 校验 versionCode；
#   5. 装机前后回读设备版本，被并行会话覆盖时明确报出并保留 APK。
set -eu

REPO="$(cd "$(dirname "$0")/../.." && pwd)"
MOBILE="$REPO/apps/mobile"
FLUTTER="${FLUTTER:-/Users/way/development/arm/flutter/bin/flutter}"
ADB="${ADB:-/Users/way/Library/Android/sdk/platform-tools/adb}"
AAPT="${AAPT:-/Users/way/Library/Android/sdk/build-tools/36.0.0/aapt}"
OUT_DIR="$HOME/acquireenglish-builds"
LOCK_DIR="/tmp/acquireenglish-apk.lock"
PKG="com.acquire.english"
if [[ -z "${ADB_SERIAL:-}" ]]; then
  ADB_SERIAL="$("$ADB" devices 2>/dev/null | tr -d '\r' | awk '$2=="device"{print $1; exit}')"
fi
if [[ -z "${ADB_SERIAL:-}" ]]; then
  ADB_SERIAL=""  # 没有在线设备时不带 -s，交给调用方处理
fi
MAX_WAIT=${MAX_WAIT:-3600}

SEMVER="${1:-}"

log() { printf '[%s] %s\n' "$(date +%H:%M:%S)" "$*"; }

acquire_lock() {
  local waited=0
  while ! mkdir "$LOCK_DIR" 2>/dev/null; do
    if [[ -f "$LOCK_DIR/pid" ]] && ! kill -0 "$(cat "$LOCK_DIR/pid" 2>/dev/null)" 2>/dev/null; then
      log "清理失效锁"
      rm -rf "$LOCK_DIR"
      continue
    fi
    waited=$(( waited + 5 ))
    if (( waited >= MAX_WAIT )); then log "等待锁超时"; exit 1; fi
    log "另一个会话正在构建或装机，排队等待（已等 ${waited}s）"
    sleep 5
  done
  echo $$ > "$LOCK_DIR/pid"
  trap 'rm -rf "$LOCK_DIR"' EXIT
}

wait_other_builds() {
  local waited=0
  while pgrep -f "flutter_tools.snapshot build apk" >/dev/null 2>&1; do
    waited=$(( waited + 10 ))
    if (( waited >= MAX_WAIT )); then log "等待其他构建超时"; exit 1; fi
    log "检测到其他会话的 flutter build apk 在跑，等待中（已等 ${waited}s）"
    sleep 10
  done
}

PERF_LOCK="$HOME/.acquireenglish-perf-device.lock"

# 性能跑测期间设备被独占：不构建也不装机，避免抢掉别人正在测的包。
# 需要强制覆盖时显式设 ALLOW_DURING_PERF=1。
assert_device_free() {
  if [[ -f "$PERF_LOCK" && "${ALLOW_DURING_PERF:-0}" != "1" ]]; then
    log "设备被性能跑测独占，跳过本次构建与装机："
    sed 's/^/    /' "$PERF_LOCK"
    log "跑测结束后执行 scripts/dev/perf_device_lock.sh stop；确需强制可设 ALLOW_DURING_PERF=1"
    exit 3
  fi
}

acquire_lock
assert_device_free
wait_other_builds

VERSION="$(bash "$REPO/scripts/dev/next_version_code.sh" "${SEMVER}")"
CODE="${VERSION##*+}"
log "本次构建号 ${VERSION}"

log "构建中"
# EXTRA_ARGS 可传入额外 --dart-define 等参数，例如
# EXTRA_ARGS="--dart-define=APP_UPDATE_OFF=true --dart-define=PERF_LOG=true"
# shellcheck disable=SC2086
( cd "$MOBILE" && "$FLUTTER" build apk --release --flavor prod --no-pub \
    --target-platform android-arm64 ${EXTRA_ARGS:-} )

APK="$MOBILE/build/app/outputs/flutter-apk/app-prod-release.apk"
mkdir -p "$OUT_DIR"
SNAP="$OUT_DIR/acquireenglish-${VERSION}.apk"
cp "$APK" "$SNAP"
# Windows aapt/adb do not understand a Git Bash /c/... path when path conversion is off.
native_path() {
  if command -v cygpath >/dev/null 2>&1; then
    cygpath -w "$1"
  else
    printf '%s\n' "$1"
  fi
}
SNAP_NATIVE="$(native_path "$SNAP")"
BUILT_CODE="$("$AAPT" dump badging "$SNAP_NATIVE" | sed -n "s/.*versionCode='\([0-9]*\)'.*/\1/p" | head -1)"
log "产物 ${SNAP} versionCode=${BUILT_CODE}"
if [[ "$BUILT_CODE" != "$CODE" ]]; then
  log "产物版本号与预期不一致，终止"
  exit 1
fi

assert_device_free

if ! "$ADB" devices 2>/dev/null | tr -d "\r" | grep -q "device$"; then
  log "没有在线设备，跳过装机"
  exit 0
fi

INSTALLED="$("$ADB" ${ADB_SERIAL:+-s "$ADB_SERIAL"} shell dumpsys package "$PKG" | tr -d "\r" | sed -n 's/.*versionCode=\([0-9]*\).*/\1/p' | head -1)"
if [[ -n "$INSTALLED" ]] && (( INSTALLED > CODE )); then
  log "设备已是更高版本 ${INSTALLED}，跳过装机"
  exit 0
fi

log "安装"
"$ADB" ${ADB_SERIAL:+-s "$ADB_SERIAL"} install -r "$SNAP_NATIVE" | tail -1
AFTER="$("$ADB" ${ADB_SERIAL:+-s "$ADB_SERIAL"} shell dumpsys package "$PKG" | tr -d "\r" | sed -n 's/.*versionCode=\([0-9]*\).*/\1/p' | head -1)"
if [[ "$AFTER" == "$CODE" ]]; then
  log "装机完成，设备版本 ${AFTER}"
else
  log "装机后设备版本为 ${AFTER}，不是本次产物，可能被并行会话覆盖；APK 已保留：${SNAP}"
  exit 2
fi
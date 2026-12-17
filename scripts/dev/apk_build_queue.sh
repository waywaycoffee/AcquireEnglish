#!/bin/bash
# 多会话并行开发时，串行化「取号 -> 构建 APK -> 装机」这一段。
#
# 用法：
#   ADB_SERIAL=<新地址> scripts/dev/apk_build_queue.sh --resume-install <手机硬件序列号>  # 仅续装本次已验证的本地包
#   scripts/dev/apk_build_queue.sh --publish-local   # 本地免费保护，--publish-mpaas 使用云端
#   scripts/dev/apk_build_queue.sh              # 检查 GitHub 版本并递增 patch 和构建号
#   scripts/dev/apk_build_queue.sh 0.2.504      # 指定最低版本名，自动取新构建号
#
# 行为：
#   1. 目录锁 /tmp/acquireenglish-apk.lock 排队，一次只允许一个会话进入；
#   2. 进锁后调 next_version_code.sh 取号（构建号 = max(GitHub 主线及已预留, 本地, 设备已装) + 1）；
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

# 正式发版专用；本地装机和性能测试不上传。
RELEASE_MODE=test
RESUME_SERIAL=""
if [[ "${1:-}" == "--resume-install" ]]; then
  if [[ "$#" != 2 || -z "$2" || -z "$ADB_SERIAL" ]]; then
    echo "续装需要在线设备和原手机硬件序列号" >&2
    exit 1
  fi
  RESUME_SERIAL="$2"
  shift 2
fi
if [[ -n "$RESUME_SERIAL" && $# -ne 0 ]]; then
  echo "续装不能和发布选项组合" >&2
  exit 1
fi
if [[ "${1:-}" == "--publish" ]]; then
  echo "请明确指定 --publish-local 或 --publish-mpaas，避免意外上传或降级保护" >&2
  exit 1
fi
if [[ "${1:-}" == "--publish-local" || "${1:-}" == "--publish-mpaas" ]]; then
  RELEASE_MODE="${1#--}"
  shift
  [[ -z "${EXTRA_ARGS:-}" ]] || { echo "正式发布禁止测试参数" >&2; exit 1; }
fi
if [[ "$RELEASE_MODE" == publish-mpaas ]]; then
  MPAAS_PYTHON="${MPAAS_PYTHON:-$HOME/.acquireenglish/mpaas/bin/python}"
  [[ -x "$MPAAS_PYTHON" ]] || { echo "请按 docs/APP_UPDATE_CHANNEL.md 安装发布依赖" >&2; exit 1; }
  "$MPAAS_PYTHON" "$REPO/scripts/dev/mpaas_release.py" --check
  # 不把发布凭据传给 Flutter、Gradle 或其他构建子进程。
fi
export -n MPAAS_ACCESS_KEY_ID MPAAS_ACCESS_KEY_SECRET MPAAS_SECURITY_TOKEN
SEMVER="${1:-}"
if [[ "$SEMVER" == -* || $# -gt 1 ]]; then
  echo "未知发布选项或多余参数" >&2
  exit 1
fi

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

if [[ -n "$RESUME_SERIAL" ]]; then
  # 无线调试重连可更换端口。仅续装同一工作区最近已构建的快照，不重新取号。
  VERSION="$(awk '$1 == "version:" {print $2; exit}' "$MOBILE/pubspec.yaml")"
  [[ "$VERSION" =~ ^[0-9]+[.][0-9]+[.][0-9]+[+][0-9]+$ ]] || exit 1
  CODE="${VERSION##*+}"
  SNAP="$OUT_DIR/acquireenglish-${VERSION}.apk"
  MANIFEST="$HOME/.acquireenglish-symbols/android/$VERSION/apk.sha256"
  [[ -s "$MANIFEST" && -s "$SNAP" ]] || { log "没有当前版本的完整快照"; exit 1; }
  [[ "$(shasum -a 256 "$SNAP")" == "$(cat "$MANIFEST")" ]] || { log "快照校验失败"; exit 1; }
  [[ "$("$AAPT" dump badging "$SNAP" | awk -F"'" '/^package: / {print $2; exit}')" == "$PKG" ]] || exit 1
  log "复用已校验的本地安装包 $VERSION"
else
  VERSION="$(bash "$REPO/scripts/dev/next_version_code.sh" "${SEMVER}")"
  CODE="${VERSION##*+}"
  log "本次构建号 ${VERSION}"

  # 每个版本单独保存崩溃还原资料，不随安装包或仓库分发。
  SYMBOLS="$HOME/.acquireenglish-symbols/android/$VERSION"
  (umask 077; mkdir -p "$(dirname "$SYMBOLS")"; mkdir "$SYMBOLS")
  log "构建中（Dart 混淆 + Android R8）"
  # EXTRA_ARGS 可传入额外 --dart-define 等参数，例如
  # EXTRA_ARGS="--dart-define=APP_UPDATE_OFF=true --dart-define=PERF_LOG=true"
  # shellcheck disable=SC2086
  ( cd "$MOBILE" && "$FLUTTER" build apk --release --flavor prod --no-pub \
      --target-platform android-arm64 ${EXTRA_ARGS:-} \
      --obfuscate --extra-gen-snapshot-options=--strip --split-debug-info="$SYMBOLS" )

  MAPPING="$MOBILE/build/app/outputs/mapping/prodRelease/mapping.txt"
  if [[ ! -s "$SYMBOLS/app.android-arm64.symbols" || ! -s "$MAPPING" ]]; then
    log "缺少 Dart 或 R8 符号，停止分发"
    exit 1
  fi
  cp "$MAPPING" "$SYMBOLS/mapping.txt"

  APK="$MOBILE/build/app/outputs/flutter-apk/app-prod-release.apk"
  mkdir -p "$OUT_DIR"
  SNAP="$OUT_DIR/acquireenglish-${VERSION}.apk"
  if ! python3 "$REPO/scripts/dev/apk_policy.py" "$APK"; then
    log "APK 检查失败，无法读取包或包含源码、符号文件"
    exit 1
  fi
  cp "$APK" "$SNAP"
  shasum -a 256 "$SNAP" > "$SYMBOLS/apk.sha256"
  log "崩溃还原资料：$SYMBOLS"

  # 可选：把本次 Dart 符号与 R8 mapping 上传到 Sentry，混淆后的堆栈才能还原。
  # 需要 SENTRY_AUTH_TOKEN、SENTRY_ORG、SENTRY_PROJECT 三个环境变量；
  # 未配置时直接跳过，不影响装机；上传失败也只记录，不阻塞装机。
  if [[ -n "${SENTRY_AUTH_TOKEN:-}" && -n "${SENTRY_ORG:-}" && -n "${SENTRY_PROJECT:-}" ]]; then
    log "上传 Sentry 符号（release com.acquire.english@${VERSION}）"
    if ( cd "$MOBILE" && "$FLUTTER" pub run sentry_dart_plugin \
        --sentry-define=release="com.acquire.english@${VERSION}" \
        --sentry-define=dist="${CODE}" \
        --sentry-define=symbols_path="$SYMBOLS" \
        --sentry-define=upload_sources=false ) > "$SYMBOLS/sentry-upload.log" 2>&1; then
      log "Sentry 符号上传完成"
    else
      log "Sentry 符号上传失败，详见 $SYMBOLS/sentry-upload.log（不阻塞装机）"
    fi
  else
    log "未配置 SENTRY_AUTH_TOKEN/SENTRY_ORG/SENTRY_PROJECT，跳过 Sentry 符号上传"
  fi
fi
BUILT_CODE="$("$AAPT" dump badging "$SNAP" | sed -n "s/.*versionCode='\([0-9]*\)'.*/\1/p" | head -1)"
log "产物 ${SNAP} versionCode=${BUILT_CODE}"
if [[ "$BUILT_CODE" != "$CODE" ]]; then
  log "产物版本号与预期不一致，终止"
  exit 1
fi

if [[ "$RELEASE_MODE" == publish-local ]]; then
  log "本地免费保护：Dart、R8、密钥扫描及签名校验，不上传 APK"
  SNAP="$(python3 "$REPO/scripts/dev/mpaas_release.py" "$SNAP" --provider local)"
  [[ -s "$SNAP" ]] || exit 1
  log "本地保护候选文件：$SNAP 和同目录 android-latest.json"
elif [[ "$RELEASE_MODE" == publish-mpaas ]]; then
  log "提交 mPaaS 专业版，失败时禁止回退到原包"
  SNAP="$(
    export MPAAS_ACCESS_KEY_ID MPAAS_ACCESS_KEY_SECRET MPAAS_SECURITY_TOKEN
    "$MPAAS_PYTHON" "$REPO/scripts/dev/mpaas_release.py" "$SNAP" --provider mpaas
  )"
  [[ -s "$SNAP" ]] || { log "没有经过验证的加固包"; exit 1; }
  log "官网待发布文件：$SNAP 和同目录 android-latest.json"
fi

assert_device_free

if ! "$ADB" devices 2>/dev/null | tr -d "\r" | grep -q "device$"; then
  log "没有在线设备，跳过装机"
  [[ -z "$RESUME_SERIAL" ]] || exit 1
  exit 0
fi

if [[ -n "$RESUME_SERIAL" ]]; then
  ACTUAL_SERIAL="$("$ADB" -s "$ADB_SERIAL" shell getprop ro.serialno | tr -d '\r\n')"
  [[ "$ACTUAL_SERIAL" == "$RESUME_SERIAL" ]] || { log "原手机未连接，停止续装"; exit 1; }
fi

INSTALLED="$("$ADB" ${ADB_SERIAL:+-s "$ADB_SERIAL"} shell dumpsys package "$PKG" | tr -d "\r" | sed -n 's/.*versionCode=\([0-9]*\).*/\1/p' | head -1)"
if [[ -n "$RESUME_SERIAL" ]]; then
  [[ -n "$INSTALLED" ]] || { log "未找到原安装，停止续装"; exit 1; }
  [[ "$INSTALLED" != "$CODE" ]] || { log "目标版本已经安装"; exit 0; }
fi
if [[ -n "$INSTALLED" ]] && (( INSTALLED > CODE )); then
  log "设备已是更高版本 ${INSTALLED}，跳过装机"
  exit 0
fi

log "安装"
"$ADB" ${ADB_SERIAL:+-s "$ADB_SERIAL"} install -r "$SNAP" | tail -1
AFTER="$("$ADB" ${ADB_SERIAL:+-s "$ADB_SERIAL"} shell dumpsys package "$PKG" | tr -d "\r" | sed -n 's/.*versionCode=\([0-9]*\).*/\1/p' | head -1)"
if [[ "$AFTER" == "$CODE" ]]; then
  log "装机完成，设备版本 ${AFTER}"
else
  log "装机后设备版本为 ${AFTER}，不是本次产物，可能被并行会话覆盖；APK 已保留：${SNAP}"
  exit 2
fi
#!/bin/bash
# 性能测试机占用标记：跑测期间独占设备，别的会话取到锁也不会装机。
#
# 用法：
#   scripts/dev/perf_device_lock.sh start <说明>   # 开始跑测，占住设备
#   scripts/dev/perf_device_lock.sh stop            # 跑测结束，释放
#   scripts/dev/perf_device_lock.sh status          # 查看是否被占用
#
# 标记文件：~/.acquireenglish-perf-device.lock
# apk_build_queue.sh 在构建前与装机前都会检查它，被占用时退出码 3。
set -eu

LOCK="$HOME/.acquireenglish-perf-device.lock"
CMD="${1:-status}"
shift || true

case "$CMD" in
  start)
    FORCE=0
    ARGS=()
    for a in "$@"; do
      if [[ "$a" == "--force" ]]; then FORCE=1; else ARGS+=("$a"); fi
    done
    if [[ "${#ARGS[@]}" -gt 0 ]]; then NOTE="${ARGS[*]}"; else NOTE="性能跑测"; fi
    # 已有别人在跑测：默认拒绝抢占，避免把正在测的包顶掉（之前就踩过）。
    if [[ -f "$LOCK" ]]; then
      OLD_PID=$(awk -F= '/^by_pid=/{print $2}' "$LOCK" || true)
      if [[ -n "${OLD_PID:-}" && "$OLD_PID" != "$$" ]] && kill -0 "$OLD_PID" 2>/dev/null; then
        if [[ "$FORCE" != "1" ]]; then
          echo "设备已被另一路跑测占用，拒绝抢占：" >&2
          sed 's/^/    /' "$LOCK" >&2
          echo "确认对方已结束可加 --force 覆盖：$0 start --force \"<说明>\"" >&2
          exit 4
        fi
      fi
    fi
    {
      printf 'since=%s\n' "$(date '+%Y-%m-%d %H:%M:%S')"
      printf 'by_pid=%s\n' "$$"
      printf 'note=%s\n' "$NOTE"
    } > "$LOCK"
    echo "设备已被本次跑测占用：$NOTE"
    echo "结束请执行：scripts/dev/perf_device_lock.sh stop"
    ;;
  stop)
    FORCE_STOP=0
    for a in "$@"; do [[ "$a" == "--force" ]] && FORCE_STOP=1; done
    if [[ -f "$LOCK" && "$FORCE_STOP" != "1" ]]; then
      CUR_PID=$(awk -F= '/^by_pid=/{print $2}' "$LOCK" || true)
      if [[ -n "${CUR_PID:-}" && "$CUR_PID" != "$$" ]] && kill -0 "$CUR_PID" 2>/dev/null; then
        echo "该占用属于另一路跑测（pid=$CUR_PID），未释放；确认结束可加 --force" >&2
        exit 4
      fi
    fi
    rm -f "$LOCK"
    echo "已释放设备占用"
    ;;
  status)
    if [[ -f "$LOCK" ]]; then
      echo "设备占用中："
      cat "$LOCK"
      exit 0
    fi
    echo "设备空闲"
    ;;
  *)
    echo "用法：$0 start <说明> | stop | status" >&2
    exit 2
    ;;
esac
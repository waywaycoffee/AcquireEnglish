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
    NOTE="${*:-性能跑测}"
    {
      printf 'since=%s\n' "$(date '+%Y-%m-%d %H:%M:%S')"
      printf 'by_pid=%s\n' "$$"
      printf 'note=%s\n' "$NOTE"
    } > "$LOCK"
    echo "设备已被本次跑测占用：$NOTE"
    echo "结束请执行：scripts/dev/perf_device_lock.sh stop"
    ;;
  stop)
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
#!/usr/bin/env bash
# 后台起全量归一化，已跑完则直接退出（供 cron @reboot 调用，防云主机重启断任务）。
set -u
[ -f "$HOME/.oss_env" ] && . "$HOME/.oss_env"
cd "$(dirname "$0")/../.." || exit 0
[ -f /tmp/norm_running ] && pgrep -f normalize_oss_videos.py >/dev/null && exit 0
pgrep -f normalize_oss_videos.py >/dev/null && exit 0
mkdir -p services/api/data
python3 - "$@" <<'PY'
import json, os, sys
p = "services/api/data/video_transcode_progress.json"
if not os.path.exists(p):
    sys.exit(0)
d = json.load(open(p))
print(len(d))
sys.exit(0 if len(d) < 168 else 1)
PY
[ $? -ne 0 ] && exit 0
OSS_AK="${OSS_AK:?}" OSS_SK="${OSS_SK:?}" nohup python3 tools/media/normalize_oss_videos.py --workers 2 >> /tmp/norm2.log 2>&1 &

#!/usr/bin/env bash
# V1.3: sync reco50 EN/ZH softsubs to ECS and upload to OSS (no mp4).
# Run from repo root when SSH to acquireenglish works:
#   bash tools/word_clips/sync_reco50_subs_ecs.sh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
HOST="${AE_ECS_HOST:-acquireenglish}"
REMOTE="/opt/acquireenglish"
WL="$ROOT/tools/word_clips/whitelists/reco50.json"
CACHE="$ROOT/tools/word_clips/cache/samples"

echo "==> SSH check ($HOST)"
ssh -o ConnectTimeout=20 "$HOST" 'echo OK; hostname; date -u'

echo "==> Ensure dirs + sync uploader/whitelist"
ssh "$HOST" "mkdir -p $REMOTE/tools/word_clips/whitelists $REMOTE/tools/word_clips/cache/samples/bob $REMOTE/tools/word_clips/cache/samples/volka"
rsync -avz "$ROOT/tools/word_clips/upload_whitelist_oss.py" "$HOST:$REMOTE/tools/word_clips/"
rsync -avz "$WL" "$HOST:$REMOTE/tools/word_clips/whitelists/reco50.json"

echo "==> Sync local softsubs for reco50 only"
python3 - <<PY
import json
from pathlib import Path
wl = json.loads(Path(r"$WL").read_text(encoding="utf-8"))
cache = Path(r"$CACHE")
n = 0
for r in wl:
    d = cache / r["channel"]
    for pat in (f'{r["id"]}.en*.srt', f'{r["id"]}.zh*.srt'):
        for p in sorted(d.glob(pat)):
            print(p.relative_to(cache).as_posix())
            n += 1
print(f"# {n} subtitle files", flush=True)
PY | grep -v '^#' | while read -r rel; do
  rsync -avz "$CACHE/$rel" "$HOST:$REMOTE/tools/word_clips/cache/samples/$rel"
done

echo "==> Upload subs to OSS on ECS (skip existing)"
ssh "$HOST" "cd $REMOTE && python3 tools/word_clips/upload_whitelist_oss.py \
  --whitelist tools/word_clips/whitelists/reco50.json \
  --local tools/word_clips/cache/samples \
  --env-file services/api/.env \
  --assets subs --skip-existing"

echo "==> DONE"

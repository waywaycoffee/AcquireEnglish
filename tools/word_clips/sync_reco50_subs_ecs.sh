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
LIST="$(mktemp)"
python3 - <<PY
import json
from pathlib import Path
wl = json.loads(Path(r"$WL").read_text(encoding="utf-8"))
cache = Path(r"$CACHE")
rels = []
for r in wl:
    d = cache / r["channel"]
    for pat in (f'{r["id"]}.en*.srt', f'{r["id"]}.zh*.srt'):
        for p in sorted(d.glob(pat)):
            rels.append(p.relative_to(cache).as_posix())
Path(r"$LIST").write_text("\\n".join(rels) + ("\\n" if rels else ""), encoding="utf-8")
print(f"{len(rels)} subtitle files", flush=True)
PY
rsync -avz --files-from="$LIST" -e "ssh -o ConnectTimeout=60" \
  "$CACHE/" "$HOST:$REMOTE/tools/word_clips/cache/samples/"
rm -f "$LIST"

echo "==> Upload subs to OSS on ECS (skip existing)"
ssh "$HOST" "cd $REMOTE && python3 tools/word_clips/upload_whitelist_oss.py \
  --whitelist tools/word_clips/whitelists/reco50.json \
  --local tools/word_clips/cache/samples \
  --env-file services/api/.env \
  --assets subs --skip-existing"

echo "==> DONE"

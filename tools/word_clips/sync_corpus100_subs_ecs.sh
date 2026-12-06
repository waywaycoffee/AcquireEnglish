#!/usr/bin/env bash
# V1.3: sync corpus100 EN/ZH softsubs to ECS and upload to OSS (no mp4).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
HOST="${AE_ECS_HOST:-acquireenglish}"
REMOTE="/opt/acquireenglish"
WL="$ROOT/tools/word_clips/whitelists/corpus100.json"
CACHE="$ROOT/tools/word_clips/cache/samples"

echo "==> SSH check ($HOST)"
ssh -o ConnectTimeout=60 "$HOST" 'echo OK; hostname'

echo "==> Sync uploader + whitelist"
ssh "$HOST" "mkdir -p $REMOTE/tools/word_clips/whitelists $REMOTE/tools/word_clips/cache/samples/bob $REMOTE/tools/word_clips/cache/samples/volka"
rsync -avz -e "ssh -o ConnectTimeout=60" \
  "$ROOT/tools/word_clips/upload_whitelist_oss.py" \
  "$HOST:$REMOTE/tools/word_clips/"
rsync -avz -e "ssh -o ConnectTimeout=60" \
  "$WL" "$HOST:$REMOTE/tools/word_clips/whitelists/corpus100.json"

LIST="$(mktemp)"
python3 - <<PY
import json
from pathlib import Path
wl = json.loads(Path(r"$WL").read_text(encoding="utf-8"))
cache = Path(r"$CACHE")
rels = []
missing = 0
for r in wl:
    d = cache / r["channel"]
    found = False
    for pat in (f'{r["id"]}.en*.srt', f'{r["id"]}.zh*.srt'):
        for p in sorted(d.glob(pat)):
            rels.append(p.relative_to(cache).as_posix())
            found = True
    if not found:
        missing += 1
Path(r"$LIST").write_text("\n".join(rels) + ("\n" if rels else ""), encoding="utf-8")
print(f"local_subs={len(rels)} ids_missing_srt={missing}", flush=True)
PY

rsync -avz --files-from="$LIST" -e "ssh -o ConnectTimeout=60" \
  "$CACHE/" "$HOST:$REMOTE/tools/word_clips/cache/samples/"
rm -f "$LIST"

echo "==> Upload corpus100 subs to OSS"
ssh "$HOST" "cd $REMOTE && services/api/.venv/bin/python tools/word_clips/upload_whitelist_oss.py \
  --whitelist tools/word_clips/whitelists/corpus100.json \
  --local tools/word_clips/cache/samples \
  --env-file services/api/.env \
  --assets subs --skip-existing"

echo "==> Build seeds for local corpus with srt"
ssh "$HOST" "cd $REMOTE && services/api/.venv/bin/python tools/word_clips/index_oss_samples.py \
  --dir tools/word_clips/cache/samples \
  --url-prefix misc/word_clips/samples \
  --cleared-channels bob,volka \
  --license-status cleared \
  --source-type sample_film \
  -o tools/word_clips/cache/oss_sample_seeds_corpus100.jsonl" || true

echo "==> DONE"

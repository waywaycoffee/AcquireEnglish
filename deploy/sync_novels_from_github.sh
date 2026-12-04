#!/usr/bin/env bash
# On ECS: pull latest novels from GitHub then upload to OSS.
#   bash /opt/acquireenglish/deploy/sync_novels_from_github.sh
set -euo pipefail
ROOT="${ROOT:-/opt/acquireenglish}"
cd "$ROOT"
echo "==> git pull"
git fetch origin main
git checkout main
git pull --ff-only origin main

API="$ROOT/services/api"
PY="${API}/.venv/bin/python"
if [[ ! -x "$PY" ]]; then
  PY=python3
fi

echo "==> upload novels to OSS"
cd "$API"
"$PY" "$ROOT/docs/ai漫剧/upload_novels_to_oss.py" --force
echo "==> done"

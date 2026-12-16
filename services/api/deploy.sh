#!/usr/bin/env bash
# Deploy AcquireEnglish API to Guangzhou ECS (systemd on :5200, nginx HTTPS).
#
# Usage:
#   ./deploy.sh
# Optional:
#   DEPLOY_HOST=root@8.163.45.100
#   DEPLOY_PATH=/opt/acquireenglish/services/api
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
HOST="${DEPLOY_HOST:-root@8.163.45.100}"
PATH_REMOTE="${DEPLOY_PATH:-/opt/acquireenglish/services/api}"
PUBLIC_BASE="${PUBLIC_API_BASE:-https://acquireenglish.curlhairai.com}"

echo "==> Sync app code to $HOST:$PATH_REMOTE (no --delete; keep remote-only modules)"
ssh "$HOST" "mkdir -p '$PATH_REMOTE/app/services' '$PATH_REMOTE/app/routers' '$PATH_REMOTE/data/syllabus' '$PATH_REMOTE/data'"
rsync -az \
  --exclude '.venv' \
  --exclude '__pycache__' \
  --exclude '.pytest_cache' \
  --exclude '*.db' \
  --exclude '.env' \
  --exclude 'Dockerfile' \
  --exclude 'docker-compose.yml' \
  "$ROOT/app/" "$HOST:$PATH_REMOTE/app/"
rsync -az "$ROOT/requirements.txt" "$HOST:$PATH_REMOTE/requirements.txt"

# app/services/photo_coach.py 会把仓库根 `shared/` 插进 sys.path 再 import
# aikua_photo_learning / photo_learning_corpus。少了这一步 uvicorn 直接
# ModuleNotFoundError 起不来（2026-12-04 部署时踩过一次，整站 502）。
SHARED_REMOTE="${DEPLOY_SHARED:-/opt/acquireenglish/shared}"
if [[ -d "$ROOT/../../shared" ]]; then
  echo "==> Sync repo shared/ to $HOST:SHARED_REMOTE (photo-coach, exam prompts)"
  ssh "$HOST" "mkdir -p '$SHARED_REMOTE'"
  rsync -az --exclude '__pycache__' "$ROOT/../../shared/" "$HOST:$SHARED_REMOTE/"
fi

# The admin-only cost report is generated from the private local ledger.
COST_REMOTE="${DEPLOY_COACH_COSTS:-/opt/acquireenglish/tools/coach_costs}"
ssh "$HOST" "mkdir -p '$COST_REMOTE'"
rsync -az "$ROOT/../../tools/coach_costs/"{report.py,coach_costs.py,bills-template.csv} "$HOST:$COST_REMOTE/"

# nginx serves /admin from www (not uvicorn). Keep that tree in lockstep with admin_web.
WWW_ADMIN="${DEPLOY_WWW_ADMIN:-/opt/acquireenglish/www/admin}"
echo "==> Sync admin_web to $HOST:$WWW_ADMIN (nginx public /admin)"
ssh "$HOST" "mkdir -p '$WWW_ADMIN'"
rsync -az "$ROOT/app/admin_web/" "$HOST:$WWW_ADMIN/"
if [[ -d "$ROOT/data/syllabus" ]]; then
  echo "==> Sync first-party syllabus books"
  rsync -az "$ROOT/data/syllabus/" "$HOST:$PATH_REMOTE/data/syllabus/"
fi
if [[ -f "$ROOT/data/recommended_bilibili.json" ]]; then
  echo "==> Sync curated Bilibili recommendations"
  rsync -az "$ROOT/data/recommended_bilibili.json" "$HOST:$PATH_REMOTE/data/recommended_bilibili.json"
fi
if [[ -f "$ROOT/data/youtube_education_catalog.json" ]]; then
  echo "==> Sync YouTube education catalog"
  rsync -az "$ROOT/data/youtube_education_catalog.json" "$HOST:$PATH_REMOTE/data/youtube_education_catalog.json"
fi
if [[ -f "$ROOT/data/free_trial_seeds.json" ]]; then
  echo "==> Sync permanent free-trial seed catalog"
  rsync -az "$ROOT/data/free_trial_seeds.json" "$HOST:$PATH_REMOTE/data/free_trial_seeds.json"
fi
if [[ -d "$ROOT/data/dh_scripts" ]]; then
  echo "==> Sync digital-human guided scripts"
  ssh "$HOST" "mkdir -p '$PATH_REMOTE/data/dh_scripts'"
  rsync -az "$ROOT/data/dh_scripts/" "$HOST:$PATH_REMOTE/data/dh_scripts/"
fi
if [[ -d "$ROOT/data/grammar_club" ]]; then
  echo "==> Sync grammar-club knowledge graph + curriculum knowledge"
  ssh "$HOST" "mkdir -p '$PATH_REMOTE/data/grammar_club'"
  rsync -az "$ROOT/data/grammar_club/" "$HOST:$PATH_REMOTE/data/grammar_club/"
fi
if [[ -d "$ROOT/data/vocab_test" ]]; then
  echo "==> Sync Yes/No vocab-test word pools"
  ssh "$HOST" "mkdir -p '$PATH_REMOTE/data/vocab_test'"
  rsync -az "$ROOT/data/vocab_test/" "$HOST:$PATH_REMOTE/data/vocab_test/"
fi

echo "==> restart systemd (skip pip unless FORCE_PIP=1; remote venv is py3.14 and pip may hang)"
if [[ "${FORCE_PIP:-0}" == "1" ]]; then
  ssh "$HOST" "cd '$PATH_REMOTE' && .venv/bin/pip install -q -r requirements.txt greenlet"
fi
ssh "$HOST" "systemctl restart acquireenglish-api && sleep 1 && systemctl is-active acquireenglish-api"

echo "==> Health"
ssh "$HOST" "curl -fsS http://127.0.0.1:5200/api/health && echo"
curl -fsS "$PUBLIC_BASE/api/health" && echo
echo "App API_BASE=$PUBLIC_BASE/"

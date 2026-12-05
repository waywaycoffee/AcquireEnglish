#!/usr/bin/env bash
# 把火山方舟 API Key 写进本地 / ECS 的 services/api/.env（单词闪卡插画用）。
# Usage:
#   ./deploy/set_ark_key.sh ar-xxxxxxxx                 # 只写本地
#   APPLY_ECS=1 ./deploy/set_ark_key.sh ar-xxxxxxxx      # 同时写 ECS 并重启 API
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KEY="${1:-}"
if [[ -z "$KEY" ]]; then
  echo "Usage: $0 ar-your-ark-api-key"
  exit 1
fi

write_env() {
  local file="$1"
  python3 - "$file" "$KEY" <<'PY'
import sys
from pathlib import Path

path, key = Path(sys.argv[1]), sys.argv[2]
lines, seen = [], set()
text = path.read_text(encoding="utf-8") if path.exists() else ""
for line in text.splitlines():
    if "=" in line and not line.lstrip().startswith("#"):
        name = line.split("=", 1)[0].strip()
        if name == "ARK_API_KEY":
            lines.append(f"ARK_API_KEY={key}")
            seen.add(name)
            continue
    lines.append(line)
if "ARK_API_KEY" not in seen:
    lines.append(f"ARK_API_KEY={key}")
path.write_text("\n".join(lines).rstrip() + "\n", encoding="utf-8")
print("updated", path)
PY
}

mkdir -p "$ROOT/services/api"
[[ -f "$ROOT/services/api/.env" ]] || cp "$ROOT/services/api/.env.example" "$ROOT/services/api/.env"
write_env "$ROOT/services/api/.env"

if [[ "${APPLY_ECS:-0}" == "1" ]]; then
  HOST="${DEPLOY_HOST:-root@8.163.45.100}"
  ENV_REMOTE="/opt/acquireenglish/services/api/.env"
  ssh "$HOST" "python3 - '/opt/acquireenglish/services/api/.env' '$KEY' <<'PY'
import sys
from pathlib import Path

path, key = Path(sys.argv[1]), sys.argv[2]
lines, seen = [], set()
text = path.read_text(encoding='utf-8') if path.exists() else ''
for line in text.splitlines():
    if '=' in line and not line.lstrip().startswith('#'):
        name = line.split('=', 1)[0].strip()
        if name == 'ARK_API_KEY':
            lines.append(f'ARK_API_KEY={key}')
            seen.add(name)
            continue
    lines.append(line)
if 'ARK_API_KEY' not in seen:
    lines.append(f'ARK_API_KEY={key}')
path.write_text('\n'.join(lines).rstrip() + '\n', encoding='utf-8')
print('updated', path)
PY"
  ssh "$HOST" "systemctl restart acquireenglish-api && systemctl --no-pager --lines=5 status acquireenglish-api"
  echo "ECS env: $ENV_REMOTE"
fi

#!/usr/bin/env bash
# Mac-side night monitor: keep route clean, probe SSH/API, open Aliyun console when down.
# Intended for launchd / cron while you sleep. Does NOT store secrets.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
LOG_DIR="${HOME}/Library/Logs/acquireenglish"
mkdir -p "$LOG_DIR"
LOG="$LOG_DIR/ecs-night-monitor.log"
ECS_IP="${AE_ECS_IP:-8.163.45.100}"
TS_IP="${AE_ECS_TS_IP:-100.91.187.101}"
API_URL="${AE_API_HEALTH_URL:-https://acquireenglish.curlhairai.com/api/health}"
KEY="${AE_SSH_KEY:-$HOME/.ssh/id_ed25519}"
INSTANCE_ID="${AE_ECS_INSTANCE_ID:-i-7xvhybxi640caw3qhoq4}"
REGION="${AE_ECS_REGION:-cn-guangzhou}"

_ts() { date '+%F %T'; }
_log() { echo "$(_ts) $*" | tee -a "$LOG"; }

fix_route() {
  if [[ -x "$ROOT/tools/ops/fix_ecs_ssh_route.sh" ]]; then
    # Non-interactive best-effort: only if route points at fake TUN
    local gw
    gw="$(route -n get "$ECS_IP" 2>/dev/null | awk '/gateway:/{print $2; exit}')"
    if [[ "$gw" == 198.18.* ]]; then
      _log "route via TUN ($gw) — running fix_ecs_ssh_route.sh"
      bash "$ROOT/tools/ops/fix_ecs_ssh_route.sh" || true
    else
      _log "route OK gateway=$gw"
    fi
  fi
}

probe_api() {
  local code
  code="$(curl -fsS --connect-timeout 12 --max-time 20 -o /dev/null -w '%{http_code}' "$API_URL" 2>/dev/null || echo 000)"
  echo "$code"
}

ssh_try() {
  local host="$1" timeout="$2"
  ssh -o ConnectTimeout="$timeout" -o BatchMode=yes -o StrictHostKeyChecking=accept-new \
    -i "$KEY" "root@$host" 'echo OK; uptime; systemctl is-active acquireenglish-api ssh sshd 2>/dev/null; pgrep -c -f migrate_published_series_videos_to_oss || true' 2>/dev/null
}

open_console_if_needed() {
  _log "opening Aliyun ECS console for $INSTANCE_ID"
  open -a "Google Chrome" \
    "https://ecs.console.aliyun.com/server/${INSTANCE_ID}/detail?regionId=${REGION}"
}

maybe_remote_heal() {
  # If SSH works, push/run night watchdog once
  local out
  if out="$(ssh_try "$TS_IP" 20)"; then
    _log "Tailscale SSH OK: $out"
    ssh -o ConnectTimeout=30 -o BatchMode=yes -i "$KEY" "root@$TS_IP" \
      'bash -s' <"$ROOT/tools/ops/install_ecs_ssh_night_watchdog.sh" \
      || ssh -o ConnectTimeout=30 -o BatchMode=yes -i "$KEY" "root@$TS_IP" \
        '/usr/local/sbin/ecs_ssh_night_watchdog.sh' || true
    return 0
  fi
  if out="$(ssh_try "$ECS_IP" 60)"; then
    _log "Public SSH OK: $out"
    ssh -o ConnectTimeout=90 -o BatchMode=yes -i "$KEY" "root@$ECS_IP" \
      'bash -s' <"$ROOT/tools/ops/install_ecs_ssh_night_watchdog.sh" \
      || ssh -o ConnectTimeout=90 -o BatchMode=yes -i "$KEY" "root@$ECS_IP" \
        '/usr/local/sbin/ecs_ssh_night_watchdog.sh' || true
    return 0
  fi
  _log "SSH unreachable — need console reboot/VNC"
  open_console_if_needed
  return 1
}

main() {
  _log "=== mac night monitor ==="
  fix_route
  local api
  api="$(probe_api)"
  _log "api_health=$api"
  if [[ "$api" == "200" ]] && ssh_try "$TS_IP" 15 >/dev/null 2>&1; then
    _log "healthy"
    exit 0
  fi
  maybe_remote_heal || true
  _log "=== done ==="
}

main "$@"

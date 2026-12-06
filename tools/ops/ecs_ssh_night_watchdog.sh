#!/usr/bin/env bash
# Night-shift ECS SSH / API / migrate watchdog (run ON the Guangzhou ECS as root).
# Install: bash tools/ops/install_ecs_ssh_night_watchdog.sh
# Goals:
#   - Keep sshd responsive (UseDNS off, ClientAlive, MaxStartups)
#   - Keep swap on, Tailscale up, acquireenglish-api up
#   - Resume Minecraft OSS migrate if it died mid-run
set -euo pipefail

LOG_DIR=/var/tmp/ae-ops
mkdir -p "$LOG_DIR"
LOG="$LOG_DIR/ssh-night-watchdog.log"
MIGRATE_LOG=/var/tmp/ae-media-migrate/minecraft-easy-english.log
API_DIR=/opt/acquireenglish/services/api
SLUG=minecraft-easy-english

_ts() { date '+%F %T'; }
_log() { echo "$(_ts) $*" | tee -a "$LOG"; }

harden_sshd() {
  local conf=/etc/ssh/sshd_config
  local drop=/etc/ssh/sshd_config.d/99-acquireenglish-night.conf
  mkdir -p /etc/ssh/sshd_config.d
  cat >"$drop" <<'EOF'
# AcquireEnglish night ops — keep SSH usable under load
UseDNS no
GSSAPIAuthentication no
LoginGraceTime 60
MaxStartups 50:30:100
MaxSessions 20
ClientAliveInterval 30
ClientAliveCountMax 6
TCPKeepAlive yes
EOF
  # Prefer drop-in; also force UseDNS in main if present
  if grep -qE '^#?UseDNS' "$conf"; then
    sed -i 's/^#\?UseDNS.*/UseDNS no/' "$conf"
  fi
  if systemctl is-active --quiet ssh; then
    systemctl reload ssh || systemctl restart ssh
  elif systemctl is-active --quiet sshd; then
    systemctl reload sshd || systemctl restart sshd
  fi
  _log "sshd hardened + reloaded"
}

ensure_swap() {
  if [[ -f /swapfile ]]; then
    swapon /swapfile 2>/dev/null || true
  fi
  swapon -a 2>/dev/null || true
  _log "swap: $(swapon --show --noheadings | tr '\n' ' ' || echo none)"
}

ensure_services() {
  systemctl is-active --quiet acquireenglish-api || systemctl restart acquireenglish-api || true
  systemctl is-active --quiet nginx || systemctl restart nginx || true
  systemctl is-active --quiet tailscaled || systemctl restart tailscaled || true
  # local health
  if curl -fsS --max-time 5 http://127.0.0.1:5200/api/health >/dev/null 2>&1; then
    _log "api health OK (:5200)"
  else
    _log "api health FAIL — restarting acquireenglish-api"
    systemctl restart acquireenglish-api || true
    sleep 3
    curl -fsS --max-time 8 http://127.0.0.1:5200/api/health >/dev/null 2>&1 \
      && _log "api health OK after restart" \
      || _log "api health still FAIL"
  fi
}

ensure_migrate() {
  if pgrep -f 'scripts/migrate_published_series_videos_to_oss.py' >/dev/null 2>&1; then
    _log "migrate already running: $(pgrep -af 'scripts/migrate_published_series_videos_to_oss.py' | head -1)"
    return 0
  fi
  local ready=0
  local ready_json="$API_DIR/media/course/$SLUG/oss_ready.json"
  if [[ -f "$ready_json" ]]; then
    ready="$(python3 -c "import json;print(len(json.load(open('$ready_json'))))" 2>/dev/null || echo 0)"
  fi
  if [[ "${ready:-0}" -ge 49 ]]; then
    _log "migrate complete ($ready/49) — nothing to resume"
    return 0
  fi
  if [[ ! -f "$API_DIR/scripts/migrate_published_series_videos_to_oss.py" ]]; then
    _log "migrate script missing — skip"
    return 0
  fi
  mkdir -p /var/tmp/ae-media-migrate
  _log "resume migrate ($ready/49) with --skip-existing"
  cd "$API_DIR"
  nohup env PYTHONPATH=. .venv/bin/python -u scripts/migrate_published_series_videos_to_oss.py \
    --slug "$SLUG" --skip-existing \
    --log "$MIGRATE_LOG" \
    >>/var/tmp/ae-media-migrate/minecraft-full.out 2>&1 &
  _log "migrate started pid=$!"
}

main() {
  _log "=== night watchdog tick ==="
  ensure_swap
  harden_sshd
  ensure_services
  ensure_migrate
  _log "=== tick done ==="
}

main "$@"

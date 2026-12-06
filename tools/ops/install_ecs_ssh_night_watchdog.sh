#!/usr/bin/env bash
# Install night watchdog ON ECS (must already have SSH).
# Usage (from Mac): scp + ssh 'bash -s' < this file
# Or on ECS: bash install_ecs_ssh_night_watchdog.sh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
install -m 755 "$ROOT/ecs_ssh_night_watchdog.sh" /usr/local/sbin/ecs_ssh_night_watchdog.sh

cat >/etc/systemd/system/ae-ssh-night-watchdog.service <<'EOF'
[Unit]
Description=AcquireEnglish SSH/API/migrate night watchdog (oneshot)
After=network-online.target
Wants=network-online.target

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/ecs_ssh_night_watchdog.sh
Nice=10
EOF

cat >/etc/systemd/system/ae-ssh-night-watchdog.timer <<'EOF'
[Unit]
Description=Run AcquireEnglish night watchdog every 5 minutes

[Timer]
OnBootSec=2min
OnUnitActiveSec=5min
AccuracySec=30s
Unit=ae-ssh-night-watchdog.service

[Install]
WantedBy=timers.target
EOF

systemctl daemon-reload
systemctl enable --now ae-ssh-night-watchdog.timer
# First tick immediately
systemctl start ae-ssh-night-watchdog.service || true
systemctl status ae-ssh-night-watchdog.timer --no-pager | head -20
echo "Installed. Log: /var/tmp/ae-ops/ssh-night-watchdog.log"

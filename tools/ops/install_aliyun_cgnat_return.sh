#!/usr/bin/env bash
# Install on the Guangzhou ECS. Re-inserts the nft exception after Tailscale
# rewrites filter table ts-input.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
install -m 755 "$ROOT/allow_aliyun_cgnat_return.sh" /usr/local/sbin/allow_aliyun_cgnat_return.sh

cat >/etc/systemd/system/ae-aliyun-cgnat-return.service <<'EOF'
[Unit]
Description=Allow Aliyun 100.64 return traffic past Tailscale
After=tailscaled.service network-online.target

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/allow_aliyun_cgnat_return.sh
EOF

cat >/etc/systemd/system/ae-aliyun-cgnat-return.timer <<'EOF'
[Unit]
Description=Keep Aliyun CGNAT return rule ahead of Tailscale drop

[Timer]
OnBootSec=20s
OnUnitActiveSec=1min
AccuracySec=15s
Unit=ae-aliyun-cgnat-return.service

[Install]
WantedBy=timers.target
EOF

systemctl daemon-reload
systemctl enable --now ae-aliyun-cgnat-return.timer
/usr/local/sbin/allow_aliyun_cgnat_return.sh || true
echo "installed ae-aliyun-cgnat-return.timer"

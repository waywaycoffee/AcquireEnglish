#!/usr/bin/env bash
# Diagnose / repair Aliyun OSS internal endpoint when Tailscale steals 100.64/10.
#
# Usage on API host:
#   sudo bash /opt/acquireenglish/deploy/fix_oss_internal_with_tailscale.sh
#   sudo bash /opt/acquireenglish/deploy/fix_oss_internal_with_tailscale.sh --apply-userspace
set -euo pipefail

INTERNAL_HOST="${OSS_INTERNAL_HOST:-oss-cn-guangzhou-internal.aliyuncs.com}"
ENV_FILE="${ENV_FILE:-/opt/acquireenglish/services/api/.env}"

echo "== DNS / route =="
IP="$(getent ahostsv4 "$INTERNAL_HOST" | awk '/STREAM/ {print $1; exit}')"
echo "host=$INTERNAL_HOST ip=${IP:-unresolved}"
if [[ -n "${IP:-}" ]]; then
  ip route get "$IP" || true
fi
echo "metadata route:"
ip route get 100.100.100.200 || true

echo "== TCP probe =="
python3 - <<PY
import socket, sys
host = "${INTERNAL_HOST}"
try:
    infos = socket.getaddrinfo(host, 443, type=socket.SOCK_STREAM)
    ip = infos[0][4][0]
    s = socket.create_connection((ip, 443), timeout=3)
    s.close()
    print(f"OK {host} via {ip}")
    sys.exit(0)
except Exception as e:
    print(f"FAIL {host}: {e}")
    sys.exit(1)
PY
REACHABLE=$?

if [[ "$REACHABLE" -eq 0 ]]; then
  echo "Internal OSS is reachable. Ensure .env has:"
  echo "  OSS_INTERNAL_ENDPOINT=$INTERNAL_HOST"
  if [[ -f "$ENV_FILE" ]] && ! grep -q '^OSS_INTERNAL_ENDPOINT=' "$ENV_FILE"; then
    echo "OSS_INTERNAL_ENDPOINT=$INTERNAL_HOST" >>"$ENV_FILE"
    echo "Appended OSS_INTERNAL_ENDPOINT to $ENV_FILE"
  fi
  exit 0
fi

echo
echo "Internal OSS is NOT reachable."
echo "Common cause on this host: Tailscale CGNAT 100.64/10 hijacks Aliyun VIP"
echo "(OSS internal resolves into 100.x; Tailscale also owns that range)."
echo
echo "Options:"
echo "  1) Keep OSS_INTERNAL_ENDPOINT set — API auto-falls back to public until fixed."
echo "  2) Re-run with --apply-userspace to switch Tailscale to userspace networking"
echo "     so Aliyun 100.x VIP traffic stays on eth0 (requires brief Tailscale restart)."
echo

if [[ "${1:-}" != "--apply-userspace" ]]; then
  exit 2
fi

if [[ "$(id -u)" -ne 0 ]]; then
  echo "Need root for --apply-userspace" >&2
  exit 1
fi

mkdir -p /etc/systemd/system/tailscaled.service.d
cat >/etc/systemd/system/tailscaled.service.d/userspace.conf <<'EOF'
[Service]
# Avoid claiming 100.64/10 in the kernel so Aliyun IMDS / OSS internal VIPs work.
Environment=TS_USERSPACE=1
ExecStart=
ExecStart=/usr/sbin/tailscaled --state=/var/lib/tailscale/tailscaled.state --socket=/run/tailscale/tailscaled.sock --tun=userspace-networking
EOF

systemctl daemon-reload
systemctl restart tailscaled
sleep 2
tailscale up --accept-dns=false --accept-routes=false || true
sleep 2

echo "== re-probe after userspace =="
python3 - <<PY
import socket, sys
host = "${INTERNAL_HOST}"
try:
    infos = socket.getaddrinfo(host, 443, type=socket.SOCK_STREAM)
    ip = infos[0][4][0]
    s = socket.create_connection((ip, 443), timeout=3)
    s.close()
    print(f"OK {host} via {ip}")
except Exception as e:
    print(f"STILL FAIL {host}: {e}")
    sys.exit(1)
PY

if [[ -f "$ENV_FILE" ]]; then
  if grep -q '^OSS_INTERNAL_ENDPOINT=' "$ENV_FILE"; then
    sed -i "s|^OSS_INTERNAL_ENDPOINT=.*|OSS_INTERNAL_ENDPOINT=$INTERNAL_HOST|" "$ENV_FILE"
  else
    echo "OSS_INTERNAL_ENDPOINT=$INTERNAL_HOST" >>"$ENV_FILE"
  fi
fi
systemctl restart acquireenglish-api
echo "Done. API restarted with OSS internal endpoint."

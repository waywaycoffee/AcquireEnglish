#!/usr/bin/env bash
# Bypass 肥猫云/Clash-like TUN (utun6 → 198.18.0.1) for the Guangzhou ECS public IP.
# Without this, TCP "connects" but SSH never gets a banner.
set -euo pipefail
ECS_IP="${AE_ECS_IP:-8.163.45.100}"
# Prefer current default gateway on en0
GW="$(route -n get default 2>/dev/null | awk '/gateway:/{print $2; exit}')"
GW="${GW:-172.31.8.1}"

echo "Pin $ECS_IP → gateway $GW (en0), bypassing TUN fake-ip"
osascript -e "do shell script \"route -n delete -host ${ECS_IP} 2>/dev/null; route -n add -host ${ECS_IP} ${GW}\" with administrator privileges"
route -n get "$ECS_IP" | egrep 'destination|gateway|interface' || true

echo "Probe SSH banner..."
python3 - <<PY
import socket, sys
ip = "${ECS_IP}"
s = socket.create_connection((ip, 22), timeout=10)
s.settimeout(12)
try:
    data = s.recv(128)
except Exception as e:
    print("NO BANNER:", type(e).__name__, e)
    sys.exit(2)
print("BANNER:", data[:80])
sys.exit(0 if data.startswith(b"SSH-") else 3)
PY
echo "Try: ssh acquireenglish 'hostname'"

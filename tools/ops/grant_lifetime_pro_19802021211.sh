#!/usr/bin/env bash
# Grant lifetime Pro to phone 19802021211 on ECS. Run: bash tools/ops/grant_lifetime_pro_19802021211.sh [host]
set -euo pipefail
HOST="${1:-acquireenglish}"
ssh -o BatchMode=yes -o ConnectTimeout=25 -o ServerAliveInterval=5 "$HOST" 'bash -s' <<'REMOTE'
set -euo pipefail
systemctl kill -s SIGKILL acquireenglish-api.service 2>/dev/null || true
pkill -9 -f "uvicorn .*5200" 2>/dev/null || true
sleep 1
systemctl reset-failed acquireenglish-api.service 2>/dev/null || true
systemctl start acquireenglish-api.service
for i in $(seq 1 45); do
  curl -fsS --max-time 2 http://127.0.0.1:5200/api/health >/dev/null && break
  sleep 1
done
cd /opt/acquireenglish/services/api
set -a; . ./.env; set +a
export TOKEN="$ADMIN_API_TOKEN" PHONE=19802021211
python3 - <<'PY'
import json, os, urllib.request, urllib.parse
token=os.environ["TOKEN"]; phone=os.environ["PHONE"]; base="http://127.0.0.1:5200"

def req(method, path, body=None):
    data=None if body is None else json.dumps(body).encode()
    r=urllib.request.Request(base+path, data=data, method=method, headers={"X-Admin-Token":token,"Content-Type":"application/json"})
    with urllib.request.urlopen(r, timeout=45) as resp:
        return json.loads(resp.read().decode())

data=req("GET", f"/api/admin/users?q={urllib.parse.quote(phone)}&limit=50")
items=data.get("items") or []
exact=[]
for u in items:
    digits="".join(ch for ch in str(u.get("phone") or "") if ch.isdigit())
    if digits.endswith(phone) or phone in digits:
        exact.append(u)
if not exact:
    raise SystemExit("USER_NOT_FOUND")
uid=int(exact[0]["id"])
body=req("PUT", f"/api/admin/users/{uid}/membership", {"level":"pro","lifetime":True})
ent=body.get("entitlement") or {}
print(json.dumps({"ok":True,"user_id":uid,"phone":exact[0].get("phone"),"display_name":exact[0].get("display_name"),"level":body.get("level"),"ends_at":ent.get("ends_at"),"status":ent.get("status")}, ensure_ascii=False, indent=2))
PY
REMOTE

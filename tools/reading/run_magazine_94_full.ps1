# Pull all mg_001..094 from OSS (via ECS AuthV4), then Cosy+upload until inbox pending=0.
$ErrorActionPreference = "Continue"
$Root = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$LogDir = Join-Path $Root "tmp"
New-Item -ItemType Directory -Force -Path $LogDir | Out-Null
$Log = Join-Path $LogDir "magazine_94_full.log"
$Inbox = Join-Path $Root "tools\tapbook\.work\magazines\pdf_inbox"
$ApiPy = Join-Path $Root "services\api\.venv\Scripts\python.exe"
$Pull = Join-Path $PSScriptRoot "pull_magazine_pdfs_ecs.py"
$Full = Join-Path $PSScriptRoot "run_magazine_full_batch.ps1"
$NohupLocal = Join-Path $LogDir "pull_mag_nohup.py"
$EnvFile = Join-Path $Root "services\api\.env"

function L([string]$m) {
  $line = "[{0}] {1}" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss"), $m
  [System.IO.File]::AppendAllText($Log, $line + [Environment]::NewLine, [System.Text.UTF8Encoding]::new($false))
  Write-Host $line
}

L "=== magazine 94 full start ==="

# 1) Cache DashScope locally so Cosy does not SSH for every book.
try {
  $raw = ssh -o BatchMode=yes -o ConnectTimeout=30 -o ServerAliveInterval=10 acquireenglish "grep -E '^DASHSCOPE_API_KEY=' /opt/acquireenglish/services/api/.env | head -1"
  if ($raw -match '^DASHSCOPE_API_KEY=(.+)$') {
    $val = $Matches[1].Trim().Trim('"').Trim("'")
    $env:DASHSCOPE_API_KEY = $val
    $text = if (Test-Path $EnvFile) { Get-Content $EnvFile -Raw -Encoding utf8 } else { "" }
    if ($text -notmatch '(?m)^DASHSCOPE_API_KEY=') {
      Add-Content -Path $EnvFile -Value ("DASHSCOPE_API_KEY=" + $val) -Encoding utf8
      L "wrote DASHSCOPE_API_KEY to local .env (len=$($val.Length))"
    } else {
      L "local .env already has DASHSCOPE_API_KEY"
    }
  } else {
    L "WARN: could not read DASHSCOPE_API_KEY from ECS"
  }
} catch {
  L "WARN: DashScope fetch failed: $_"
}

# 2) Nohup OSS pull on ECS (AuthV4), then scp chunks home.
L "Uploading nohup pull helper..."
@'
from pathlib import Path
import os
os.chdir("/opt/acquireenglish/services/api")
for line in Path(".env").read_text(encoding="utf-8", errors="ignore").splitlines():
    if "=" in line and not line.strip().startswith("#"):
        k, v = line.split("=", 1)
        os.environ.setdefault(k.strip(), v.strip().strip('"').strip("'"))
import oss2
auth = oss2.AuthV4(os.environ["OSS_ACCESS_KEY_ID"], os.environ["OSS_ACCESS_KEY_SECRET"])
ep = (os.environ.get("OSS_INTERNAL_ENDPOINT") or os.environ["OSS_ENDPOINT"]).strip()
if not ep.startswith("http"):
    ep = "https://" + ep
region = (os.environ.get("OSS_REGION") or "").strip()
if not region:
    host = ep.removeprefix("https://").removeprefix("http://")
    region = host.split(".", 1)[0].removeprefix("oss-")
bucket = oss2.Bucket(auth, ep, os.environ["OSS_BUCKET"].strip(), region=region, connect_timeout=30)
prefix = (os.environ.get("OSS_KEY_PREFIX") or "media").rstrip("/") + "/reading/magazines/"
inbox = Path("/tmp/mag_inbox_mg")
inbox.mkdir(parents=True, exist_ok=True)
log = Path("/tmp/mag_pull_nohup.log")
ok = fail = 0
log.write_text("START pull\n", encoding="utf-8")
for i in range(1, 95):
    name = f"mg_{i:03d}.pdf"
    dest = inbox / name
    if dest.is_file() and dest.stat().st_size > 1000:
        ok += 1
        continue
    try:
        bucket.get_object_to_file(prefix + name, str(dest))
        ok += 1
        with log.open("a", encoding="utf-8") as fh:
            fh.write(f"ok {name}\n")
    except Exception as e:
        fail += 1
        with log.open("a", encoding="utf-8") as fh:
            fh.write(f"fail {name} {e}\n")
names = sorted(p.name for p in inbox.glob("mg_*.pdf") if p.stat().st_size > 1000)
Path("/tmp/mag_pull_ready.txt").write_text(f"READY {len(names)} ok={ok} fail={fail}\n", encoding="utf-8")
with log.open("a", encoding="utf-8") as fh:
    fh.write(f"DONE {len(names)} ok={ok} fail={fail}\n")
'@ | Set-Content -Path $NohupLocal -Encoding utf8

scp -o BatchMode=yes -o ConnectTimeout=40 $NohupLocal acquireenglish:/tmp/pull_mag_nohup.py
if ($LASTEXITCODE -ne 0) { L "scp helper failed exit=$LASTEXITCODE"; exit 2 }

ssh -o BatchMode=yes -o ConnectTimeout=40 -o ServerAliveInterval=10 acquireenglish "pkill -f pull_mag_nohup.py 2>/dev/null; rm -f /tmp/mag_pull_ready.txt; nohup /opt/acquireenglish/services/api/.venv/bin/python /tmp/pull_mag_nohup.py >/tmp/mag_pull_nohup.out 2>&1 & echo STARTED"
L "ECS nohup pull started; polling ready..."

$ready = $null
for ($i = 0; $i -lt 240; $i++) {
  Start-Sleep -Seconds 15
  $ready = ssh -o BatchMode=yes -o ConnectTimeout=20 acquireenglish "cat /tmp/mag_pull_ready.txt 2>/dev/null; ls /tmp/mag_inbox_mg/mg_*.pdf 2>/dev/null | wc -l"
  L "poll $($i+1): $ready"
  if ("$ready" -match "READY") { break }
}
if ("$ready" -notmatch "READY") {
  L "ERROR: OSS pull did not finish in time"
  exit 3
}

L "Pulling PDFs to local inbox via pull_magazine_pdfs_ecs.py (tar chunks)..."
# Remote already has files; pull script will re-pull (skip existing) then tar/scp.
& $ApiPy $Pull --start 1 --end 94 --chunk-size 15 *>> $Log
L "pull_magazine_pdfs_ecs exit=$LASTEXITCODE local=$((Get-ChildItem $Inbox -Filter 'mg_*.pdf').Count)"

# 3) Full Cosy+upload loop (skip already done 001-020).
L "Starting run_magazine_full_batch -Force -SkipPull"
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $Full -Force -SkipPull
L "full batch exit=$LASTEXITCODE"
$local = (Get-ChildItem $Inbox -Filter 'mg_*.pdf').Count
L "=== finished local_pdfs=$local ==="
exit $LASTEXITCODE

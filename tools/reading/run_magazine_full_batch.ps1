# Full magazine TapBook pipeline: OCR + Edge TTS + validate + export + ECS upload.
# CosyVoice / DashScope TTS is forbidden (see gpu-split-no-cosyvoice.mdc).
# Skips books already marked done in batch_status.json. Loops until pdf_inbox has no pending PDFs.
param(
  [string]$PdfDir = "",
  [string]$VoiceEn = "en-GB-SoniaNeural",
  [string]$VoiceZh = "zh-CN-XiaoxiaoNeural",
  [int]$Concurrency = 1,
  [int]$Retries = 5,
  [int]$MaxRounds = 200,
  [switch]$SkipPull,
  [switch]$Force
)

$ErrorActionPreference = "Continue"
$Root = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
if (-not $PdfDir) {
  $PdfDir = Join-Path $Root "tools\tapbook\.work\magazines\pdf_inbox"
}
$Status = Join-Path $Root "tools\tapbook\.work\magazines\batch_status.json"
$Start = Join-Path $PSScriptRoot "start_magazine_batch.ps1"
$Pull = Join-Path $PSScriptRoot "pull_magazine_pdfs_ecs.py"
$LogDir = Join-Path $Root "tmp"
New-Item -ItemType Directory -Force -Path $LogDir | Out-Null
$Log = Join-Path $LogDir "magazine_full_batch.log"

function Write-Log([string]$msg) {
  $line = "[{0}] {1}" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss"), $msg
  [System.IO.File]::AppendAllText($Log, $line + [Environment]::NewLine, [System.Text.UTF8Encoding]::new($false))
  Write-Host $line
}

function Get-PendingCount {
  $py = Join-Path $Root "tools\tapbook\.venv-tapbook\Scripts\python.exe"
  if (-not (Test-Path $py)) { $py = "python" }
  & $py -c @"
import json, re
from pathlib import Path
inbox = Path(r'$PdfDir')
status_path = Path(r'$Status')
books = {}
if status_path.is_file():
    try:
        books = (json.loads(status_path.read_text(encoding='utf-8')).get('books') or {})
    except Exception:
        books = {}
pending = 0
for pdf in sorted(inbox.glob('mg_*.pdf')):
    base = pdf.stem
    s = re.sub(r'[^a-zA-Z0-9\u4e00-\u9fff]+', '-', base).strip('-').lower() or 'magazine'
    if not s.startswith('tap-'):
        s = 'tap-' + s
    s = s[:72]
    if (books.get(s) or {}).get('state') == 'done':
        continue
    pending += 1
print(pending)
"@
}

Write-Log "FULL magazine batch start PdfDir=$PdfDir Voice=$VoiceEn"

if (-not $SkipPull) {
  Write-Log "Pulling magazines from OSS via ECS..."
  $apiPy = Join-Path $Root "services\api\.venv\Scripts\python.exe"
  if (-not (Test-Path $apiPy)) { $apiPy = "python" }
  & $apiPy $Pull --start 1 --end 94 --chunk-size 15 *>> $Log
  Write-Log "Pull exit=$LASTEXITCODE local_pdfs=$((Get-ChildItem $PdfDir -Filter 'mg_*.pdf' -EA SilentlyContinue).Count)"
}

$round = 0
while ($round -lt $MaxRounds) {
  $round++
  $pending = [int](Get-PendingCount)
  Write-Log "Round $round pending=$pending"
  if ($pending -le 0) {
    Write-Log "All local mg_*.pdf books done."
    break
  }
  $args = @(
    "-NoProfile", "-ExecutionPolicy", "Bypass",
    "-File", $Start,
    "-PdfDir", $PdfDir,
    "-VoiceEn", $VoiceEn,
    "-VoiceZh", $VoiceZh,
    "-MaxBooks", "0",
    "-Concurrency", "$Concurrency",
    "-Retries", "$Retries",
    "-Upload"
  )
  if ($Force) { $args += "-Force" }
  Write-Log "Invoking start_magazine_batch MaxBooks=0 Upload"
  $roundOut = Join-Path $LogDir ("magazine_full_round_{0}.log" -f $round)
  & powershell.exe @args *> $roundOut
  Write-Log "start_magazine_batch exit=$LASTEXITCODE (log $roundOut)"
  Start-Sleep -Seconds 5
}

$pending = [int](Get-PendingCount)
Write-Log "FULL batch finished pending=$pending rounds=$round"
exit $(if ($pending -gt 0) { 1 } else { 0 })

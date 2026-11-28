# Start tools/reading/tts_worker.py only if none is already running.
# Used by install_tts_worker.ps1 (Startup folder). Safe on every logon.
param(
  [switch]$Foreground
)

$ErrorActionPreference = "Stop"
$Root = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
$Worker = Join-Path $Root "tools\reading\tts_worker.py"

$PyCandidates = @(
  "$env:LOCALAPPDATA\Programs\Python\Python312\python.exe",
  (Join-Path $Root "tools\subtitle\.venv\Scripts\python.exe"),
  "python"
)
$Py = $null
foreach ($c in $PyCandidates) {
  if ($c -eq "python" -or (Test-Path -LiteralPath $c)) {
    $Py = $c
    break
  }
}
if (-not $Py) { throw "No Python found for TTS worker" }
if (-not (Test-Path -LiteralPath $Worker)) { throw "Missing $Worker" }

$existing = Get-CimInstance Win32_Process -Filter "Name='python.exe'" -ErrorAction SilentlyContinue |
  Where-Object { ($_.CommandLine -as [string]) -match 'tools[\\/]reading[\\/]tts_worker\.py' }
if ($existing) {
  $pidList = ($existing | Select-Object -ExpandProperty ProcessId) -join ","
  Write-Host "TTS worker already running (PID $pidList); not starting another."
  exit 0
}

$logDir = Join-Path $Root "tmp"
New-Item -ItemType Directory -Force -Path $logDir | Out-Null
$outLog = Join-Path $logDir "reading_tts_worker.out.log"
$errLog = Join-Path $logDir "reading_tts_worker.err.log"

if ($Foreground) {
  & $Py $Worker
  exit $LASTEXITCODE
}

Start-Process -FilePath $Py -ArgumentList "`"$Worker`"" -WorkingDirectory $Root `
  -WindowStyle Minimized -RedirectStandardOutput $outLog -RedirectStandardError $errLog
Write-Host "Started reading TTS worker ($Py)"
# Start tools/reading/tts_worker.py only if none is already running.
# Used by install_tts_worker.ps1 (Startup folder). Safe on every logon.
param(
  [switch]$Foreground
)

$ErrorActionPreference = "Stop"
$Root = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
$Worker = Join-Path $Root "tools\reading\tts_worker.py"

$provider = (($env:READING_TTS_PROVIDER -as [string]) -replace '\s', '').ToLower()
if (-not $provider) { $provider = "qwen3_local" }
$env:READING_TTS_PROVIDER = $provider

$PyCandidates = @()
$qwenPy = Join-Path $Root "tools\qwen3_tts\.venv\Scripts\python.exe"
if ($provider -eq "qwen3_local" -and (Test-Path -LiteralPath $qwenPy)) {
  $PyCandidates += $qwenPy
}
$PyCandidates += @(
  $qwenPy,
  "$env:LOCALAPPDATA\Programs\Python\Python312\python.exe",
  (Join-Path $Root "tools\subtitle\.venv\Scripts\python.exe"),
  "python"
)
$Py = $null
$seen = @{}
foreach ($c in $PyCandidates) {
  if ($c -eq "python") {
    if (-not $seen["python"]) { $Py = $c; $seen["python"] = $true }
    continue
  }
  if ($seen[$c]) { continue }
  if (Test-Path -LiteralPath $c) {
    $Py = $c
    $seen[$c] = $true
    break
  }
  $seen[$c] = $true
}
if (-not $Py) { throw "No Python found for TTS worker (qwen3_local needs tools\qwen3_tts\.venv)" }
if (-not (Test-Path -LiteralPath $Worker)) { throw "Missing $Worker" }

# Match worker loops by cmdline. Torch/CUDA may spawn child pythons that still
# show tts_worker.py in CommandLine — never kill those (killing them kills the parent).
$existing = @(Get-CimInstance Win32_Process -Filter "Name='python.exe'" -ErrorAction SilentlyContinue |
  Where-Object { ($_.CommandLine -as [string]) -match 'tools[\\/]reading[\\/]tts_worker\.py' })
$workerPids = @{}
foreach ($p in $existing) { $workerPids[[int]$p.ProcessId] = $true }
$topLevel = @($existing | Where-Object {
  -not $workerPids.ContainsKey([int]$_.ParentProcessId)
})
# Prefer the Qwen3 venv worker; stop duplicate top-level interpreters only.
$preferred = @($topLevel | Where-Object {
  ($_.CommandLine -as [string]) -match 'qwen3_tts[\\/]\.venv[\\/]Scripts[\\/]python\.exe'
})
$keepers = if ($preferred.Count -gt 0) { @($preferred[0]) } else { @($topLevel | Select-Object -First 1) }
$keeperIds = @($keepers | ForEach-Object { [int]$_.ProcessId })
foreach ($proc in $topLevel) {
  if ($keeperIds -contains [int]$proc.ProcessId) { continue }
  Write-Host "Stopping duplicate TTS worker PID $($proc.ProcessId)"
  Stop-Process -Id $proc.ProcessId -Force -ErrorAction SilentlyContinue
}
$existing = @(Get-CimInstance Win32_Process -Filter "Name='python.exe'" -ErrorAction SilentlyContinue |
  Where-Object { ($_.CommandLine -as [string]) -match 'tools[\\/]reading[\\/]tts_worker\.py' })
$workerPids = @{}
foreach ($p in $existing) { $workerPids[[int]$p.ProcessId] = $true }
$topLevel = @($existing | Where-Object {
  -not $workerPids.ContainsKey([int]$_.ParentProcessId)
})
if ($topLevel) {
  $pidList = ($topLevel | Select-Object -ExpandProperty ProcessId) -join ","
  Write-Host "TTS worker already running (PID $pidList); not starting another."
  exit 0
}

$logDir = Join-Path $Root "tmp"
New-Item -ItemType Directory -Force -Path $logDir | Out-Null
$outLog = Join-Path $logDir "reading_tts_worker.out.log"
$errLog = Join-Path $logDir "reading_tts_worker.err.log"

Write-Host "READING_TTS_PROVIDER=$provider"

if ($Foreground) {
  & $Py $Worker
  exit $LASTEXITCODE
}

Start-Process -FilePath $Py -ArgumentList "`"$Worker`"" -WorkingDirectory $Root `
  -WindowStyle Minimized -RedirectStandardOutput $outLog -RedirectStandardError $errLog
Write-Host "Started reading TTS worker ($Py)"
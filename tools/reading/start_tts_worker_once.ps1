# Start tools/reading/tts_worker.py only if none is already running.
# Used by install_tts_worker.ps1 (Startup folder). Safe on every logon.
param(
  [switch]$Foreground,
  # With QWEN3_TTS_BATCH=8, one worker saturates the GPU better than two
  # contending sequential workers. Override via -Workers or READING_TTS_WORKERS.
  [int]$Workers = 0
)

$ErrorActionPreference = "Stop"
$Root = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
$Worker = Join-Path $Root "tools\reading\tts_worker.py"

$provider = (($env:READING_TTS_PROVIDER -as [string]) -replace '\s', '').ToLower()
if (-not $provider) { $provider = "qwen3_local" }
$env:READING_TTS_PROVIDER = $provider
# Prefer Tailscale; public SSH is the per-sentence latency bottleneck.
if (-not (($env:READING_TTS_SSH -as [string]).Trim())) {
  $env:READING_TTS_SSH = "acquireenglish-ts"
}
if (-not (($env:QWEN3_TTS_BATCH -as [string]).Trim())) {
  $env:QWEN3_TTS_BATCH = "12"
}
if ($Workers -le 0) {
  $fromEnv = 0
  [void][int]::TryParse(($env:READING_TTS_WORKERS -as [string]), [ref]$fromEnv)
  $Workers = if ($fromEnv -gt 0) { $fromEnv } else { 1 }
}
if ($Workers -lt 1) { $Workers = 1 }
if ($Workers -gt 3) { $Workers = 3 }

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
$running = $topLevel.Count
if ($running -ge $Workers) {
  $pidList = ($topLevel | Select-Object -ExpandProperty ProcessId) -join ","
  Write-Host "TTS workers already running ($running/$Workers; PID $pidList); not starting more."
  exit 0
}

$logDir = Join-Path $Root "tmp"
New-Item -ItemType Directory -Force -Path $logDir | Out-Null

Write-Host "READING_TTS_PROVIDER=$provider READING_TTS_SSH=$($env:READING_TTS_SSH) Workers=$Workers (have $running)"

if ($Foreground) {
  if ($Workers -ne 1) { throw "Foreground mode only supports Workers=1" }
  & $Py $Worker
  exit $LASTEXITCODE
}

$need = $Workers - $running
for ($i = 0; $i -lt $need; $i++) {
  $slot = $running + $i
  $suffix = if ($slot -eq 0) { "" } else { "$($slot + 1)" }
  $outLog = Join-Path $logDir ("reading_tts_worker{0}.out.log" -f $suffix)
  $errLog = Join-Path $logDir ("reading_tts_worker{0}.err.log" -f $suffix)
  Start-Process -FilePath $Py -ArgumentList "`"$Worker`"" -WorkingDirectory $Root `
    -WindowStyle Minimized -RedirectStandardOutput $outLog -RedirectStandardError $errLog
  Write-Host "Started reading TTS worker slot=$slot ($Py) -> $outLog"
}
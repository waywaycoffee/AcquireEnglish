# Start HKUDS DeepTutor headless server on the 5060 Ti box.
# ECS reads DEEPTUTOR_WS_URL=ws://<tailscale-ip>:<port>/ws
#
# One-time: python -m venv .venv; .\.venv\Scripts\pip install deeptutor
# Run: cd D:\AcquireEnglish\tools\deeptutor; .\start.ps1
$ErrorActionPreference = "Stop"

$Port = if ($env:DEEPTUTOR_PORT) { [int]$env:DEEPTUTOR_PORT } else { 8765 }
$HostBind = if ($env:DEEPTUTOR_HOST) { $env:DEEPTUTOR_HOST } else { "0.0.0.0" }
$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
$EnvFile = Join-Path $Root ".env"

if (Test-Path $EnvFile) {
  Get-Content $EnvFile | ForEach-Object {
    if ($_ -match '^\s*#' -or $_ -notmatch '=') { return }
    $name, $value = $_ -split '=', 2
    Set-Item -Path "env:$($name.Trim())" -Value $value.Trim()
  }
}

$venvPython = Join-Path $Root ".venv\Scripts\python.exe"
$python = if (Test-Path $venvPython) { $venvPython } else { "python" }

$deeptutor = & $python -m pip show deeptutor 2>$null
if (-not $deeptutor) {
  Write-Host "Installing deeptutor into venv (first run may take several minutes)..."
  if (-not (Test-Path $venvPython)) {
    & python -m venv (Join-Path $Root ".venv")
    $venvPython = Join-Path $Root ".venv\Scripts\python.exe"
    $python = $venvPython
  }
  & $python -m pip install -U pip deeptutor
}

Write-Host "DeepTutor listen http://${HostBind}:$Port  →  WS ws://<this-host>:$Port/ws"
Write-Host "Set on ECS: DEEPTUTOR_WS_URL=ws://<tailscale-ip>:$Port/ws"

& $python -m deeptutor serve --host $HostBind --port $Port
# Wait for any in-flight magazine batch to release the lock, then run full pipeline.
param(
  [switch]$Force,
  [switch]$SkipPull
)

$ErrorActionPreference = "Continue"
$Root = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$Lock = Join-Path $Root "tools\tapbook\.work\magazines\.worker.lock"
$Full = Join-Path $PSScriptRoot "run_magazine_full_batch.ps1"
$Log = Join-Path $Root "tmp\magazine_full_batch.log"

function Write-Log([string]$msg) {
  $line = "[{0}] {1}" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss"), $msg
  Add-Content -Path $Log -Value $line -ErrorAction SilentlyContinue
  Write-Host $line
}

Write-Log "Watcher: waiting for magazine lock to clear..."
$deadline = (Get-Date).AddHours(48)
while ((Get-Date) -lt $deadline) {
  $busy = $false
  if (Test-Path $Lock) {
    try {
      $meta = Get-Content $Lock -Raw | ConvertFrom-Json
      $pidLock = [int]$meta.pid
      if (Get-Process -Id $pidLock -ErrorAction SilentlyContinue) { $busy = $true }
      else { Remove-Item $Lock -Force -ErrorAction SilentlyContinue }
    } catch {
      # stale/unreadable lock
      Remove-Item $Lock -Force -ErrorAction SilentlyContinue
    }
  }
  $procs = Get-CimInstance Win32_Process -Filter "Name='python.exe' OR Name='powershell.exe'" -ErrorAction SilentlyContinue |
    Where-Object { $_.CommandLine -match 'magazine_tapbook_batch|magazine_generate_audio_cosy|start_magazine_batch' }
  if ($procs) { $busy = $true }
  if (-not $busy) { break }
  Start-Sleep -Seconds 30
}

Write-Log "Watcher: starting full magazine batch"
$args = @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", $Full)
if ($Force) { $args += "-Force" }
if ($SkipPull) { $args += "-SkipPull" }
& powershell.exe @args
exit $LASTEXITCODE

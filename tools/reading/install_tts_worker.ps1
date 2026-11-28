# Register + start reading TTS worker on 5060 Ti (queue from ECS).
# Production default: Qwen3-TTS on GPU (tools/qwen3_tts). DashScope CosyVoice is
# opt-in via READING_TTS_PROVIDER=dashscope.
#
#   powershell -ExecutionPolicy Bypass -File .\tools\reading\install_tts_worker.ps1
param(
  [switch]$Unregister
)

$ErrorActionPreference = "Stop"
$Root = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
$Starter = Join-Path $PSScriptRoot "start_tts_worker_once.ps1"
$TaskName = "AcquireEnglish-Reading-TTS-Worker"
$StartupDir = Join-Path $env:APPDATA "Microsoft\Windows\Start Menu\Programs\Startup"
$StartupCmd = Join-Path $StartupDir "AcquireEnglish-Reading-TTS-Worker.cmd"
$StarterPs = "powershell.exe"

if ($Unregister) {
  Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -ErrorAction SilentlyContinue
  foreach ($legacy in @(
      $StartupCmd,
      "$StartupCmd.disabled",
      (Join-Path $StartupDir "AcquireEnglish-Reading-TTS-Worker.cmd.disabled.old-livetalking-venv")
    )) {
    if (Test-Path -LiteralPath $legacy) { Remove-Item -LiteralPath $legacy -Force }
  }
  Write-Host "Unregistered $TaskName and removed Startup shortcut."
  exit 0
}

if (-not (Test-Path -LiteralPath $Starter)) { throw "Missing $Starter" }

# Persist production provider for logon / scheduled task child processes.
$currentProvider = [Environment]::GetEnvironmentVariable("READING_TTS_PROVIDER", "User")
if (-not ($currentProvider -as [string]).Trim()) {
  [Environment]::SetEnvironmentVariable("READING_TTS_PROVIDER", "qwen3_local", "User")
  Write-Host "Set user env READING_TTS_PROVIDER=qwen3_local"
}
$env:READING_TTS_PROVIDER = (($env:READING_TTS_PROVIDER -as [string]).Trim())
if (-not $env:READING_TTS_PROVIDER) { $env:READING_TTS_PROVIDER = "qwen3_local" }

# Remove legacy blind-start shortcuts (LiveTalking venv spawned a second claimer).
foreach ($legacy in @(
    "$StartupCmd.disabled",
    (Join-Path $StartupDir "AcquireEnglish-Reading-TTS-Worker.cmd.disabled.old-livetalking-venv")
  )) {
  if (Test-Path -LiteralPath $legacy) { Remove-Item -LiteralPath $legacy -Force }
}

New-Item -ItemType Directory -Force -Path $StartupDir | Out-Null
@"
@echo off
REM Single-instance guard - see tools\reading\start_tts_worker_once.ps1
REM Default: READING_TTS_PROVIDER=qwen3_local (user env). DashScope: set dashscope.
powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "$Starter"
"@ | Set-Content -Encoding ASCII $StartupCmd

$registered = $false
try {
  $action = New-ScheduledTaskAction -Execute $StarterPs -Argument `
    "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$Starter`"" `
    -WorkingDirectory $Root
  $trigger = New-ScheduledTaskTrigger -AtLogOn -User $env:USERNAME
  $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
    -StartWhenAvailable -ExecutionTimeLimit ([TimeSpan]::Zero) -MultipleInstances IgnoreNew
  $principal = New-ScheduledTaskPrincipal -UserId $env:USERNAME -LogonType Interactive -RunLevel Limited
  Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger `
    -Settings $settings -Principal $principal -Force | Out-Null
  Start-ScheduledTask -TaskName $TaskName
  $registered = $true
  Write-Host "Registered + started (ignore-new): $TaskName"
} catch {
  Write-Host "Scheduled task skipped ($($_.Exception.Message)); using Startup folder only."
}

& $Starter
Write-Host "Startup shortcut: $StartupCmd"
Write-Host "Worker claims ECS reading TTS jobs; audio lands under media/reading/tts/"
Write-Host "Provider: READING_TTS_PROVIDER=$($env:READING_TTS_PROVIDER) (DashScope: set dashscope + DASHSCOPE_API_KEY)"
Write-Host "Manual start: powershell -ExecutionPolicy Bypass -File $Starter [-Foreground]"
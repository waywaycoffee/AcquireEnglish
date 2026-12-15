# Run once as the Windows user who installed the GPU worker.
# Keep the shared Python environment used by the translation service.
$ErrorActionPreference = 'Stop'
$taskName = 'AcquireEnglish-LiveTalking'
$runner = Join-Path $PSScriptRoot 'run_livetalking_watchdog.ps1'
$launch = Join-Path $PSScriptRoot 'run_livetalking.ps1'
$python = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..\third_party\LiveTalking\.venv\Scripts\python.exe'))
$startup = Join-Path ([Environment]::GetFolderPath('Startup')) "$taskName.cmd"
$task = Get-ScheduledTask -TaskName $taskName -TaskPath '\' -ErrorAction SilentlyContinue
if ($task) {
  $argsText = $task.Actions.Arguments -join ' '
  if ($argsText -notlike "*$runner*" -and $argsText -notlike "*$launch*") {
    throw 'Task belongs to a different installation. No change made.'
  }
  $task | Disable-ScheduledTask | Out-Null
  if ($task.State -eq 'Running') { $task | Stop-ScheduledTask }
}
if (Test-Path -LiteralPath $startup) {
  $cmd = Get-Content -Raw -LiteralPath $startup
  if ($cmd -like "*$runner*" -or $cmd -like "*$launch*") {
    Move-Item -LiteralPath $startup -Destination (Join-Path $env:LOCALAPPDATA "$taskName.cmd.disabled")
  } else { throw 'Startup file belongs to a different installation.' }
}
Get-CimInstance Win32_Process | Where-Object {
  $_.ProcessId -ne $PID -and $_.Name -in @('powershell.exe','pwsh.exe') -and
  ($_.CommandLine -like "*$runner*" -or $_.CommandLine -like "*$launch*")
} | ForEach-Object { Stop-Process -Id $_.ProcessId }
Start-Sleep -Seconds 2
Get-CimInstance Win32_Process | Where-Object {
  $_.ExecutablePath -eq $python -and $_.CommandLine -match 'app\.py\s+--transport\s+webrtc\b' -and
  $_.CommandLine -match '--listenport\s+8010\b'
} | ForEach-Object { Stop-Process -Id $_.ProcessId }
Start-Sleep -Seconds 2
if (Get-NetTCPConnection -LocalPort 8010 -State Listen -ErrorAction SilentlyContinue) {
  throw 'Port 8010 is still active. Check the owning process manually.'
}
Write-Host 'Project startup disabled. No listener on 8010. Translation environment preserved.'

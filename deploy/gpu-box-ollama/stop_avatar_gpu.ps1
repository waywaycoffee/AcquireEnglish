# Stop realtime/dynamic digital-human GPU processes on 5060 Ti.
# Keep: Qwen2.5-3B :11434 (subtitle translate), ComfyUI if you need it elsewhere.
# Run in PowerShell on the GPU Windows machine.

$ErrorActionPreference = 'SilentlyContinue'

function Stop-PortListeners([int[]]$Ports) {
  foreach ($p in $Ports) {
    Get-NetTCPConnection -LocalPort $p -State Listen -ErrorAction SilentlyContinue |
      Select-Object -ExpandProperty OwningProcess -Unique |
      ForEach-Object {
        Write-Host "Stopping PID $_ (port $p)"
        Stop-Process -Id $_ -Force -ErrorAction SilentlyContinue
      }
  }
}

Write-Host 'Stopping LiveTalking (:8010) and LiveKit (:8081 / :7880)...'
Stop-PortListeners @(8010, 8081, 7880, 7881)

# Scheduled tasks often keep LiveKit Agent alive
$tasks = @(
  'LiveKit Agent',
  'LiveKitAgent',
  'AcquireEnglish LiveKit',
  'AcquireEnglish-LiveTalking',
  'LiveTalking'
)
foreach ($name in $tasks) {
  $t = Get-ScheduledTask -TaskName $name -ErrorAction SilentlyContinue
  if ($t) {
    Write-Host "Disabling scheduled task: $name"
    Disable-ScheduledTask -TaskName $name -ErrorAction SilentlyContinue | Out-Null
    Stop-ScheduledTask -TaskName $name -ErrorAction SilentlyContinue | Out-Null
  }
}

# Common process name hints
Get-Process | Where-Object {
  $_.ProcessName -match 'livetalking|wav2lip|livekit|musetalk|ernerf|ultralight'
} | ForEach-Object {
  Write-Host "Stopping process $($_.ProcessName) PID $($_.Id)"
  Stop-Process -Id $_.Id -Force -ErrorAction SilentlyContinue
}

Start-Sleep -Seconds 1
Write-Host ''
Write-Host 'Listening check (should be empty for 8010/8081):'
Get-NetTCPConnection -LocalPort 8010,8081,7880 -State Listen -ErrorAction SilentlyContinue |
  Format-Table LocalPort, OwningProcess -AutoSize

Write-Host ''
Write-Host 'nvidia-smi after cleanup:'
nvidia-smi --query-compute-apps=pid,process_name,used_memory --format=csv
Write-Host ''
Write-Host 'Kept intentionally: :11434 Qwen2.5-3B (subtitle translate), :8188 ComfyUI (other project).'

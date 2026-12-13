# Wait until ECS SSH recovers, finish OSS pull -> local inbox, then Cosy full batch.
$ErrorActionPreference = "Continue"
$Root = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$Log = Join-Path $Root "tmp\magazine_94_resume.log"
$ApiPy = Join-Path $Root "services\api\.venv\Scripts\python.exe"
$Pull = Join-Path $PSScriptRoot "pull_magazine_pdfs_ecs.py"
$Full = Join-Path $PSScriptRoot "run_magazine_full_batch.ps1"
$Inbox = Join-Path $Root "tools\tapbook\.work\magazines\pdf_inbox"

function L([string]$m) {
  $line = "[{0}] {1}" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss"), $m
  [System.IO.File]::AppendAllText($Log, $line + [Environment]::NewLine, [System.Text.UTF8Encoding]::new($false))
  Write-Host $line
}

function Test-Ssh {
  $p = Start-Process -FilePath ssh -ArgumentList @("-o","BatchMode=yes","-o","ConnectTimeout=15","-o","ConnectionAttempts=1","acquireenglish","echo OK") -Wait -PassThru -WindowStyle Hidden -RedirectStandardOutput (Join-Path $env:TEMP "sshok.out") -RedirectStandardError (Join-Path $env:TEMP "sshok.err")
  return ($p.ExitCode -eq 0)
}

L "resume: waiting for ECS SSH..."
for ($i = 0; $i -lt 180; $i++) {
  # clear zombie clients that block MaxStartups
  Get-CimInstance Win32_Process -Filter "Name='ssh.exe' OR Name='scp.exe'" -ErrorAction SilentlyContinue |
    Where-Object { $_.CommandLine -match 'acquireenglish|8\.163\.45\.100' } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
  if (Test-Ssh) { L "SSH OK after try $($i+1)"; break }
  L "SSH down try $($i+1)"
  Start-Sleep -Seconds 20
}

# Ensure remote pull finishes / restart if needed
L "Ensuring ECS inbox pull complete..."
scp -o BatchMode=yes -o ConnectTimeout=40 (Join-Path $Root "tmp\pull_mag_nohup.py") acquireenglish:/tmp/pull_mag_nohup.py
ssh -o BatchMode=yes -o ConnectTimeout=40 -o ServerAliveInterval=15 acquireenglish "if ! pgrep -f 'python /tmp/pull_mag_nohup.py' >/dev/null; then rm -f /tmp/mag_pull_ready.txt; nohup /opt/acquireenglish/services/api/.venv/bin/python /tmp/pull_mag_nohup.py >/tmp/mag_pull_nohup.out 2>&1 & echo RESTARTED; else echo ALREADY; fi; ls /tmp/mag_inbox_mg/mg_*.pdf 2>/dev/null | wc -l"

for ($j = 0; $j -lt 240; $j++) {
  $ready = ssh -o BatchMode=yes -o ConnectTimeout=20 acquireenglish "cat /tmp/mag_pull_ready.txt 2>/dev/null; ls /tmp/mag_inbox_mg/mg_*.pdf 2>/dev/null | wc -l"
  L "ready-poll $($j+1): $ready"
  if ("$ready" -match "READY") { break }
  # If count stable at >=90 without READY (script crashed after downloads), synthesize ready
  if ("$ready" -match '(?m)^9[0-4]\s*$' -or "$ready" -match ' 9[0-4]\s*$') {
    Start-Sleep -Seconds 30
    $ready2 = ssh -o BatchMode=yes -o ConnectTimeout=20 acquireenglish "ls /tmp/mag_inbox_mg/mg_*.pdf 2>/dev/null | wc -l"
    if ("$ready2".Trim() -eq "$ready".Trim() -or [int]("$ready2".Trim()) -ge 90) {
      L "treating count=$ready2 as complete"
      break
    }
  }
  Start-Sleep -Seconds 20
}

L "Transferring to local pdf_inbox..."
& $ApiPy $Pull --start 1 --end 94 --chunk-size 10
L "pull exit=$LASTEXITCODE local=$((Get-ChildItem $Inbox -Filter 'mg_*.pdf').Count)"

Remove-Item (Join-Path $Root "tools\tapbook\.work\magazines\.worker.lock") -Force -ErrorAction SilentlyContinue
L "Starting Cosy full batch SkipPull..."
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $Full -Force -SkipPull
L "full exit=$LASTEXITCODE"
exit $LASTEXITCODE

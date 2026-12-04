# Start Qwen3.6-27B on 7900 XTX with REDUCED GPU load (anti driver-drop).
# Defaults intentionally leave headroom: partial offload, small batches, no flash-attn.
$ErrorActionPreference = "Continue"
$work = Split-Path -Parent $MyInvocation.MyCommand.Path
$log = Join-Path $work "llama_server_8080.log"
$err = Join-Path $work "llama_server_8080.err.log"
$pidFile = Join-Path $work "llama_server_8080.pid.txt"

$exe = if ($env:AE_LLAMA_EXE) { $env:AE_LLAMA_EXE } else { "C:\Users\Administrator\llama-hip-b9010\llama-server.exe" }
$model = if ($env:AE_GGUF) { $env:AE_GGUF } else { "C:\Users\Administrator\Downloads\Qwen3.6-27B-Q4_K_M.gguf" }
$port = if ($env:AE_LLAMA_PORT) { [int]$env:AE_LLAMA_PORT } else { 8080 }

# Gentle knobs (override via env)
# 实测 ngl=36 仍会一请求就 PHANTOM；默认再砍到更保守
$ngl = if ($env:AE_NGL) { [int]$env:AE_NGL } else { 16 }          # 少量层上 GPU；其余 CPU
$ctx = if ($env:AE_CTX) { [int]$env:AE_CTX } else { 6144 }
$batch = if ($env:AE_BATCH) { [int]$env:AE_BATCH } else { 128 }
$ubatch = if ($env:AE_UBATCH) { [int]$env:AE_UBATCH } else { 64 }
$threads = if ($env:AE_THREADS) { [int]$env:AE_THREADS } else { 8 }

if (-not (Test-Path $exe)) { throw "llama-server missing: $exe" }
if (-not (Test-Path $model)) { throw "GGUF missing: $model" }

# Stop previous server on this port if we own the pid file
if (Test-Path $pidFile) {
  $old = (Get-Content $pidFile -ErrorAction SilentlyContinue | Select-String 'pid=(\d+)').Matches.Groups[1].Value
  if ($old) { Stop-Process -Id ([int]$old) -Force -ErrorAction SilentlyContinue }
}
Get-CimInstance Win32_Process | Where-Object {
  $_.Name -eq 'llama-server.exe' -and $_.CommandLine -match "--port $port"
} | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
Start-Sleep -Seconds 2

$args = @(
  "-m", $model,
  "--port", "$port",
  "--host", "127.0.0.1",
  "-ngl", "$ngl",
  "-c", "$ctx",
  "-b", "$batch",
  "-ub", "$ubatch",
  "-t", "$threads",
  "-fa", "off",
  "-np", "1"
)

"==== $(Get-Date -Format o) gentle llama-server ngl=$ngl ctx=$ctx b=$batch ub=$ubatch ====" |
  Set-Content -Path $log -Encoding UTF8
"" | Set-Content -Path $err -Encoding UTF8

$p = Start-Process -FilePath $exe -ArgumentList $args `
  -RedirectStandardOutput $log -RedirectStandardError $err `
  -WindowStyle Hidden -PassThru

# Lower process priority so GPU/CPU contention is less aggressive
try {
  $proc = Get-Process -Id $p.Id
  $proc.PriorityClass = "BelowNormal"
} catch {}

@"
pid=$($p.Id)
port=$port
ngl=$ngl
ctx=$ctx
batch=$batch
ubatch=$ubatch
threads=$threads
flash_attn=off
model=$model
mode=gentle
started=$(Get-Date -Format o)
"@ | Set-Content -Path $pidFile -Encoding UTF8

Write-Output "started_pid=$($p.Id) port=$port ngl=$ngl ctx=$ctx (gentle)"

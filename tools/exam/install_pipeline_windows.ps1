# 在 7900XTX 那台 Windows 上注册每日试卷生产线任务。
# 前提：该机器已放好仓库副本、Python 3.12+（或 services/api/.venv），并把 ECS 的 .env 关键项配好：
#   OPENLIST_BASE_URL / OPENLIST_ADMIN_USER / OPENLIST_ADMIN_PASSWORD
#   OSS_ACCESS_KEY_ID / OSS_ACCESS_KEY_SECRET / OSS_BUCKET / OSS_ENDPOINT / OSS_REGION / OSS_KEY_PREFIX
#   DASHSCOPE_API_KEY（扫描件 OCR）/ DEEPSEEK_API_KEY（拆卷）
# 用法：以管理员 PowerShell 运行
#   .\install_pipeline_windows.ps1 -Root "D:\acquireEnglish" -At 03:20
param(
    [Parameter(Mandatory = $true)][string]$Root,
    [string]$At = "03:20",
    [string]$Python = ""
)

$script = Join-Path $Root "tools\exam\exam_pipeline.py"
$config = Join-Path $Root "tools\exam\pipeline.json"
$logDir = Join-Path $Root "tmp\exam_reports"
if (-not (Test-Path $script)) { throw "找不到 $script，请确认仓库路径" }
if (-not (Test-Path $config)) { throw "找不到 $config，请先从 pipeline.example.json 复制一份并填好 roots" }
New-Item -ItemType Directory -Force -Path $logDir | Out-Null

if (-not $Python) {
    $candidates = @(
        (Join-Path $Root "services\api\.venv\Scripts\python.exe"),
        "python"
    )
    $Python = $candidates | Where-Object { $_ -eq "python" -or (Test-Path $_) } | Select-Object -First 1
}

$log = Join-Path $logDir "pipeline-scheduled.log"
$args = "`"$script`" --root `"$Root`" --config `"$config`" --to-seed"
$action = New-ScheduledTaskAction -Execute $Python -Argument $args -WorkingDirectory (Join-Path $Root "services\api")
$trigger = New-ScheduledTaskTrigger -Daily -At $At
$settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Hours 3) -RestartCount 2 -RestartInterval (New-TimeSpan -Minutes 10)
Register-ScheduledTask -TaskName "AcquireEnglish-ExamPipeline" -Action $action -Trigger $trigger -Settings $settings -Description "每日从百度网盘扒取试卷并入库" -Force | Out-Null

Write-Host "已注册计划任务 AcquireEnglish-ExamPipeline，每天 $At 运行。"
Write-Host "立即试跑一次（前台，便于看日志）："
Write-Host "  & `"$Python`" $args"

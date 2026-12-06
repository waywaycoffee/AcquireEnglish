$ErrorActionPreference = "Continue"
Set-Location "C:\Users\Administrator\acquireEnglish"
$py = "tools\subtitle\.venv\Scripts\python.exe"
$script = "tools\subtitle\backfill_oss_missing_subs.py"
$model = "ae-qwen3:8b-q5km"

Write-Output "[$(Get-Date -Format 'HH:mm:ss')] START see_talk remainder"
& $py -u -X utf8 $script --package see_talk --llm-model $model 2>&1 | Tee-Object -FilePath tools\subtitle\.backfill-see_talk.log -Append

Write-Output "[$(Get-Date -Format 'HH:mm:ss')] START walk+minecraft"
& $py -u -X utf8 $script --package walk,minecraft-easy-english --llm-model $model 2>&1 | Tee-Object -FilePath tools\subtitle\.backfill-walk-minecraft.log -Append

Write-Output "[$(Get-Date -Format 'HH:mm:ss')] ALL DONE"

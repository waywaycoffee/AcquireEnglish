# 顺序下载 CUDA 轮子（断点续传 + 大小校验），供离线 pip 安装使用
$ErrorActionPreference = 'Continue'
Set-Location C:\Users\Administrator\acquireEnglish
$dir = 'tools\subtitle\wheels'

$targets = @(
  @{ name = 'nvidia_cublas_cu12-12.9.2.10-py3-none-win_amd64.whl'; json = 'cublas.json' },
  @{ name = 'nvidia_cudnn_cu12-9.28.1.4-py3-none-win_amd64.whl'; json = 'cudnn.json' },
  @{ name = 'nvidia_cuda_nvrtc_cu12-12.9.86-py3-none-win_amd64.whl'; json = 'nvrtc.json' }
)

foreach ($t in $targets) {
  $dest = Join-Path $dir $t.name
  $j = Get-Content (Join-Path $dir $t.json) -Raw | ConvertFrom-Json
  $w = $j.urls | Where-Object { $_.filename -eq $t.name } | Select-Object -First 1
  $expected = [int64]$w.size
  for ($i = 1; $i -le 60; $i++) {
    $have = 0
    if (Test-Path $dest) { $have = (Get-Item $dest).Length }
    if ($have -eq $expected) { break }
    & curl.exe --retry 10 --retry-all-errors --retry-delay 2 --max-time 7200 -C - -s -o $dest $w.url
    Start-Sleep -Seconds 2
    $now = 0
    if (Test-Path $dest) { $now = (Get-Item $dest).Length }
    Write-Output "$($t.name) $([math]::Round($now/1MB,1))/$( [math]::Round($expected/1MB,1))MB attempt=$i"
    if ($now -eq $expected) { break }
  }
}
Write-Output 'DOWNLOAD-DONE'
Get-ChildItem $dir -Filter *.whl | Select-Object Name,@{n='MB';e={[math]::Round($_.Length/1MB,1)}} | Format-Table -AutoSize | Out-String

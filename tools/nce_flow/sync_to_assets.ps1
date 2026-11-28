# Sync tools/nce_flow/player → apps/mobile/assets/webview/nce_player
$ErrorActionPreference = "Stop"
$root = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
if (-not (Test-Path (Join-Path $root "apps\mobile"))) {
  $root = "D:\AcquireEnglish"
}
$src = Join-Path $PSScriptRoot "player"
$dst = Join-Path $root "apps\mobile\assets\webview\nce_player"
New-Item -ItemType Directory -Force -Path $dst | Out-Null
Copy-Item -Force -Recurse "$src\*" $dst
Write-Host "Synced $src -> $dst"

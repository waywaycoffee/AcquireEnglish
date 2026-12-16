param(
    [Parameter(Mandatory=$true)][string]$Workspace,
    [string]$Archive,
    [switch]$Once
)
$ErrorActionPreference = 'Stop'
$adapters = @(Get-CimInstance Win32_VideoController | Select-Object -ExpandProperty Name)
if (-not ($adapters -match 'RX\s*7900\s*XTX')) { throw "RX 7900 XTX not found: $adapters" }
Write-Host "Host: $env:COMPUTERNAME  Display: $adapters"
$root = [System.IO.Path]::GetFullPath($Workspace)
if ($Archive) {
    if (Test-Path -LiteralPath $root) { throw 'Use an unused workspace for an import.' }
    Expand-Archive -LiteralPath $Archive -DestinationPath $root
}
if (!(Test-Path -LiteralPath "$root/control/hf1000/manifest.json")) { throw 'Missing handoff manifest' }
Push-Location (Join-Path $PSScriptRoot '../../..')
try {
    $opts = @('-X','utf8','-m','tools.corpus.factory.scene_loop','--batch','hf1000','--workspace',$root)
    if (!$Once) { $opts += '--watch' }
    if (Get-Command py.exe -ErrorAction SilentlyContinue) { & py.exe -3 @opts }
    else { & python.exe @opts }
    if ($LASTEXITCODE -ne 0) { throw "Scene loop failed ($LASTEXITCODE)" }
} finally { Pop-Location }

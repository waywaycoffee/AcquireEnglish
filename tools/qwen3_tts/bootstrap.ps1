# One-time setup: isolated venv + CUDA PyTorch + qwen-tts + model download.
$ErrorActionPreference = "Stop"
$Root = $PSScriptRoot
$Venv = Join-Path $Root ".venv"
$Models = Join-Path $Root "models"

if (-not (Test-Path $Venv)) {
    python -m venv $Venv
}

$py = Join-Path $Venv "Scripts\python.exe"
$pip = Join-Path $Venv "Scripts\pip.exe"

& $py -m pip install --upgrade pip wheel setuptools

# Large cu128 wheels (~2.8 GB); default pip timeout often fails on slow links.
$env:PIP_DEFAULT_TIMEOUT = "1800"
$pipRetry = @("--retries", "20", "--default-timeout", "1800")

# CUDA wheel first (RTX 50-series). Fall back: cu124 → cu121 → PyPI.
$torchIndexes = @(
    "https://download.pytorch.org/whl/cu128",
    "https://download.pytorch.org/whl/cu124",
    "https://download.pytorch.org/whl/cu121"
)
$torchOk = $false
foreach ($idx in $torchIndexes) {
    Write-Host "Trying torch from $idx ..."
    & $py -m pip install @pipRetry torch torchvision torchaudio --index-url $idx
    if ($LASTEXITCODE -eq 0) { $torchOk = $true; break }
}
if (-not $torchOk) {
    Write-Warning "CUDA torch wheel missing; installing default torch from PyPI."
    & $py -m pip install torch torchvision torchaudio
}

& $py -m pip install -r (Join-Path $Root "requirements.txt")

New-Item -ItemType Directory -Force -Path $Models | Out-Null
New-Item -ItemType Directory -Force -Path (Join-Path $Root "samples") | Out-Null

$env:QWEN3_TTS_MODEL_DIR = Join-Path $Models "Qwen3-TTS-12Hz-0.6B-CustomVoice"

Write-Host "Downloading Qwen3-TTS-12Hz-0.6B-CustomVoice ..."
& $py -c @"
from huggingface_hub import snapshot_download
snapshot_download(
    'Qwen/Qwen3-TTS-12Hz-0.6B-CustomVoice',
    local_dir=r'$env:QWEN3_TTS_MODEL_DIR',
)
"@

Write-Host "Bootstrap done. Run smoke test:"
Write-Host "  $($Venv)\Scripts\python.exe smoke_test.py"
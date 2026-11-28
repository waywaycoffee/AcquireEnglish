# Install TapBook Python deps on the 5060 Ti dev box (Edge TTS for audio pipeline).
$ErrorActionPreference = "Stop"
$Root = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$Tap = Join-Path $Root "tools\tapbook"
$Venv = Join-Path $Tap ".venv-tapbook"

if (-not (Test-Path $Tap "SKILL.md")) {
  git clone https://github.com/chaogevision/tapbook.git $Tap
}

if (-not (Test-Path $Venv)) {
  python -m venv $Venv
}
& "$Venv\Scripts\pip.exe" install -r (Join-Path $Tap "requirements.txt")
& "$Venv\Scripts\python.exe" -c "from importlib.metadata import version; print('edge-tts', version('edge-tts'))"
Write-Host "TapBook venv ready. See tools/reading/TAPBOOK.md"
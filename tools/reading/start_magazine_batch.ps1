# Start local scanned-magazine TapBook batch.
# Default voice: CosyVoice xunanchuan_v3.1 (许南川, bilingual male) via DashScope.
param(
  [string]$Pdf = "",
  [string]$PdfDir = "",
  [string]$VoiceEn = "xunanchuan_v3.1",
  [string]$VoiceZh = "xunanchuan_v3.1",
  [int]$MaxBooks = 1,
  [int]$Concurrency = 1,
  [int]$Retries = 5,
  [switch]$Upload,
  [switch]$Force
)

# Stop on real script errors, but do not abort when Python writes JSON diagnostics to stderr.
$ErrorActionPreference = "Continue"
$Root = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$TapVenvPy = Join-Path $Root "tools\tapbook\.venv-tapbook\Scripts\python.exe"
$Batch = Join-Path $PSScriptRoot "magazine_tapbook_batch.py"
$LogDir = Join-Path $Root "tmp"
New-Item -ItemType Directory -Force -Path $LogDir | Out-Null
$Log = Join-Path $LogDir "magazine_tapbook_batch.log"

function Test-GpuWorkerConflict {
  $hits = @()
  Get-CimInstance Win32_Process -Filter "Name='python.exe' OR Name='pythonw.exe'" -ErrorAction SilentlyContinue |
    ForEach-Object {
      $cmd = [string]$_.CommandLine
      if ($cmd -match 'tts_worker\.py|gpu_worker\.py') {
        $hits += "$($_.ProcessId) $cmd"
      }
    }
  return $hits
}

if (-not (Test-Path $TapVenvPy)) {
  Write-Host "TapBook venv missing. Run tools\reading\install_tapbook.ps1 first."
  exit 2
}
if (-not (Test-Path $Batch)) {
  Write-Error "missing $Batch"
}

$edgeVer = & $TapVenvPy -c "from importlib.metadata import version; print(version('edge-tts'))"
if ($edgeVer -ne "7.3.1") {
  Write-Host "edge-tts is $edgeVer; expected 7.3.1. Re-run install_tapbook.ps1"
  exit 2
}

# Prefer freshly installed Poppler from winget if not already on PATH.
if (-not (Get-Command pdftoppm -ErrorAction SilentlyContinue)) {
  $wingetRoot = Join-Path $env:LOCALAPPDATA "Microsoft\WinGet\Packages"
  if (Test-Path $wingetRoot) {
    $exe = Get-ChildItem -Path $wingetRoot -Filter pdftoppm.exe -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($exe) {
      $env:PATH = ($exe.DirectoryName + ";" + $env:PATH)
      Write-Host "PATH+= $($exe.DirectoryName)"
    }
  }
}

# Tesseract commonly installs outside PATH for non-interactive shells.
if (-not (Get-Command tesseract -ErrorAction SilentlyContinue)) {
  foreach ($candidate in @(
      "C:\Program Files\Tesseract-OCR",
      "C:\Program Files (x86)\Tesseract-OCR"
    )) {
    if (Test-Path (Join-Path $candidate "tesseract.exe")) {
      $env:PATH = ($candidate + ";" + $env:PATH)
      Write-Host "PATH+= $candidate"
      break
    }
  }
}

foreach ($tool in @("pdftoppm", "pdfinfo", "pdftotext", "tesseract")) {
  if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) {
    Write-Host "Missing tool: $tool (install Poppler + Tesseract and reopen shell)"
    exit 2
  }
}

$conflicts = Test-GpuWorkerConflict
if ($conflicts.Count -gt 0 -and -not $Force) {
  Write-Host "Refusing to start: GPU/TTS workers already running (Edge magazine batch is CPU/network, but plan keeps mutual exclusion)."
  $conflicts | ForEach-Object { Write-Host "  $_" }
  Write-Host "Stop those workers, or re-run with -Force."
  exit 3
}
if ($conflicts.Count -gt 0) {
  Write-Host "WARNING: continuing with -Force while workers run:"
  $conflicts | ForEach-Object { Write-Host "  $_" }
}

if (-not $Pdf -and -not $PdfDir) {
  Write-Host "Usage: .\start_magazine_batch.ps1 -Pdf path\to\file.pdf [-Upload] [-Force]"
  Write-Host "   or: .\start_magazine_batch.ps1 -PdfDir path\to\folder [-MaxBooks 3]"
  exit 2
}

$argsList = @(
  $Batch,
  "--voice-en", $VoiceEn,
  "--voice-zh", $VoiceZh,
  "--max-books", "$MaxBooks",
  "--concurrency", "$Concurrency",
  "--retries", "$Retries",
  "--python", $TapVenvPy
)
if ($Pdf) { $argsList += @("--pdf", $Pdf) }
if ($PdfDir) { $argsList += @("--pdf-dir", $PdfDir) }
if ($Upload) { $argsList += "--upload" }
if ($Force) { $argsList += "--force-lock" }

Write-Host "Logging to $Log"
Write-Host "Voice EN=$VoiceEn ZH=$VoiceZh"
& $TapVenvPy @argsList 2>&1 | Tee-Object -FilePath $Log -Append
exit $LASTEXITCODE

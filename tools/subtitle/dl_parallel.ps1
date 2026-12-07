param(
  [Parameter(Mandatory=$true)][string]$Rel,
  [Parameter(Mandatory=$true)][string]$Id,
  [Parameter(Mandatory=$true)][long]$TotalBytes,
  [int]$ChunkMb = 8,
  [int]$Workers = 8,
  [int]$Seconds = 100
)

$ErrorActionPreference = "Continue"
$cache = "C:\Users\Administrator\acquireEnglish\tools\subtitle\cache"
$partDir = Join-Path $cache ("parts\" + $Id)
if (-not (Test-Path $partDir)) { New-Item -ItemType Directory -Path $partDir -Force | Out-Null }
$cacheDir = Join-Path $cache "missing_subs"
$dest = Join-Path $cacheDir ($Id + ".mp4")

# signed url
$json = "[" + ($Rel | ConvertTo-Json) + "]"
$raw = $json | ssh acquireenglish "cat > /tmp/r1.json && /opt/acquireenglish/services/api/.venv/bin/python /opt/acquireenglish/tools/subtitle/sign_oss_urls.py < /tmp/r1.json" 2>&1 | Out-String
$u = ($raw | ConvertFrom-Json).$Rel
if (-not $u) { Write-Output "NO_URL"; exit 1 }

$chunk = $ChunkMb * 1MB
$count = [int][Math]::Ceiling($TotalBytes / $chunk)
$sw = [Diagnostics.Stopwatch]::StartNew()
while ($sw.Elapsed.TotalSeconds -lt $Seconds) {
  # pick incomplete chunks
  $todo = @()
  for ($i = 0; $i -lt $count; $i++) {
    $s = $i * $chunk
    $e = [Math]::Min($s + $chunk - 1, $TotalBytes - 1)
    $expect = $e - $s + 1
    $f = Join-Path $partDir ("{0:d4}.bin" -f $i)
    $ok = (Test-Path $f) -and ((Get-Item $f).Length -eq $expect)
    if (-not $ok) { $todo += [pscustomobject]@{ I=$i; S=$s; E=$e; F=$f } }
  }
  if ($todo.Count -eq 0) { break }
  $batch = $todo | Select-Object -First $Workers
  $jobs = foreach ($t in $batch) {
    Start-Job -ScriptBlock {
      param($url, $s, $e, $f)
      if (Test-Path $f) { Remove-Item $f -Force -ErrorAction SilentlyContinue }
      for ($k = 0; $k -lt 3; $k++) {
        & curl.exe -s -f --connect-timeout 15 --max-time 60 -r "$s-$e" -o $f $url
        if ((Test-Path $f) -and ((Get-Item $f).Length -eq ($e - $s + 1))) { return "ok" }
        Start-Sleep -Seconds 2
      }
      return "fail"
    } -ArgumentList $u, $t.S, $t.E, $t.F
  }
  $null = $jobs | Wait-Job -Timeout 65
  $jobs | Remove-Job -Force -ErrorAction SilentlyContinue
}

$done = 0; $bytes = 0
for ($i = 0; $i -lt $count; $i++) {
  $f = Join-Path $partDir ("{0:d4}.bin" -f $i)
  if (Test-Path $f) { $bytes += (Get-Item $f).Length; if ((Get-Item $f).Length -gt 0) { $done++ } }
}
Write-Output ("chunks {0}/{1} have data; {2:N1}MB / {3:N1}MB" -f $done, $count, ($bytes/1MB), ($TotalBytes/1MB))

# assemble if all complete
$allOk = $true
for ($i = 0; $i -lt $count; $i++) {
  $f = Join-Path $partDir ("{0:d4}.bin" -f $i)
  $s = $i * $chunk; $e = [Math]::Min($s + $chunk - 1, $TotalBytes - 1)
  if (-not (Test-Path $f) -or (Get-Item $f).Length -ne ($e - $s + 1)) { $allOk = $false; break }
}
if ($allOk) {
  $out = [System.IO.File]::Create($dest)
  try {
    for ($i = 0; $i -lt $count; $i++) {
      $f = Join-Path $partDir ("{0:d4}.bin" -f $i)
      $in = [System.IO.File]::OpenRead($f)
      try { $in.CopyTo($out) } finally { $in.Dispose() }
    }
  } finally { $out.Dispose() }
  Write-Output ("ASSEMBLED {0:N1}MB -> {1}" -f ((Get-Item $dest).Length/1MB), $dest)
} else {
  Write-Output "INCOMPLETE"
}

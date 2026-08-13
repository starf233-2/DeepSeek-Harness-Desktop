# Build the DeepSeek Harness portable single-file exe.
# Steps: electron-builder --dir (fast) -> copy full harness -> verify -> tar -> NSIS portable.
#
# Usage:
#   powershell -ExecutionPolicy Bypass -File build-portable.ps1
#   powershell -ExecutionPolicy Bypass -File build-portable.ps1 -HarnessRoot "D:\path\to\runtime-tree"
#
# Notes:
#   - HarnessRoot is an ALREADY-PREPARED runtime tree (built `dsh` installation with
#     pruned node_modules and intact symlinks). See README for how it is produced.
#   - Requires Node.js >= 22.19, electron-builder, and a local makensis + 7za/icon-tool
#     (defaults point at the electron-builder cache; override if installed elsewhere).
param(
  [string]$HarnessRoot = (Join-Path $PSScriptRoot 'staging\harness'),
  [string]$MakensisPath = 'C:\Users\starf\AppData\Local\electron-builder\Cache\nsis-3.0.4.1\nsis-3.0.4.1-w8az6\makensis.exe',
  [string]$SevenZipPath = 'C:\Users\starf\AppData\Local\electron-builder\Cache\7zip@1.0.0\7zip-win-x64-1nrf7\bin\7za.exe',
  [string]$IconToolPath = 'C:\Users\starf\AppData\Local\electron-builder\Cache\icons@1.1.0\icons-bundle-l8e5y\icon-tool.js',
  [string]$ProductName = 'DeepSeek Harness',
  [string]$Version = '1.0.0'
)

$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot

function Step($msg) { Write-Host "[step] $msg" }

if (-not (Test-Path -LiteralPath (Join-Path $HarnessRoot 'apps\cli\lib\bin.js'))) {
  throw "HarnessRoot does not contain a prepared runtime tree: $HarnessRoot"
}

Step "1/5 electron-builder --dir (win-unpacked)"
$env:ELECTRON_MIRROR = 'https://npmmirror.com/mirrors/electron/'
$env:ELECTRON_BUILDER_BINARIES_MIRROR = 'https://npmmirror.com/mirrors/electron-builder-binaries/'
Push-Location $root
try {
  & "$root\node_modules\.bin\electron-builder.cmd" --win --x64 --dir 2>&1 | ForEach-Object { Write-Host $_ }
  if ($LASTEXITCODE -ne 0) { throw "electron-builder --dir failed ($LASTEXITCODE)" }
} finally { Pop-Location }

$wu = Join-Path $root 'dist\win-unpacked'
if (-not (Test-Path -LiteralPath "$wu\$ProductName.exe")) { throw "win-unpacked not produced" }

Step "2/5 copy full harness into win-unpacked\resources\harness (tar stream, preserves symlinks)"
$harnessDst = Join-Path $wu 'resources\harness'
if (Test-Path -LiteralPath $harnessDst) { Remove-Item -Recurse -Force $harnessDst }
New-Item -ItemType Directory -Path $harnessDst -Force | Out-Null
$tmpTar = Join-Path $root 'dist\_harness-copy.tar'
& tar.exe -cf $tmpTar -C $HarnessRoot .
if ($LASTEXITCODE -ne 0) { throw 'harness copy tar create failed' }
& tar.exe -xf $tmpTar -C $harnessDst
if ($LASTEXITCODE -ne 0) { throw 'harness copy tar extract failed' }
Remove-Item -Force $tmpTar -ErrorAction SilentlyContinue

Step "3/5 verify packaged harness boots"
$out = Join-Path $root 'dist\_bootcheck.log'
$err = Join-Path $root 'dist\_bootcheck.err.log'
$p = Start-Process -FilePath 'node' -ArgumentList @((Join-Path $harnessDst 'apps\cli\lib\bin.js'), 'web', '--port', '0') -WorkingDirectory $harnessDst -RedirectStandardOutput $out -RedirectStandardError $err -PassThru -NoNewWindow
$ok = $false
$url = $null
try {
  for ($i = 0; $i -lt 60; $i++) {
    Start-Sleep -Seconds 2
    if ($p.HasExited) { break }
    if (-not $url) {
      $so = Get-Content -LiteralPath $out -Raw -ErrorAction SilentlyContinue
      if ($so -match 'http://127\.0\.0\.1:(\d+)') { $url = $Matches[0] }
    }
    if ($url) {
      try {
        $r = Invoke-WebRequest -Uri "$url/" -UseBasicParsing -TimeoutSec 3
        if ($r.StatusCode -eq 200) { $ok = $true; break }
      } catch { }
    }
  }
} finally {
  if (-not $p.HasExited) { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue }
  Start-Sleep -Seconds 1
}
if (-not $ok) { throw "packaged harness boot check FAILED. stderr: $(Get-Content -LiteralPath $err -Raw -ErrorAction SilentlyContinue)" }
Write-Host "[ok] packaged harness boots and serves HTTP 200"

Step "4/5 create app.tar (tar preserves the harness symlinks)"
$payload = Join-Path $root 'portable\payload'
New-Item -ItemType Directory -Path $payload -Force | Out-Null
if (Test-Path -LiteralPath (Join-Path $payload 'app.tar')) { Remove-Item -Force (Join-Path $payload 'app.tar') }
& tar.exe -cf (Join-Path $payload 'app.tar') -C $wu .
if ($LASTEXITCODE -ne 0) { throw 'tar create failed' }
Copy-Item -LiteralPath 'C:\Windows\System32\tar.exe' -Destination (Join-Path $payload 'tar.exe') -Force
Copy-Item -LiteralPath (Join-Path $root 'resources\ico\icon.ico') -Destination (Join-Path $payload 'icon.ico') -Force

Step "5/5 build NSIS portable exe"
$nsis = Join-Path $root 'portable\portable.nsi'
& $MakensisPath $nsis 2>&1 | Out-Host
if ($LASTEXITCODE -ne 0) { throw 'makensis failed' }

$finalExe = Join-Path $root 'portable' ("$ProductName-$Version-portable.exe")
$sz = (Get-Item -LiteralPath $finalExe).Length / 1MB
Write-Host "[done] $finalExe ($([math]::Round($sz,0)) MB)"

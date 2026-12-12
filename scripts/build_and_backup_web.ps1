param(
  [string]$BackupDir = $(if ($env:FLUFFYCHAT_BACKUP_DIR) { $env:FLUFFYCHAT_BACKUP_DIR } else { "" }),
  [string]$FallbackBackupDir = $(if ($env:FLUFFYCHAT_FALLBACK_BACKUP_DIR) { $env:FLUFFYCHAT_FALLBACK_BACKUP_DIR } else { "" }),
  [string]$FlutterBin = "$PSScriptRoot\..\.fvm\flutter_sdk\bin\flutter.bat",
  [switch]$RunPubGet,
  [switch]$SkipBackup
)

$ErrorActionPreference = "Stop"

$repoRoot = Split-Path -Parent $PSScriptRoot
Push-Location $repoRoot

try {
  $pubspec = Get-Content -Path (Join-Path $repoRoot "pubspec.yaml") -Raw -Encoding utf8
  if ($pubspec -notmatch "(?m)^version:\s*([^\r\n]+)") {
    throw "Could not parse version from pubspec.yaml"
  }
  $fullVersion = $Matches[1].Trim()
  $versionName = ($fullVersion -split "\+")[0].Replace("-fork.", "-r")

  if (-not (Test-Path $FlutterBin)) {
    throw "Flutter binary not found at $FlutterBin"
  }

  $buildArgs = @("build", "web", "--release", "--no-wasm-dry-run")
  if (-not $RunPubGet -and (Test-Path (Join-Path $repoRoot "pubspec.lock"))) {
    $buildArgs += "--no-pub"
  }

  Write-Host "Building FluffyChat Web ($fullVersion) with: flutter $($buildArgs -join ' ')"
  $sw = [System.Diagnostics.Stopwatch]::StartNew()
  & $FlutterBin @buildArgs
  if ($LASTEXITCODE -ne 0) {
    throw "flutter build web failed with exit code $LASTEXITCODE"
  }
  $sw.Stop()
  Write-Host ("Web build completed in {0:N1}s" -f $sw.Elapsed.TotalSeconds)

  if (-not $SkipBackup) {
    $defaultReleaseDir = Join-Path $repoRoot "build\releases"
    $fallbackDir = if ($FallbackBackupDir) { $FallbackBackupDir } else { $defaultReleaseDir }
    $targetDir = if ($BackupDir -and (Test-Path $BackupDir)) { $BackupDir } else { $fallbackDir }
    if (-not (Test-Path $targetDir)) {
      New-Item -ItemType Directory -Path $targetDir -Force | Out-Null
    }
    $dateStr = Get-Date -Format "yyyyMMdd"
    $zipPath = Join-Path $targetDir "fluffychat-web-$versionName-$dateStr.zip"
    if (Test-Path $zipPath) { Remove-Item $zipPath -Force }

    $zipSw = [System.Diagnostics.Stopwatch]::StartNew()
    Compress-Archive -Path (Join-Path $repoRoot "build\web\*") -DestinationPath $zipPath -CompressionLevel Fastest
    $zipSw.Stop()
    $sizeMb = [Math]::Round((Get-Item $zipPath).Length / 1MB, 2)
    Write-Host ("WEB_BACKUP=$zipPath ({0} MB, zipped in {1:N1}s)" -f $sizeMb, $zipSw.Elapsed.TotalSeconds)
  }
} finally {
  Pop-Location
}

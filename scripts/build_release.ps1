param(
  [string]$OutDir = "",
  [string]$FlutterBin = "$PSScriptRoot\..\.fvm\flutter_sdk\bin\flutter.bat",
  [switch]$RunPubGet,
  [switch]$SkipAndroid,
  [switch]$SkipWeb,
  [switch]$SkipWindows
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
  $tag = "v$versionName"

  if (-not $OutDir) {
    $baseDir = if ($env:FLUFFYCHAT_BACKUP_DIR) { $env:FLUFFYCHAT_BACKUP_DIR } else { Join-Path $repoRoot "build\releases" }
    $OutDir = Join-Path $baseDir "release-$tag"
  }
  New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

  # Expose VS CMake/Ninja when present so native hooks & Windows builds work out of the box.
  $pathAdditions = @()
  $cmakeCandidates = @(
    $env:VS_CMAKE_DIR,
    "${env:ProgramFiles}\Microsoft Visual Studio\2022\Community\Common7\IDE\CommonExtensions\Microsoft\CMake",
    "${env:ProgramFiles}\Microsoft Visual Studio\2022\BuildTools\Common7\IDE\CommonExtensions\Microsoft\CMake"
  ) | Where-Object { $_ -and (Test-Path $_) }
  foreach ($cmake in $cmakeCandidates) {
    if (Test-Path "$cmake\CMake\bin") { $pathAdditions += "$cmake\CMake\bin" }
    if (Test-Path "$cmake\Ninja") { $pathAdditions += "$cmake\Ninja" }
    break
  }
  if ($pathAdditions.Count -gt 0) {
    $env:PATH = ($pathAdditions -join ";") + ";" + $env:PATH
  }

  $noPubFlag = if (-not $RunPubGet -and (Test-Path (Join-Path $repoRoot "pubspec.lock"))) { "--no-pub" } else { $null }
  $produced = @()

  if (-not $SkipAndroid) {
    $androidArgs = @(
      "build", "apk", "--release",
      "--split-per-abi",
      "--android-project-arg", "splitAllAbis=true",
      "--android-project-arg", "skipApkBackup=true"
    )
    if ($noPubFlag) { $androidArgs += $noPubFlag }
    Write-Host "Building Android multi-ABI + universal APKs ($tag)..."
    & $FlutterBin @androidArgs
    if ($LASTEXITCODE -ne 0) { throw "Android build failed ($LASTEXITCODE)" }

    $apkMap = @{
      "app-arm64-v8a-release.apk"   = "fluffychat-$tag-android-arm64.apk"
      "app-armeabi-v7a-release.apk" = "fluffychat-$tag-android-armeabi-v7a.apk"
      "app-x86_64-release.apk"      = "fluffychat-$tag-android-x86_64.apk"
      "app-universal-release.apk"   = "fluffychat-$tag-android-universal.apk"
    }
    foreach ($entry in $apkMap.GetEnumerator()) {
      $src = Join-Path $repoRoot "build\app\outputs\apk\release\$($entry.Key)"
      if (-not (Test-Path $src)) { throw "Expected APK missing: $src" }
      $dst = Join-Path $OutDir $entry.Value
      Copy-Item -Path $src -Destination $dst -Force
      $produced += $entry.Value
    }
  }

  if (-not $SkipWeb) {
    $webArgs = @("build", "web", "--release", "--no-wasm-dry-run")
    if ($noPubFlag) { $webArgs += $noPubFlag }
    Write-Host "Building Web release ($tag)..."
    & $FlutterBin @webArgs
    if ($LASTEXITCODE -ne 0) { throw "Web build failed ($LASTEXITCODE)" }

    $webName = "fluffychat-$tag-web.zip"
    $webZip = Join-Path $OutDir $webName
    if (Test-Path $webZip) { Remove-Item -Force $webZip }
    Compress-Archive -Path (Join-Path $repoRoot "build\web\*") -DestinationPath $webZip -CompressionLevel Optimal
    $produced += $webName
  }

  if (-not $SkipWindows) {
    $winArgs = @("build", "windows", "--release")
    if ($noPubFlag) { $winArgs += $noPubFlag }
    Write-Host "Building Windows x64 release ($tag)..."
    & $FlutterBin @winArgs
    if ($LASTEXITCODE -ne 0) { throw "Windows build failed ($LASTEXITCODE)" }

    $winName = "fluffychat-$tag-windows-x64.zip"
    $winZip = Join-Path $OutDir $winName
    if (Test-Path $winZip) { Remove-Item -Force $winZip }
    Compress-Archive -Path (Join-Path $repoRoot "build\windows\x64\runner\Release\*") -DestinationPath $winZip -CompressionLevel Optimal
    $produced += $winName
  }

  $ordered = $produced | Sort-Object
  $sumLines = foreach ($name in $ordered) {
    $hash = (Get-FileHash -Algorithm SHA256 -Path (Join-Path $OutDir $name)).Hash.ToLowerInvariant()
    "$hash  $name"
  }
  $sumsPath = Join-Path $OutDir "SHA256SUMS.txt"
  [System.IO.File]::WriteAllText($sumsPath, (($sumLines -join "`n") + "`n"), (New-Object System.Text.UTF8Encoding($false)))

  Write-Host "Release bundle ready at: $OutDir"
  Get-ChildItem $OutDir | Select-Object Name, @{N='MB';E={[Math]::Round($_.Length/1MB,2)}} | Format-Table -AutoSize
} finally {
  Pop-Location
}

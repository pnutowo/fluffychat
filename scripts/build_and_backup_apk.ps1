param(
  [string]$BackupDir = $(if ($env:FLUFFYCHAT_BACKUP_DIR) { $env:FLUFFYCHAT_BACKUP_DIR } else { "" }),
  [string]$FallbackBackupDir = $(if ($env:FLUFFYCHAT_FALLBACK_BACKUP_DIR) { $env:FLUFFYCHAT_FALLBACK_BACKUP_DIR } else { "" }),
  [string]$DeviceId = "",
  [string]$FlutterBin = "$PSScriptRoot\..\.fvm\flutter_sdk\bin\flutter.bat",
  [switch]$SkipBuild,
  [switch]$SkipVerify
)

$ErrorActionPreference = "Stop"

$repoRoot = Split-Path -Parent $PSScriptRoot
Push-Location $repoRoot

try {
  # Parse pubspec.yaml version (e.g. 2.11.5-r2.52+3629)
  $pubspec = Get-Content -Path (Join-Path $repoRoot "pubspec.yaml") -Raw -Encoding utf8
  if ($pubspec -notmatch "(?m)^version:\s*([^\r\n]+)") {
    throw "Could not parse version from pubspec.yaml"
  }
  $fullVersion = $Matches[1].Trim()
  $versionName = ($fullVersion -split "\+")[0].Replace("-fork.", "-r")
  $versionCode = if ($fullVersion -match "\+(\d+)$") { $Matches[1] } else { "" }

  # Optionally expose Windows CMake / Ninja toolchain if present in standard locations or VS_CMAKE_DIR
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

  $gradlePath = Join-Path $repoRoot "android\app\build.gradle.kts"
  $apkSource = Join-Path $repoRoot "build\app\outputs\flutter-apk\app-release.apk"

  if (-not $SkipBuild) {
    if (-not (Test-Path $FlutterBin)) {
      throw "Flutter SDK binary not found at: $FlutterBin"
    }
    Write-Host "Building FluffyChat arm64 release APK ($fullVersion) using $FlutterBin ..."

    # Temporarily restrict jniLibs to arm64-v8a & skip Gradle's auto-backup so we
    # never overwrite non-arm64 archive files; ALWAYS restore exact original bytes.
    $origBytes = [System.IO.File]::ReadAllBytes($gradlePath)
    try {
      $gradleText = [System.Text.Encoding]::UTF8.GetString($origBytes)
      $injected = $gradleText.Replace(
        "    buildTypes {",
        "    packaging {`r`n        jniLibs { excludes += listOf(`"lib/armeabi-v7a/**`", `"lib/x86_64/**`", `"lib/x86/**`") }`r`n    }`r`n`r`n    buildTypes {"
      ).Replace(
        "if (apkBackupDirPath.isNotEmpty()) {",
        "if (false && apkBackupDirPath.isNotEmpty()) {"
      )
      [System.IO.File]::WriteAllText($gradlePath, $injected, (New-Object System.Text.UTF8Encoding($false)))

      & $FlutterBin build apk --release --target-platform android-arm64
      if ($LASTEXITCODE -ne 0) {
        throw "flutter build apk failed with exit code $LASTEXITCODE"
      }
    } finally {
      [System.IO.File]::WriteAllBytes($gradlePath, $origBytes)
      Write-Host "Restored exact original android/app/build.gradle.kts bytes."
    }
  }

  if (-not (Test-Path $apkSource)) {
    throw "APK not found at $apkSource"
  }

  $apkSize = (Get-Item $apkSource).Length
  $sourceHash = (Get-FileHash -Algorithm SHA256 -Path $apkSource).Hash
  Write-Host "Built APK: $apkSource ($apkSize bytes)"
  Write-Host "SHA-256  : $sourceHash"

  if (-not $SkipVerify) {
    $buildToolsRoot = Join-Path $env:LOCALAPPDATA "Android\Sdk\build-tools"
    $toolsDir = Get-ChildItem $buildToolsRoot -Directory -ErrorAction SilentlyContinue |
      Sort-Object Name -Descending |
      Select-Object -First 1 -ExpandProperty FullName
    if ($toolsDir) {
      Write-Host "Verifying package/ABI & signature with $toolsDir ..."
      $aaptOut = & (Join-Path $toolsDir "aapt.exe") dump badging $apkSource |
        Select-String '^(package:|native-code:)'
      $aaptOut | ForEach-Object { Write-Host "  $_" }

      # Ensure only arm64-v8a native libs are packed
      Add-Type -AssemblyName System.IO.Compression.FileSystem
      $zip = [System.IO.Compression.ZipFile]::OpenRead($apkSource)
      try {
        $abis = $zip.Entries |
          Where-Object { $_.FullName -match '^lib/([^/]+)/' } |
          ForEach-Object { $Matches[1] } |
          Sort-Object -Unique
        Write-Host ("  ZIP lib ABIs: " + ($abis -join ", "))
        if (($abis -join ",") -ne "arm64-v8a") {
          throw "Expected arm64-v8a only, found: $($abis -join ', ')"
        }
      } finally {
        $zip.Dispose()
      }

      & (Join-Path $toolsDir "apksigner.bat") verify --print-certs $apkSource
      if ($LASTEXITCODE -ne 0) {
        throw "apksigner verify failed with exit code $LASTEXITCODE"
      }
    } else {
      Write-Warning "Android build-tools not found; skipped aapt/apksigner verification."
    }
  }

  # Copy APK to configured backup directory, falling back automatically to build\releases
  $defaultReleaseDir = Join-Path $repoRoot "build\releases"
  $fallbackDir = if ($FallbackBackupDir) { $FallbackBackupDir } else { $defaultReleaseDir }
  $effectiveBackupDir = if ($BackupDir) { $BackupDir } else { $fallbackDir }
  $primaryRoot = [System.IO.Path]::GetPathRoot($effectiveBackupDir)
  if ($primaryRoot -and -not (Test-Path $primaryRoot)) {
    Write-Warning "Primary backup drive '$primaryRoot' is offline; falling back to $fallbackDir"
    $effectiveBackupDir = $fallbackDir
  }

  if (-not (Test-Path $effectiveBackupDir)) {
    New-Item -ItemType Directory -Force -Path $effectiveBackupDir | Out-Null
  }

  $dateStamp = Get-Date -Format "yyyyMMdd"
  $targetName = "app-release-$versionName-$dateStamp-arm64.apk"
  $targetPath = Join-Path $effectiveBackupDir $targetName

  Copy-Item -Path $apkSource -Destination $targetPath -Force
  $backupHash = (Get-FileHash -Algorithm SHA256 -Path $targetPath).Hash
  if ($backupHash -ne $sourceHash) {
    throw "Backup SHA-256 mismatch! source=$sourceHash backup=$backupHash"
  }
  Write-Host "Backed up APK to: $targetPath (SHA-256 verified)"

  if ($DeviceId -ne "") {
    $adb = Join-Path $env:LOCALAPPDATA "Android\Sdk\platform-tools\adb.exe"
    Write-Host "Installing APK onto USB device $DeviceId (preserving data) ..."
    & $adb -s $DeviceId install -r $targetPath
    if ($LASTEXITCODE -ne 0) {
      throw "adb install failed with exit code $LASTEXITCODE"
    }
    & $adb -s $DeviceId shell dumpsys package chat.fluffy.fluffychat.nutuwu |
      Select-String 'versionName=|versionCode=|primaryCpuAbi=|lastUpdateTime='
  }
} finally {
  Pop-Location
}

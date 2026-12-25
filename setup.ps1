# Run from PowerShell on Windows. Generates platform runners using your installed Flutter SDK.
$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot
if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) {
    throw "Flutter SDK is not on PATH. Install Flutter and run flutter doctor first."
}
# Generate in a temporary directory, not over authored sources.
$tmp = Join-Path ([System.IO.Path]::GetTempPath()) ("fpc_remote_" + [guid]::NewGuid().ToString("N"))
try {
    flutter create --no-pub --platforms=android,windows --org com.labtools --project-name fpc_remote $tmp
    if ($LASTEXITCODE -ne 0) { throw "flutter create failed" }
    foreach ($folder in @("android", "windows")) {
        if (-not (Test-Path $folder)) {
            Copy-Item (Join-Path $tmp $folder) -Destination $folder -Recurse
        }
    }
    foreach ($name in @(".metadata", ".gitignore", "analysis_options.yaml")) {
        if ((Test-Path (Join-Path $tmp $name)) -and -not (Test-Path $name)) {
            Copy-Item (Join-Path $tmp $name) -Destination $name
        }
    }
    # Flutter's generated analysis_options.yaml expects flutter_lints, which we do not need.
    if (Test-Path "analysis_options.yaml") {
        $analysis = Get-Content -Raw "analysis_options.yaml"
        if ($analysis -match "package:flutter_lints/flutter.yaml") {
            Set-Content -Encoding UTF8 "analysis_options.yaml" "analyzer:`n  exclude:`n    - build/**"
        }
    }
} finally {
    if (Test-Path $tmp) { Remove-Item -Recurse -Force $tmp }
}
$manifest = Join-Path $PSScriptRoot "android/app/src/main/AndroidManifest.xml"
[xml]$xml = Get-Content -Raw $manifest
$ns = "http://schemas.android.com/apk/res/android"
$root = $xml.DocumentElement
if (-not (@($root.SelectNodes("uses-permission")) | Where-Object { $_.GetAttribute("name", $ns) -eq "android.permission.INTERNET" })) {
    $permission = $xml.CreateElement("uses-permission")
    $permission.SetAttribute("name", $ns, "android.permission.INTERNET")
    [void]$root.PrependChild($permission)
}
$app = $root.SelectSingleNode("application")
$app.SetAttribute("label", $ns, "FPC Remote")
$activity = $app.SelectSingleNode("activity")
$activity.SetAttribute("screenOrientation", $ns, "sensorLandscape")
$xml.Save($manifest)
& (Join-Path $PSScriptRoot "apply_branding.ps1")
flutter pub get
if ($LASTEXITCODE -ne 0) { throw "flutter pub get failed" }
Write-Host "Platform files are ready. Next: flutter analyze; flutter test; flutter run -d windows"

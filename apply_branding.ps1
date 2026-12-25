# Works on existing generated platform folders as well as a new project.
$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot
if (Test-Path "windows/runner/resources") {
    Copy-Item "branding/windows/app_icon.ico" "windows/runner/resources/app_icon.ico" -Force
    Write-Host "Windows icon installed."
} else {
    Write-Host "Windows runner not generated yet."
}
if (Test-Path "android/app/src/main/res") {
    $sourceRoot = (Resolve-Path "branding/android/res").Path
    $targetRoot = (Resolve-Path "android/app/src/main/res").Path
    Get-ChildItem $sourceRoot -File -Recurse | ForEach-Object {
        $relative = $_.FullName.Substring($sourceRoot.Length + 1)
        $target = Join-Path $targetRoot $relative
        New-Item -ItemType Directory -Force -Path (Split-Path $target) | Out-Null
        Copy-Item $_.FullName $target -Force
    }
    $manifest = Join-Path $PSScriptRoot "android/app/src/main/AndroidManifest.xml"
    [xml]$xml = Get-Content -Raw $manifest
    $ns = "http://schemas.android.com/apk/res/android"
    $app = $xml.DocumentElement.SelectSingleNode("application")
    $app.SetAttribute("icon", $ns, "@mipmap/ic_launcher")
    $app.SetAttribute("roundIcon", $ns, "@mipmap/ic_launcher")
    $xml.Save($manifest)
    Write-Host "Android legacy and adaptive icons installed."
} else {
    Write-Host "Android runner not generated yet."
}

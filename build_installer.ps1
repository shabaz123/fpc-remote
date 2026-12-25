# Builds the Windows x64 Inno Setup installer from build\windows\x64\runner\Release.
$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot

$releaseExe = Join-Path $PSScriptRoot "build\windows\x64\runner\Release\fpc_remote.exe"
if (-not (Test-Path $releaseExe)) {
    throw "Windows release build not found at $releaseExe. Run 'flutter build windows --release' first."
}

$pubspec = Get-Content -Raw (Join-Path $PSScriptRoot "pubspec.yaml")
if ($pubspec -match '(?m)^version:\s*([^\s+]+)') {
    $appVersion = $Matches[1]
} else {
    $appVersion = "0.3.0"
}

$isccCandidates = @(
    @(
        (Get-Command iscc -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Source -ErrorAction SilentlyContinue),
        (Join-Path $env:LOCALAPPDATA "Programs\Inno Setup 6\ISCC.exe"),
        "C:\Program Files (x86)\Inno Setup 6\ISCC.exe",
        "C:\Program Files\Inno Setup 6\ISCC.exe"
    ) | Where-Object { $_ -and (Test-Path $_) }
)

if (-not $isccCandidates) {
    throw "Inno Setup 6 (ISCC.exe) was not found. Install Inno Setup 6 to build the installer."
}

$iscc = $isccCandidates[0]
$issPath = Join-Path $PSScriptRoot "installer\fpc_remote.iss"

& $iscc "/DMyAppVersion=$appVersion" $issPath
if ($LASTEXITCODE -ne 0) {
    throw "Inno Setup compilation failed with exit code $LASTEXITCODE."
}

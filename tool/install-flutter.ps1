#Requires -Version 7.3
[CmdletBinding()]
param([string]$Destination = '.dart_tool/toolchain')
$ErrorActionPreference = 'Stop'
$architecture = [string][Runtime.InteropServices.RuntimeInformation]::ProcessArchitecture

if ($IsWindows -and $architecture -eq 'X64') {
    $asset = 'stable/windows/flutter_windows_3.50.1-stable.zip'
    $sha256 = '33c1e3d4dd08f1136ddb9c7976cfd2b0ab20296f1565b78ba176a4cbb4e140eb'
    $executableName = 'flutter.bat'
} elseif ($IsLinux -and $architecture -eq 'X64') {
    $asset = 'stable/linux/flutter_linux_3.50.1-stable.tar.xz'
    $sha256 = '4ad17fc8462fbcef2ba19ff4a78c0a16b7147fde1add8578e267ea62cdb92678'
    $executableName = 'flutter'
} elseif ($IsMacOS -and $architecture -eq 'Arm64') {
    $asset = 'stable/macos/flutter_macos_arm64_3.50.1-stable.zip'
    $sha256 = '872883d49965e0cc1d8e477d2d87f2f45930d13f94b34889e53783586f04c715'
    $executableName = 'flutter'
} else {
    throw "No checked Flutter archive for host architecture $architecture."
}

$installPath = [IO.Path]::GetFullPath($Destination, (Get-Location).ProviderPath)
$bin = Join-Path $installPath 'flutter/bin'
$flutter = Join-Path $bin $executableName
if (-not (Test-Path -LiteralPath $flutter -PathType Leaf)) {
    if (Test-Path -LiteralPath (Join-Path $installPath 'flutter')) {
        throw 'An incomplete Flutter directory exists. Select a fresh Destination.'
    }
    [IO.Directory]::CreateDirectory($installPath) | Out-Null
    $archive = Join-Path $installPath ([IO.Path]::GetFileName($asset))
    Invoke-WebRequest -Uri "https://storage.googleapis.com/flutter_infra_release/releases/$asset" -OutFile $archive
    try {
        if ((Get-FileHash -Algorithm SHA256 -LiteralPath $archive).Hash -ine $sha256) {
            throw 'Flutter SDK SHA-256 mismatch.'
        }
        if ($IsWindows) {
            Expand-Archive -LiteralPath $archive -DestinationPath $installPath
        } elseif ($IsMacOS) {
            & /usr/bin/unzip -q $archive -d $installPath
            if ($LASTEXITCODE -ne 0) { throw 'Flutter ZIP extraction failed.' }
        } else {
            & tar -xJf $archive -C $installPath
            if ($LASTEXITCODE -ne 0) { throw 'Flutter tar extraction failed.' }
        }
    } finally {
        if (Test-Path -LiteralPath $archive) { Remove-Item -LiteralPath $archive }
    }
}

$versionLines = & $flutter --version --machine
if ($LASTEXITCODE -ne 0) { throw 'The installed Flutter binary failed to start.' }
$version = ($versionLines -join [Environment]::NewLine) | ConvertFrom-Json
if ($version.frameworkVersion -ne '3.50.1' -or $version.dartSdkVersion -ne '3.14.0') {
    throw 'SDK executable version does not match the checked archive pin.'
}
if ($env:GITHUB_PATH) {
    Add-Content -LiteralPath $env:GITHUB_PATH -Value $bin -Encoding utf8NoBOM
}
Write-Output $bin

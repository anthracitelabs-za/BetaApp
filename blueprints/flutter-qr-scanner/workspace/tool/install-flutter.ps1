#Requires -Version 7.3
[CmdletBinding()]
param([string]$Destination = '.dart_tool/toolchain-3.50.2')
$ErrorActionPreference = 'Stop'
$architecture = [string][Runtime.InteropServices.RuntimeInformation]::ProcessArchitecture

if ($IsWindows -and $architecture -eq 'X64') {
    $asset = 'stable/windows/flutter_windows_3.50.2-stable.zip'
    $sha256 = '66e36808bef44e7eea605e13cb18e809ff6529d4fbda8bb330a0a1e6603775e8'
    $executableName = 'flutter.bat'
} elseif ($IsLinux -and $architecture -eq 'X64') {
    $asset = 'stable/linux/flutter_linux_3.50.2-stable.tar.xz'
    $sha256 = '7a625ddf6a3370342e36e9a8b81092150f02455457ba81a17286e1ad0fd71462'
    $executableName = 'flutter'
} elseif ($IsMacOS -and $architecture -eq 'Arm64') {
    $asset = 'stable/macos/flutter_macos_arm64_3.50.2-stable.zip'
    $sha256 = 'b68ccf5b6632f71ab0c8c7071e9e5017880933a311c164a51c7d03719f7d9578'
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
if ($version.frameworkVersion -ne '3.50.2' -or $version.dartSdkVersion -ne '3.14.2') {
    throw 'SDK executable version does not match the checked archive pin.'
}
if ($env:GITHUB_PATH) {
    Add-Content -LiteralPath $env:GITHUB_PATH -Value $bin -Encoding utf8NoBOM
}
Write-Output $bin

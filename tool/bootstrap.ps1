#Requires -Version 7.3
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
# Do not restore retired historical workflow files into an existing checkout.
$null = & git ls-files --error-unmatch -- pubspec.yaml 2>$null
if ($LASTEXITCODE -eq 0) {
    $versionLines = & flutter --version --machine
    if ($LASTEXITCODE -ne 0) { throw 'Unable to read the Flutter SDK version.' }
    $version = ($versionLines -join [Environment]::NewLine) | ConvertFrom-Json
    if ($version.frameworkVersion -ne '3.50.2' -or $version.dartSdkVersion -ne '3.14.2') {
        throw 'Install the pinned Flutter SDK using tool/install-flutter.ps1 before bootstrap.'
    }
    foreach ($ignoredPath in @('.architect/flutter-qr-scanner/tasks.json', '.dart_tool/qrscanner-scaffold-probe', '.env', 'android/local.properties', 'android/key.properties')) {
        $null = & git check-ignore --no-index -q -- $ignoredPath
        if ($LASTEXITCODE -ne 0) { throw "Project ignore rules must cover $ignoredPath before bootstrapping." }
    }
    & flutter pub get --enforce-lockfile
    exit $LASTEXITCODE
}
# The tracked blueprint contains the canonical initial scaffold implementation.
& (Join-Path $PSScriptRoot '../blueprints/flutter-qr-scanner/workspace/tool/bootstrap.ps1') @PSBoundParameters
exit $LASTEXITCODE

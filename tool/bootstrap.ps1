#Requires -Version 7.3
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
# Do not restore retired historical workflow files into an existing checkout.
$null = & git ls-files --error-unmatch -- pubspec.yaml 2>$null
if ($LASTEXITCODE -eq 0) {
    & flutter pub get --enforce-lockfile
    exit $LASTEXITCODE
}
# The tracked blueprint contains the canonical initial scaffold implementation.
& (Join-Path $PSScriptRoot '../blueprints/flutter-qr-scanner/workspace/tool/bootstrap.ps1') @PSBoundParameters
exit $LASTEXITCODE

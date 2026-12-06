#Requires -Version 7.3
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
# The tracked blueprint contains the canonical implementation.
& (Join-Path $PSScriptRoot '../blueprints/flutter-qr-scanner/workspace/tool/start-emulator.ps1') @PSBoundParameters

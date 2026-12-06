#Requires -Version 7.3
[CmdletBinding()]
param([string]$Destination = '.dart_tool/toolchain')
$ErrorActionPreference = 'Stop'
# The tracked blueprint contains the canonical implementation.
& (Join-Path $PSScriptRoot '../blueprints/flutter-qr-scanner/workspace/tool/install-flutter.ps1') @PSBoundParameters

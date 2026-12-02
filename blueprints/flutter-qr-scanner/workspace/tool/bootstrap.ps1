#Requires -Version 7.3
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false

function Invoke-Checked {
    param([string]$Program, [string[]]$Arguments)
    & $Program @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "$Program failed with exit code $LASTEXITCODE."
    }
}

function Copy-NewFiles {
    param([string]$Source, [string]$Destination, [string[]]$Skip = @())
    foreach ($entry in (Get-ChildItem -LiteralPath $Source -File -Force -Recurse)) {
        $relative = [IO.Path]::GetRelativePath($Source, $entry.FullName)
        if ($relative -in $Skip) { continue }
        $target = Join-Path $Destination $relative
        if (Test-Path -LiteralPath $target) { continue }
        [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($target)) | Out-Null
        [IO.File]::Copy($entry.FullName, $target, $false)
    }
}

$project = (Get-Location).ProviderPath
$bundleWorkspace = Join-Path $project 'blueprints/flutter-qr-scanner/workspace'
$bundleScript = [IO.Path]::GetFullPath((Join-Path $bundleWorkspace 'tool/bootstrap.ps1'))
$projectScript = [IO.Path]::GetFullPath((Join-Path $project 'tool/bootstrap.ps1'))
if ($PSCommandPath -ne $bundleScript -and $PSCommandPath -ne $projectScript) {
    throw 'Run bootstrap from the target project root.'
}

$null = Get-Command git -ErrorAction Stop
$null = Get-Command flutter -ErrorAction Stop
$flutterVersion = & flutter --version --machine
if ($LASTEXITCODE -ne 0) { throw 'Unable to read the Flutter SDK version.' }
$version = ($flutterVersion -join [Environment]::NewLine) | ConvertFrom-Json
if ($version.frameworkVersion -ne '3.50.1' -or $version.dartSdkVersion -ne '3.14.0') {
    throw 'Install the pinned Flutter SDK using tool/install-flutter.ps1 before bootstrap.'
}

if (Test-Path -LiteralPath $bundleWorkspace -PathType Container) {
    # Preserve every existing target file, including local instructions and later task edits.
    Copy-NewFiles -Source $bundleWorkspace -Destination $project
}
if (-not (Test-Path -LiteralPath '.gitignore' -PathType Leaf)) {
    throw 'Restore the bundle .gitignore before initializing the repository.'
}

if (-not (Test-Path -LiteralPath '.git')) {
    Invoke-Checked git @('init', '--initial-branch=main')
}
$null = & git rev-parse --verify --quiet HEAD
$headStatus = $LASTEXITCODE
if ($headStatus -eq 1) {
    Invoke-Checked git @('add', '--', '.gitignore')
    Invoke-Checked git @('-c', 'user.name=QR Scanner Bootstrap', '-c', 'user.email=bootstrap@example.invalid', 'commit', '--only', '-m', 'Initialize project ignore rules', '--', '.gitignore')
} elseif ($headStatus -ne 0) {
    throw 'Git could not inspect the target repository.'
}

$null = & git ls-files --error-unmatch -- pubspec.yaml 2>$null
$trackedManifest = $LASTEXITCODE -eq 0
if ($trackedManifest) {
    Invoke-Checked flutter @('pub', 'get', '--enforce-lockfile')
    exit 0
}

$ownerMark = Join-Path $project '.dart_tool/qrscanner-bootstrap-owned'
[IO.Directory]::CreateDirectory((Split-Path -Parent $ownerMark)) | Out-Null
if ((Test-Path -LiteralPath 'pubspec.yaml') -and -not (Test-Path -LiteralPath $ownerMark)) {
    throw 'This directory has an untracked pubspec.yaml from another scaffold.'
}
if (-not (Test-Path -LiteralPath 'pubspec.yaml' -PathType Leaf)) {
    $staging = Join-Path $project ('.dart_tool/qrscanner-scaffold-' + [Guid]::NewGuid().ToString('N'))
    [IO.Directory]::CreateDirectory($staging) | Out-Null
    Push-Location $staging
    try {
        Invoke-Checked flutter @('create', '--no-pub', '--org', 'dev.scanner', '--project-name', 'qrscanner', '--platforms=android,ios', '.')
        $manifestPath = Join-Path $staging 'pubspec.yaml'
        $manifest = (Get-Content -Raw -LiteralPath $manifestPath).Replace([string][char]13, '')
        $manifest = $manifest -replace '(?m)^  (cupertino_icons|flutter_lints):[^\n]*\n', ''
        if ($manifest -notmatch '(?m)^dependencies:$' -or $manifest -notmatch '(?m)^dev_dependencies:$') {
            throw 'The pinned Flutter scaffold changed its manifest headings.'
        }
        $packages = @(
            '  mobile_scanner: 7.5.0'
            '  sqflite: 2.4.6'
            '  purchases_flutter: 12.1.0'
            '  image_picker: 1.2.4'
            '  share_plus: 13.3.1'
            '  url_launcher: 6.3.3'
            '  file_selector: 1.1.0'
            '  path_provider: 2.1.6'
            '  path: 1.9.1'
            '  barcode: 2.2.9'
            '  csv: 8.0.0'
        ) -join [string][char]10
        $testPackages = @(
            '  integration_test:'
            '    sdk: flutter'
            '  sqflite_common_ffi: 2.4.7'
        ) -join [string][char]10
        $manifest = $manifest -replace '(?m)^dependencies:$', ("dependencies:" + [char]10 + $packages)
        $manifest = $manifest -replace '(?m)^dev_dependencies:$', ("dev_dependencies:" + [char]10 + $testPackages)
        Set-Content -LiteralPath $manifestPath -Value $manifest -Encoding utf8NoBOM -NoNewline
        $copyPaths = @('pubspec.yaml', 'README.md', 'test/widget_test.dart', 'qrscanner.iml')
        $copyPaths += Get-ChildItem -LiteralPath $staging -Directory -Force |
            Where-Object { $_.Name -in @('.idea', '.dart_tool') } |
            Get-ChildItem -File -Force -Recurse |
            ForEach-Object { [IO.Path]::GetRelativePath($staging, $_.FullName) }
        Copy-NewFiles -Source $staging -Destination $project -Skip $copyPaths
        Set-Content -LiteralPath $ownerMark -Value 'Created by the QR Scanner bootstrap.' -Encoding utf8NoBOM
        [IO.File]::Copy($manifestPath, (Join-Path $project 'pubspec.yaml'), $false)
    } finally {
        Pop-Location
        $stagingRoot = [IO.Path]::GetFullPath((Join-Path $project '.dart_tool')) + [IO.Path]::DirectorySeparatorChar
        $stagingPath = [IO.Path]::GetFullPath($staging)
        if ($stagingPath.StartsWith($stagingRoot, [StringComparison]::Ordinal) -and (Test-Path -LiteralPath $stagingPath)) {
            Remove-Item -LiteralPath $stagingPath -Recurse -Force
        }
    }
}

Invoke-Checked flutter @('pub', 'get')
$paths = @('AGENTS.md', 'analysis_options.yaml', 'dart_test.yaml', 'tool', 'android', 'ios', 'lib', '.metadata', 'pubspec.yaml', 'pubspec.lock')
Invoke-Checked git (@('add', '--') + $paths)
Invoke-Checked git (@('-c', 'user.name=QR Scanner Bootstrap', '-c', 'user.email=bootstrap@example.invalid', 'commit', '--only', '-m', 'Record pinned Flutter scaffold', '--') + $paths)
exit 0

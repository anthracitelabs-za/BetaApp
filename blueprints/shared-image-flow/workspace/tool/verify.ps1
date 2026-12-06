#Requires -Version 7.3
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidateSet('Core', 'AndroidBoot', 'AndroidFlow', 'IosShare', 'IosFlow', 'Android', 'iOS', 'HostedBuild', 'Checkpoints')]
    [string]$Check
)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false

function Invoke-Checked {
    param([string]$Program, [string[]]$Arguments)
    & $Program @Arguments
    if ($LASTEXITCODE -ne 0) { throw "$Program failed with exit code $LASTEXITCODE." }
}

function Get-AndroidAdb {
    $sdk = $env:ANDROID_HOME
    if (-not $sdk) { $sdk = $env:ANDROID_SDK_ROOT }
    if (-not $sdk) { throw 'Set ANDROID_HOME to the installed Android SDK.' }
    $program = if ($IsWindows) { 'platform-tools/adb.exe' } else { 'platform-tools/adb' }
    $adb = Join-Path $sdk $program
    if (-not (Test-Path -LiteralPath $adb -PathType Leaf)) { throw 'Android platform-tools are missing.' }
    $existingName = & $adb -s emulator-5554 emu avd name
    if ($LASTEXITCODE -ne 0 -or 'qrscanner-ci' -notin $existingName) {
        throw 'Start the designated emulator with tool/start-emulator.ps1.'
    }
    return $adb
}

function Test-AndroidBoot {
    $adb = Get-AndroidAdb
    $serial = 'emulator-5554'
    $component = 'dev.scanner.qrscanner/.MainActivity'
    $apk = 'build/app/outputs/flutter-apk/app-debug.apk'
    if (-not (Test-Path -LiteralPath $apk -PathType Leaf)) { throw "Missing APK: $apk" }
    Invoke-Checked $adb @('-s', $serial, 'install', '-r', $apk)
    Invoke-Checked $adb @('-s', $serial, 'shell', 'am', 'force-stop', 'dev.scanner.qrscanner')
    $start = & $adb -s $serial shell am start -n $component 2>&1
    $startExit = $LASTEXITCODE
    $launchDetails = ($start | Select-Object -Last 8) -join [Environment]::NewLine
    if ($startExit -ne 0 -or ($start -join [char]10) -match '(?im)^\s*(?:Error\b|Exception\b|SecurityException\b|Permission Denial\b)') {
        throw "The installed APK main activity failed to launch (exit $startExit). $launchDetails"
    }

    $xmlPath = "/data/local/tmp/qrscanner-ui-$([Guid]::NewGuid().ToString('N')).xml"
    try {
        $uiClock = [Diagnostics.Stopwatch]::StartNew()
        while ($uiClock.Elapsed.TotalSeconds -lt 90) {
            $null = & $adb -s $serial shell uiautomator dump $xmlPath 2>$null
            if ($LASTEXITCODE -eq 0) {
                $xml = & $adb -s $serial shell cat $xmlPath
                if ($LASTEXITCODE -eq 0) {
                    try {
                        $tree = [xml]($xml -join [char]10)
                        $node = $tree.SelectSingleNode("//node[@package='dev.scanner.qrscanner' and (@text='Scanner' or @content-desc='Scanner')]")
                        if ($null -ne $node) { return }
                    } catch [System.Xml.XmlException] {
                        # The UI tree may still be transitioning on first startup.
                    }
                }
            }
            Start-Sleep -Seconds 1
        }
        throw "The running APK did not expose the expected Scanner label within 90 seconds. $launchDetails"
    } finally {
        $null = & $adb -s $serial shell rm -f $xmlPath 2>$null
    }
}

function Get-IosSimulator {
    if (-not $IsMacOS) { throw 'Run iOS verification on the macOS lane.' }
    $results = & xcrun simctl list devices booted --json
    if ($LASTEXITCODE -ne 0) { throw 'Unable to list booted simulators.' }
    foreach ($runtime in (($results -join [char]10) | ConvertFrom-Json).devices.PSObject.Properties) {
        if ($runtime.Name -notlike '*SimRuntime.iOS-*') { continue }
        foreach ($device in $runtime.Value) {
            if ($device.name -like 'iPhone*' -and $device.state -eq 'Booted') { return $device.udid }
        }
    }
    throw 'Boot the designated iPhone simulator before running the flow check.'
}

function Test-IosShare {
    if (-not $IsMacOS) { throw 'Run the native Vision fixture on the macOS lane.' }
    $output = '.dart_tool/qrscanner-share-fixture'
    [IO.Directory]::CreateDirectory((Join-Path (Get-Location).ProviderPath '.dart_tool')) | Out-Null
    foreach ($fixture in @('blueprints/flutter-qr-scanner/workspace/tool/ios-share-fixture.swift', 'tool/ios-share-fixture.swift')) {
        Invoke-Checked xcrun @('swiftc', '-parse-as-library', 'ios/ScanShare/ShareViewController.swift', $fixture, '-o', $output)
        Invoke-Checked (Join-Path (Get-Location).ProviderPath $output) @()
    }

    Invoke-Checked flutter @('build', 'ios', '--simulator', '--debug', '--dart-define=QRSCANNER_TEST_MODE=true')
    $extension = 'build/ios/iphonesimulator/Runner.app/PlugIns/ScanShare.appex/Info.plist'
    if (-not (Test-Path -LiteralPath $extension -PathType Leaf)) { throw 'ScanShare.appex is missing from Runner.app.' }
    $extensionPoint = & /usr/libexec/PlistBuddy -c 'Print :NSExtension:NSExtensionPointIdentifier' $extension
    if ($LASTEXITCODE -ne 0 -or ($extensionPoint -join '').Trim() -ne 'com.apple.share-services') {
        throw 'The embedded extension has the wrong extension point.'
    }
    # plutil emits JSON so the dotted entitlement name is read as a literal key.
    foreach ($project in @(@{ Target = 'Runner'; File = 'Runner/Runner.entitlements' }, @{ Target = 'ScanShare'; File = 'ScanShare/ScanShare.entitlements' })) {
        $context = & xcodebuild -project ios/Runner.xcodeproj -target $project.Target -configuration Debug -sdk iphonesimulator -showBuildSettings
        $expected = [regex]::Escape($project.File)
        if ($LASTEXITCODE -ne 0 -or ($context -join [char]10) -notmatch "(?m)^\s*CODE_SIGN_ENTITLEMENTS = $expected\s*$") {
            throw "Expected App Group signing settings for $($project.Target)."
        }
        $json = & plutil -convert json -o - (Join-Path 'ios' $project.File)
        if ($LASTEXITCODE -ne 0) { throw "Unable to inspect $($project.File)." }
        $groups = ($json -join [char]10 | ConvertFrom-Json).'com.apple.security.application-groups'
        if ('group.dev.scanner.qrscanner' -notin $groups) { throw "Missing App Group in $($project.File)." }
    }
}

function Test-AndroidFlow {
    $null = Get-AndroidAdb
    $test = 'integration_test/scanner_flow_test.dart'
    $deviceArgs = @('-d', 'emulator-5554', '--dart-define=QRSCANNER_TEST_MODE=true')
    & flutter test $test @deviceArgs 2>&1 | Tee-Object -Variable testOutput
    $testExit = $LASTEXITCODE
    if ($testExit -eq 0) { return }

    if (($testOutput -join [char]10) -notmatch 'Failed to load [^\r\n]+: Failed to start Dart Development Service\b') {
        throw "flutter failed with exit code $testExit."
    }

    Write-Warning 'Dart Development Service failed before the test loaded. Running the same flow through the Flutter device driver.'
    Invoke-Checked flutter (@('drive', '--no-dds', '--driver=integration_test/scanner_flow_driver.dart', "--target=$test") + $deviceArgs)
}

function Test-IosFlow {
    $device = Get-IosSimulator
    Invoke-Checked flutter @('test', 'integration_test/scanner_flow_test.dart', '-d', $device, '--dart-define=QRSCANNER_TEST_MODE=true')
}

function Test-HostedIos {
    param([ValidateSet('IosShare', 'IosFlow')][string]$Gate)

    $runId = $env:QRSCANNER_IOS_RUN_ID
    if ($runId -notmatch '^[1-9][0-9]*$') { throw 'Set QRSCANNER_IOS_RUN_ID to the completed public iOS native verification run ID.' }
    $origin = & git remote get-url origin
    if ($LASTEXITCODE -ne 0 -or $origin -notmatch '^(?:https://github\.com/|git@github\.com:)(?<repo>[a-z0-9_.-]+/[a-z0-9_.-]+?)(?:\.git)?/?$') {
        throw 'Use the public GitHub application remote as origin for hosted iOS verification.'
    }
    $repository = $Matches.repo
    $run = Invoke-RestMethod -Uri "https://api.github.com/repos/$repository/actions/runs/$runId" -TimeoutSec 30
    $head = [string]$run.head_sha
    if ($head -cnotmatch '^[a-f0-9]{40}$') { throw 'The hosted run has an invalid commit ID.' }
    $lane = if ($Gate -eq 'IosShare') { 'ios-share' } else { 'ios-flow' }
    $branch = "scanner-verify/$lane/$($head.Substring(0, 12))"
    if ($run.path -cnotmatch '^\.github/workflows/ios-native\.yml(?:@.+)?$' -or
        $run.event -cne 'push' -or $run.head_branch -cne $branch -or
        $run.status -cne 'completed' -or $run.conclusion -cne 'success') {
        throw 'The hosted run has not passed the requested iOS gate.'
    }

    Invoke-Checked git @('diff', '--quiet', $head, '--')
    $untracked = & git ls-files --others --exclude-standard
    if ($LASTEXITCODE -ne 0 -or $untracked) {
        throw 'The local source must match the successful iOS candidate without untracked source files.'
    }
}

switch ($Check) {
    'Core' {
        Invoke-Checked flutter @('pub', 'get', '--enforce-lockfile')
        $formatPaths = @('lib', 'test')
        if (Test-Path -LiteralPath 'integration_test' -PathType Container) {
            $formatPaths += 'integration_test'
        }
        Invoke-Checked dart (@('format', '--output=none', '--set-exit-if-changed') + $formatPaths)
        Invoke-Checked flutter @('analyze', '--fatal-infos', '--fatal-warnings')
        Invoke-Checked flutter @('test', 'test')
    }
    'AndroidBoot' { Test-AndroidBoot }
    'AndroidFlow' { Test-AndroidFlow }
    'IosShare' { if ($IsMacOS) { Test-IosShare } else { Test-HostedIos 'IosShare' } }
    'IosFlow' { if ($IsMacOS) { Test-IosFlow } else { Test-HostedIos 'IosFlow' } }
    'Android' {
        Invoke-Checked flutter @('build', 'apk', '--debug', '--dart-define=QRSCANNER_TEST_MODE=true')
        Test-AndroidBoot
        Test-AndroidFlow
    }
    'iOS' {
        Test-IosShare
        $device = Get-IosSimulator
        Invoke-Checked xcrun @('simctl', 'install', $device, 'build/ios/iphonesimulator/Runner.app')
        Invoke-Checked xcrun @('simctl', 'launch', $device, 'dev.scanner.qrscanner')
        Test-IosFlow
    }
    'HostedBuild' {
        $native = Get-Content -Raw -LiteralPath '.github/workflows/ios-native.yml'
        $verify = Get-Content -Raw -LiteralPath '.github/workflows/verify.yml'
        $release = Get-Content -Raw -LiteralPath '.github/workflows/release.yml'
        foreach ($required in @('scanner-verify/ios-share/**', 'scanner-verify/ios-flow/**', '3d3c42e5aac5ba805825da76410c181273ba90b1', '-Check IosShare', '-Check IosFlow', 'macos-26')) {
            if (-not $native.Contains($required)) { throw "Early iOS workflow is missing: $required" }
        }
        foreach ($required in @('3d3c42e5aac5ba805825da76410c181273ba90b1', 'install-flutter.ps1', '-Check Core', '-Check Android', '-Check iOS', 'macos-26')) {
            if (-not $verify.Contains($required)) { throw "Verify workflow is missing: $required" }
        }
        foreach ($required in @('workflow_dispatch', 'environment: store-release', 'release.ps1', 'macos-26', 'cf430e030ddbb5b0abf93d22962f4752f3646cd9')) {
            if (-not $release.Contains($required)) { throw "Release workflow is missing: $required" }
        }
        if (($native + $verify) -match '(?m)\$\{\{\s*secrets\.' -or $release -match '(?im)\b(altool|fastlane|notarytool|upload-to-app-store|upload-to-play-store)\b') {
            throw 'A verification workflow references secrets, or release workflow contains a direct upload.'
        }
        if ($release -cnotmatch '(?m)^jobs:\r?\n  sign:\r?\n    if: \$\{\{ github\.event\.repository\.private == true \}\}\r?$' -or
            (($release -split '(?m)^jobs:\r?\n', 2)[-1] -match '(?m)^  (?!sign:)[a-zA-Z_][\w-]*:')) {
            throw 'The release workflow must have one sign job guarded by repository privacy.'
        }
        $tokens = $null
        $errors = $null
        $null = [System.Management.Automation.Language.Parser]::ParseFile((Resolve-Path 'tool/release.ps1').Path, [ref]$tokens, [ref]$errors)
        if ($errors.Count -gt 0) { throw 'Release script contains a PowerShell syntax error.' }
    }
    'Checkpoints' {
        $canonical = @(Get-Content -Raw -LiteralPath 'blueprints/flutter-qr-scanner/tasks.json' | ConvertFrom-Json)
        $tasks = @(Get-Content -Raw -LiteralPath '.architect/flutter-qr-scanner/tasks.json' | ConvertFrom-Json)
        if (-not $canonical.Count -or $canonical.Count -ne $tasks.Count) { throw 'The local and canonical task graphs differ.' }
        for ($index = 0; $index -lt $tasks.Count; $index++) {
            $task = $tasks[$index]
            if ($task.status -ne 'done') { throw "Task is not done: $($task.id)" }
            $task.PSObject.Properties.Remove('status')
            $canonical[$index].PSObject.Properties.Remove('status')
            if ((ConvertTo-Json -InputObject $task -Depth 10 -Compress) -cne (ConvertTo-Json -InputObject $canonical[$index] -Depth 10 -Compress)) {
                throw "The local task differs from the canonical task: $($task.id)"
            }
            Invoke-Checked git @('rev-parse', '--verify', '--quiet', "refs/tags/$($task.checkpoint)")
        }
        $criticalPaths = @(
            '.gitignore', 'AGENTS.md', 'analysis_options.yaml', 'dart_test.yaml',
            'pubspec.yaml', 'pubspec.lock', 'tool/bootstrap.ps1', 'tool/verify.ps1',
            'android/gradle/wrapper/gradle-wrapper.properties',
            'ios/Runner/Runner.entitlements', 'ios/ScanShare/ScanShare.entitlements',
            '.github/workflows/ios-native.yml', '.github/workflows/verify.yml', '.github/workflows/release.yml'
        )
        foreach ($path in $criticalPaths) {
            Invoke-Checked git @('ls-files', '--error-unmatch', '--', $path)
        }
        $manifestCommits = & git log --diff-filter=A --format=%H -- pubspec.yaml
        if ($LASTEXITCODE -ne 0 -or -not $manifestCommits) { throw 'Unable to identify the first Flutter scaffold commit.' }
        $firstManifestCommit = @($manifestCommits)[-1]
        $priorIgnore = & git ls-tree --name-only "$firstManifestCommit^" -- .gitignore
        if ($LASTEXITCODE -ne 0 -or $priorIgnore -cnotcontains '.gitignore') {
            throw 'The parent of the first Flutter manifest commit must already track the root ignore rules.'
        }
    }
}
exit 0

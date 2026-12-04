#Requires -Version 7.3
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
$sdk = $env:ANDROID_HOME
if (-not $sdk) { $sdk = $env:ANDROID_SDK_ROOT }
if (-not $sdk) { throw 'Set ANDROID_HOME to the installed Android SDK.' }

$env:ANDROID_AVD_HOME = Join-Path (Get-Location).ProviderPath '.dart_tool/avd'
[IO.Directory]::CreateDirectory($env:ANDROID_AVD_HOME) | Out-Null
$adb = Join-Path $sdk $(if ($IsWindows) { 'platform-tools/adb.exe' } else { 'platform-tools/adb' })
$avd = Join-Path $sdk $(if ($IsWindows) { 'cmdline-tools/latest/bin/avdmanager.bat' } else { 'cmdline-tools/latest/bin/avdmanager' })
$emulator = Join-Path $sdk $(if ($IsWindows) { 'emulator/emulator.exe' } else { 'emulator/emulator' })
foreach ($tool in @($adb, $avd, $emulator)) {
    if (-not (Test-Path -LiteralPath $tool -PathType Leaf)) { throw "Missing Android SDK tool: $tool" }
}

$serial = 'emulator-5554'
$current = & $adb devices
if ($LASTEXITCODE -ne 0) { throw 'Unable to enumerate Android devices.' }
if (($current -join ' ') -match '\bemulator-5554\b') {
    $existingName = & $adb -s $serial emu avd name
    if ($LASTEXITCODE -ne 0 -or 'qrscanner-ci' -notin $existingName) {
        throw 'Port 5554 is occupied by a different emulator.'
    }
} else {
    $image = 'system-images;android-36;google_apis;x86_64'
    $imageDir = Join-Path $sdk 'system-images/android-36/google_apis/x86_64'
    if (-not (Test-Path -LiteralPath $imageDir -PathType Container)) {
        throw "Install Android system image $image before running the emulator."
    }
    if (-not (Test-Path -LiteralPath (Join-Path $env:ANDROID_AVD_HOME 'qrscanner-ci.ini'))) {
        'no' | & $avd create avd --name qrscanner-ci --package $image
        if ($LASTEXITCODE -ne 0) { throw 'Unable to create qrscanner-ci AVD.' }
    }
    $options = @{
        FilePath = $emulator
        ArgumentList = @('-avd', 'qrscanner-ci', '-port', '5554', '-no-window', '-no-audio', '-no-boot-anim', '-no-snapshot', '-gpu', 'swiftshader')
    }
    if ($IsWindows) { $options.WindowStyle = 'Hidden' }
    Start-Process @options
}
$bootClock = [Diagnostics.Stopwatch]::StartNew()
while ($bootClock.Elapsed.TotalSeconds -lt 300) {
    $ready = & $adb -s $serial shell getprop sys.boot_completed 2>$null
    if ($LASTEXITCODE -eq 0 -and ($ready -join '').Trim() -eq '1') {
        Write-Output $serial
        exit 0
    }
    Start-Sleep -Seconds 2
}
$state = ((& $adb -s $serial get-state 2>$null) -join '').Trim()
if ($LASTEXITCODE -ne 0 -or -not $state) { $state = 'unavailable' }
throw "The Android emulator did not finish booting within 300 seconds. Last ADB state: $state."

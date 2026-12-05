#Requires -Version 7.3
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidateSet('Android', 'iOS')]
    [string]$Platform,
    [switch]$SelfTest,
    [switch]$Preflight
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false

$bundleId = 'dev.scanner.qrscanner'
$extensionId = "$bundleId.ScanShare"
$appGroup = "group.$bundleId"
$publicUrls = @('QRSCANNER_PRIVACY_URL', 'QRSCANNER_TERMS_URL', 'QRSCANNER_SUPPORT_URL')
$platformSettings = @{
    Android = @(
        'QRSCANNER_RC_ANDROID_PUBLIC_KEY', 'QRSCANNER_ANDROID_KEYSTORE_BASE64',
        'QRSCANNER_ANDROID_STORE_PASSWORD', 'QRSCANNER_ANDROID_KEY_PASSWORD',
        'QRSCANNER_ANDROID_KEY_ALIAS', 'QRSCANNER_ANDROID_CERT_SHA256'
    )
    iOS = @(
        'QRSCANNER_RC_IOS_PUBLIC_KEY', 'QRSCANNER_IOS_TEAM_ID',
        'QRSCANNER_IOS_P12_BASE64', 'QRSCANNER_IOS_P12_PASSWORD',
        'QRSCANNER_IOS_RUNNER_PROFILE_BASE64', 'QRSCANNER_IOS_SHARE_PROFILE_BASE64'
    )
}

function Get-ReleaseSettings([string]$Target, [scriptblock]$ReadSetting) {
    $settings = @{}
    foreach ($name in $publicUrls + $platformSettings[$Target]) {
        $value = & $ReadSetting $name
        if ([string]::IsNullOrWhiteSpace($value)) { throw $name }
        $settings[$name] = [string]$value
    }
    foreach ($name in $publicUrls) {
        $uri = $null
        if (-not [Uri]::TryCreate($settings[$name], [UriKind]::Absolute, [ref]$uri) -or
            $uri.Scheme -cne 'https' -or -not $uri.Host -or $uri.UserInfo) {
            throw $name
        }
    }
    foreach ($name in $platformSettings[$Target] | Where-Object { $_.EndsWith('_BASE64') }) {
        try {
            if ($settings[$name].Length -gt 7MB -or
                [Convert]::FromBase64String($settings[$name]).Length -eq 0) {
                throw $name
            }
        } catch {
            throw $name
        }
    }
    if ($Target -eq 'Android') {
        $name = 'QRSCANNER_ANDROID_CERT_SHA256'
        $settings[$name] = ($settings[$name] -replace '[:\s]', '').ToUpperInvariant()
        if ($settings[$name] -cnotmatch '^[A-F0-9]{64}$') { throw $name }
    } elseif ($settings['QRSCANNER_IOS_TEAM_ID'] -cnotmatch '^[A-Z0-9]{10}$') {
        throw 'QRSCANNER_IOS_TEAM_ID'
    }
    return $settings
}

function Get-ArtifactPath([string]$Root, [string]$Target) {
    if ($Target -eq 'Android') {
        return Join-Path $Root 'build/app/outputs/bundle/release/app-release.aab'
    }
    return Join-Path $Root 'build/ios/ipa/Runner.ipa'
}

function Resolve-Artifact([string]$Root, [string]$Target) {
    $expected = Get-ArtifactPath $Root $Target
    $artifact = Get-Item -LiteralPath $expected -ErrorAction SilentlyContinue
    if ($null -eq $artifact -or $artifact.PSIsContainer -or $artifact.Length -eq 0) {
        throw "Expected release artifact: $expected"
    }
    if ($Target -eq 'iOS') {
        $packages = @(Get-ChildItem -LiteralPath $artifact.DirectoryName -File -Filter '*.ipa')
        if ($packages.Count -ne 1 -or $packages[0].Name -cne 'Runner.ipa') {
            throw 'Expected exactly one exported Runner.ipa.'
        }
    }
    return $artifact.FullName
}

function Invoke-Checked([string]$Program, [string[]]$Parameters) {
    & $Program @Parameters
    if ($LASTEXITCODE -ne 0) { throw "$Program failed with exit code $LASTEXITCODE." }
}

function Remove-ReleaseTemp([IO.DirectoryInfo]$Directory) {
    if (-not $Directory.Exists) { return }
    $resolved = (Resolve-Path -LiteralPath $Directory.FullName).ProviderPath
    $parent = (Resolve-Path -LiteralPath $Directory.Parent.FullName).ProviderPath
    $comparison = if ($IsWindows) { [StringComparison]::OrdinalIgnoreCase } else { [StringComparison]::Ordinal }
    $expected = [IO.Path]::GetFullPath((Join-Path $parent $Directory.Name))
    if (-not [string]::Equals($resolved, $expected, $comparison) -or
        -not $Directory.Name.StartsWith('qrscanner-release-', [StringComparison]::Ordinal)) {
        throw 'Unexpected release cleanup path.'
    }
    Remove-Item -LiteralPath $resolved -Recurse -Force
}

function Invoke-SelfTest([string]$Target) {
    $synthetic = @{}
    foreach ($name in $publicUrls + $platformSettings[$Target]) {
        $synthetic[$name] = switch -Regex ($name) {
            '_URL$' { 'https://example.invalid/policy'; break }
            '_BASE64$' { 'AA=='; break }
            '_SHA256$' { 'A' * 64; break }
            '_TEAM_ID$' { 'TESTTEAM01'; break }
            default { 'synthetic-setting' }
        }
    }
    $null = Get-ReleaseSettings $Target { param($name) $synthetic[$name] }
    foreach ($name in $synthetic.Keys) {
        $inputs = $synthetic.Clone()
        $inputs.Remove($name)
        $missing = $null
        try {
            $null = Get-ReleaseSettings $Target { param($key) $inputs[$key] }
        } catch {
            $missing = $_.Exception.Message
        }
        if ($missing -cne $name) { throw "Self-test did not reject $name." }
    }

    $scratch = [IO.Directory]::CreateTempSubdirectory('qrscanner-release-')
    try {
        $relative = if ($Target -eq 'Android') {
            'build/app/outputs/bundle/release/app-release.aab'
        } else {
            'build/ios/ipa/Runner.ipa'
        }
        $path = Join-Path $scratch.FullName $relative
        if ((Get-ArtifactPath $scratch.FullName $Target) -cne $path) {
            throw 'Release artifact target changed.'
        }
        [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($path)) | Out-Null
        [IO.File]::WriteAllText($path, 'synthetic artifact')
        if ((Resolve-Artifact $scratch.FullName $Target) -cne $path) {
            throw 'Artifact resolver selected a different package.'
        }
        if ($Target -eq 'iOS') {
            $extra = Join-Path ([IO.Path]::GetDirectoryName($path)) 'Second.ipa'
            [IO.File]::WriteAllText($extra, 'synthetic artifact')
            $rejected = $false
            try { $null = Resolve-Artifact $scratch.FullName $Target } catch { $rejected = $true }
            if (-not $rejected) { throw 'Artifact resolver accepted multiple iOS packages.' }
        }
    } finally {
        Remove-ReleaseTemp $scratch
    }
    Write-Output "$Target release self-test passed."
}

function Get-JavaTool([string]$Name) {
    if ($env:JAVA_HOME) {
        $binary = if ($IsWindows) { "$Name.exe" } else { $Name }
        $candidate = Join-Path $env:JAVA_HOME "bin/$binary"
        if (Test-Path -LiteralPath $candidate -PathType Leaf) { return $candidate }
    }
    return (Get-Command $Name -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
}

function Build-Android([hashtable]$Settings, [string]$Temporary, [string]$Defines, [string]$Root) {
    $keystore = Join-Path $Temporary 'upload.jks'
    [IO.File]::WriteAllBytes($keystore, [Convert]::FromBase64String($Settings['QRSCANNER_ANDROID_KEYSTORE_BASE64']))
    $prior = $env:QRSCANNER_ANDROID_KEYSTORE_PATH
    try {
        $env:QRSCANNER_ANDROID_KEYSTORE_PATH = $keystore
        Invoke-Checked flutter @('build', 'appbundle', '--release', '--no-pub', "--dart-define-from-file=$Defines")
        $artifact = Resolve-Artifact $Root 'Android'
        $jarsigner = Get-JavaTool jarsigner
        $signature = & $jarsigner '-J-Duser.language=en' -verify $artifact
        if ($LASTEXITCODE -ne 0 -or ($signature -join [char]10) -notmatch '(?im)^\s*jar verified\.') {
            throw 'The Android bundle signature did not verify.'
        }
        $keytool = Get-JavaTool keytool
        $certificate = & $keytool '-J-Duser.language=en' -printcert -jarfile $artifact
        if ($LASTEXITCODE -ne 0) { throw 'Could not read the Android signing certificate.' }
        $report = $certificate -join [char]10
        $fingerprint = [regex]::Match($report, '(?im)^\s*SHA256:\s*([0-9a-f:]+)\s*$')
        $actual = $fingerprint.Groups[1].Value.Replace(':', '').ToUpperInvariant()
        if ($actual -cne $Settings['QRSCANNER_ANDROID_CERT_SHA256'] -or $report -match '(?i)\bCN=Android Debug\b') {
            throw 'The Android bundle was not signed with the configured upload certificate.'
        }
        Write-Output $artifact
    } finally {
        $env:QRSCANNER_ANDROID_KEYSTORE_PATH = $prior
    }
}

function Get-PlistValue([string]$Path, [string]$Key) {
    $value = & /usr/libexec/PlistBuddy -c "Print :$Key" $Path 2>$null
    if ($LASTEXITCODE -ne 0) { return $null }
    return ($value -join [Environment]::NewLine).Trim()
}

function Read-Profile([string]$Source, [string]$Plist, [string]$Team, [string]$Application) {
    Invoke-Checked /usr/bin/security @('cms', '-D', '-i', $Source, '-o', $Plist)
    $name = Get-PlistValue $Plist 'Name'
    $identifier = Get-PlistValue $Plist 'UUID'
    $group = Get-PlistValue $Plist 'Entitlements:com.apple.security.application-groups:0'
    $extraGroup = Get-PlistValue $Plist 'Entitlements:com.apple.security.application-groups:1'
    $uuid = [Guid]::Empty
    $document = [xml](Get-Content -Raw -LiteralPath $Plist)
    $expiryNode = $document.SelectSingleNode('/plist/dict/key[.="ExpirationDate"]/following-sibling::date[1]')
    $expires = [DateTimeOffset]::MinValue
    if (-not $name -or $name -match '[\r\n]' -or
        -not [Guid]::TryParseExact($identifier, 'D', [ref]$uuid) -or
        (Get-PlistValue $Plist 'TeamIdentifier:0') -cne $Team -or
        (Get-PlistValue $Plist 'Entitlements:application-identifier') -cne "$Team.$Application" -or
        (Get-PlistValue $Plist 'Entitlements:get-task-allow') -cne 'false' -or
        (Get-PlistValue $Plist 'ProvisionedDevices') -or
        (Get-PlistValue $Plist 'ProvisionsAllDevices') -eq 'true' -or
        $group -cne $appGroup -or $extraGroup -or -not $expiryNode -or
        -not [DateTimeOffset]::TryParse($expiryNode.InnerText, [ref]$expires) -or
        $expires -le [DateTimeOffset]::UtcNow) {
        throw "The distribution profile does not match $Application."
    }
    return @{ Name = $name; Uuid = $identifier; File = $Source }
}

function Confirm-IosApp([string]$Bundle) {
    if (-not (Test-Path -LiteralPath $Bundle -PathType Container)) {
        throw 'The signed Runner app is missing.'
    }
    $extension = Join-Path $Bundle 'PlugIns/ScanShare.appex'
    if (-not (Test-Path -LiteralPath $extension -PathType Container)) {
        throw 'The signed ScanShare extension is missing.'
    }
    Invoke-Checked /usr/bin/codesign @('--verify', '--deep', '--strict', $Bundle)
    Invoke-Checked /usr/bin/codesign @('--verify', '--strict', $extension)
}

function Build-Ios([hashtable]$Settings, [string]$Temporary, [string]$Defines, [string]$Root) {
    if (-not $IsMacOS) { throw 'Use the macOS signing lane for iOS.' }
    $team = $Settings['QRSCANNER_IOS_TEAM_ID']
    $certificate = Join-Path $Temporary 'distribution.p12'
    $runnerFile = Join-Path $Temporary 'runner.mobileprovision'
    $shareFile = Join-Path $Temporary 'share.mobileprovision'
    [IO.File]::WriteAllBytes($certificate, [Convert]::FromBase64String($Settings['QRSCANNER_IOS_P12_BASE64']))
    [IO.File]::WriteAllBytes($runnerFile, [Convert]::FromBase64String($Settings['QRSCANNER_IOS_RUNNER_PROFILE_BASE64']))
    [IO.File]::WriteAllBytes($shareFile, [Convert]::FromBase64String($Settings['QRSCANNER_IOS_SHARE_PROFILE_BASE64']))
    $runner = Read-Profile $runnerFile (Join-Path $Temporary 'runner.plist') $team $bundleId
    $share = Read-Profile $shareFile (Join-Path $Temporary 'share.plist') $team $extensionId
    if ($runner.Uuid -ceq $share.Uuid -or $runner.Name -ceq $share.Name) {
        throw 'Runner and ScanShare need distinct distribution profiles.'
    }

    $profileDirectory = Join-Path ([Environment]::GetFolderPath('UserProfile')) 'Library/Developer/Xcode/UserData/Provisioning Profiles'
    [IO.Directory]::CreateDirectory($profileDirectory) | Out-Null
    $installed = [Collections.Generic.List[string]]::new()
    $keychain = Join-Path $Temporary 'release.keychain-db'
    $keychainPassword = [Guid]::NewGuid().ToString('N')
    $previousKeychains = @(& /usr/bin/security list-keychains -d user | ForEach-Object { $_.Trim().Trim('"') })
    if ($LASTEXITCODE -ne 0) { throw 'Could not read the user keychain search list.' }
    $created = $false
    $changedSearch = $false
    try {
        foreach ($profile in @($runner, $share)) {
            $destination = Join-Path $profileDirectory "$($profile.Uuid).mobileprovision"
            if (Test-Path -LiteralPath $destination) {
                if ((Get-FileHash -LiteralPath $destination).Hash -cne (Get-FileHash -LiteralPath $profile.File).Hash) {
                    throw 'An installed profile has the same identifier and different contents.'
                }
                continue
            }
            [IO.File]::Copy($profile.File, $destination, $false)
            $installed.Add($destination)
        }
        Invoke-Checked /usr/bin/security @('create-keychain', '-p', $keychainPassword, $keychain)
        $created = $true
        Invoke-Checked /usr/bin/security @('set-keychain-settings', '-lut', '7200', $keychain)
        Invoke-Checked /usr/bin/security @('unlock-keychain', '-p', $keychainPassword, $keychain)
        Invoke-Checked /usr/bin/security (@('list-keychains', '-d', 'user', '-s', $keychain) + $previousKeychains)
        $changedSearch = $true
        Invoke-Checked /usr/bin/security @('import', $certificate, '-k', $keychain, '-P',
            $Settings['QRSCANNER_IOS_P12_PASSWORD'], '-T', '/usr/bin/codesign')
        Invoke-Checked /usr/bin/security @('set-key-partition-list', '-S', 'apple-tool:,apple:,codesign:',
            '-s', '-k', $keychainPassword, $keychain)
        $identities = & /usr/bin/security find-identity -v -p codesigning $keychain
        if ($LASTEXITCODE -ne 0 -or ($identities -join [char]10) -notmatch 'Apple Distribution:') {
            throw 'The distribution certificate has no usable Apple Distribution identity.'
        }

        Invoke-Checked flutter @('build', 'ios', '--release', '--config-only', '--no-codesign', '--no-pub',
            "--dart-define-from-file=$Defines")
        $archive = Join-Path $Root 'build/ios/archive/Runner.xcarchive'
        Invoke-Checked xcodebuild @(
            '-workspace', 'ios/Runner.xcworkspace', '-scheme', 'Runner', '-configuration', 'Release',
            '-destination', 'generic/platform=iOS', '-archivePath', $archive,
            "DEVELOPMENT_TEAM=$team", 'QR_RELEASE_SIGN_STYLE=Manual', 'QR_RELEASE_SIGN_IDENTITY=Apple Distribution',
            "QR_APP_PROFILE=$($runner.Name)", "QR_SHARE_PROFILE=$($share.Name)", 'archive'
        )
        Confirm-IosApp (Join-Path $archive 'Products/Applications/Runner.app')

        $options = Join-Path $Temporary 'ExportOptions.plist'
        $runnerName = [Security.SecurityElement]::Escape($runner.Name)
        $shareName = [Security.SecurityElement]::Escape($share.Name)
        $exportSettings = @"
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "https://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>export</string>
  <key>signingStyle</key><string>manual</string>
  <key>signingCertificate</key><string>Apple Distribution</string>
  <key>teamID</key><string>$team</string>
  <key>provisioningProfiles</key><dict>
    <key>$bundleId</key><string>$runnerName</string>
    <key>$extensionId</key><string>$shareName</string>
  </dict>
</dict></plist>
"@
        [IO.File]::WriteAllText($options, $exportSettings)
        Invoke-Checked xcodebuild @('-exportArchive', '-archivePath', $archive,
            '-exportOptionsPlist', $options, '-exportPath', (Join-Path $Root 'build/ios/ipa'))
        $artifact = Resolve-Artifact $Root 'iOS'
        $inspection = Join-Path $Temporary 'exported'
        Invoke-Checked /usr/bin/ditto @('-x', '-k', $artifact, $inspection)
        Confirm-IosApp (Join-Path $inspection 'Payload/Runner.app')
        Write-Output $artifact
    } finally {
        if ($changedSearch) {
            & /usr/bin/security list-keychains -d user -s @previousKeychains
        }
        if ($created) { & /usr/bin/security delete-keychain $keychain }
        foreach ($profile in $installed) { Remove-Item -LiteralPath $profile -Force }
    }
}

if ($SelfTest) {
    Invoke-SelfTest $Platform
    exit 0
}

$signing = Get-ReleaseSettings $Platform { param($name) [Environment]::GetEnvironmentVariable($name) }
if ($Preflight) { exit 0 }

foreach ($name in $platformSettings[$Platform] | Where-Object {
    $_.EndsWith('_BASE64') -or $_ -eq 'QRSCANNER_IOS_P12_PASSWORD'
}) {
    [Environment]::SetEnvironmentVariable($name, $null)
}

$sourceRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).ProviderPath
$work = [IO.Directory]::CreateTempSubdirectory('qrscanner-release-')
Push-Location -LiteralPath $sourceRoot
try {
    $publicKey = if ($Platform -eq 'Android') { 'QRSCANNER_RC_ANDROID_PUBLIC_KEY' } else { 'QRSCANNER_RC_IOS_PUBLIC_KEY' }
    $publicDefines = @{}
    foreach ($name in $publicUrls + @($publicKey)) { $publicDefines[$name] = $signing[$name] }
    $defineFile = Join-Path $work.FullName 'dart-defines.json'
    [IO.File]::WriteAllText($defineFile, ($publicDefines | ConvertTo-Json -Compress))
    if ($Platform -eq 'Android') {
        Build-Android $signing $work.FullName $defineFile $sourceRoot
    } else {
        Build-Ios $signing $work.FullName $defineFile $sourceRoot
    }
} finally {
    Pop-Location
    Remove-ReleaseTemp $work
}
exit 0

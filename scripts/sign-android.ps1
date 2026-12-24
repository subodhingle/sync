# SPDX-License-Identifier: GPL-3.0-only
# Sign an unsigned, zipaligned Flutter APK. Run from the release checkout.
# InitializeKey is only for the first release of a new application identity.
[CmdletBinding()]
param(
    [switch]$InitializeKey,
    [string]$Apk = 'build\app\outputs\flutter-apk\app-release.apk',
    [string]$Destination = 'release-output\SyncWave.apk',
    [string]$BuildToolsVersion = '36.0.0'
)

$ErrorActionPreference = 'Stop'
if ($env:OS -ne 'Windows_NT') { throw 'This helper uses Windows user secret protection. On other systems use Android apksigner.' }
if (-not $env:ANDROID_HOME) { throw 'Set ANDROID_HOME to your Android SDK.' }
$tools = Join-Path $env:ANDROID_HOME "build-tools\$BuildToolsVersion"
$signer = Join-Path $tools 'apksigner.bat'
$align = Join-Path $tools 'zipalign.exe'
$vault = Join-Path $HOME '.android\syncwave-release'
$keystore = Join-Path $vault 'syncwave.p12'
$secret = Join-Path $vault 'password.dpapi'
$aliasName = 'syncwave'
if (-not (Test-Path -LiteralPath $signer -PathType Leaf)) { throw "Missing $signer" }
$inputFile = (Resolve-Path -LiteralPath $Apk).ProviderPath
$outputFile = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Destination)
if (Test-Path -LiteralPath $outputFile) { throw 'Output exists. Use a different Destination to preserve it.' }
[IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($outputFile)) | Out-Null
& $align -c -P 16 4 $inputFile
if ($LASTEXITCODE -ne 0) { throw 'The APK must be aligned before signing.' }

if ($InitializeKey) {
    if (Test-Path -LiteralPath $vault) { throw "Refusing to replace an existing signing directory." }
    [IO.Directory]::CreateDirectory($vault) | Out-Null
    $userSid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    & icacls.exe $vault /inheritance:r /grant:r "*$($userSid):(OI)(CI)F" '*S-1-5-18:(OI)(CI)F' | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'Could not restrict access to the signing folder.' }
    $bytes = New-Object byte[] 48
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    try { $rng.GetBytes($bytes) } finally { $rng.Dispose() }
    $secure = ConvertTo-SecureString -String ([Convert]::ToBase64String($bytes)) -AsPlainText -Force
    [Array]::Clear($bytes,0,$bytes.Length)
    $secure | ConvertFrom-SecureString | Set-Content -LiteralPath $secret -Encoding ascii
} else {
    if (-not (Test-Path -LiteralPath $keystore) -or -not (Test-Path -LiteralPath $secret)) {
        throw 'Restore the signing key first. Never replace a published signing identity.'
    }
    $secure = Get-Content -LiteralPath $secret | ConvertTo-SecureString
}

try {
    $env:SYNCWAVE_SIGNING_PASS = [Net.NetworkCredential]::new('', $secure).Password
    if ($InitializeKey) {
        & keytool.exe -genkeypair -keystore $keystore -alias $aliasName -storetype PKCS12 -keyalg RSA -keysize 4096 -sigalg SHA256withRSA -validity 10950 -dname 'CN=SyncWave Android Release' -storepass:env SYNCWAVE_SIGNING_PASS -keypass:env SYNCWAVE_SIGNING_PASS -noprompt
        if ($LASTEXITCODE -ne 0) { throw 'Signing key initialization failed.' }
    }
    & $signer sign --ks $keystore --ks-key-alias $aliasName --ks-pass env:SYNCWAVE_SIGNING_PASS --key-pass env:SYNCWAVE_SIGNING_PASS --v4-signing-enabled false --out $outputFile $inputFile
    if ($LASTEXITCODE -ne 0) { throw 'Signing failed.' }
} finally {
    [Environment]::SetEnvironmentVariable('SYNCWAVE_SIGNING_PASS',$null,'Process')
    $secure.Dispose()
}

& $signer verify --verbose --print-certs $outputFile
if ($LASTEXITCODE -ne 0) { throw 'Signature verification failed.' }
& $align -c -P 16 4 $outputFile
if ($LASTEXITCODE -ne 0) { throw 'Signed APK alignment failed.' }
Get-FileHash -LiteralPath $outputFile -Algorithm SHA256

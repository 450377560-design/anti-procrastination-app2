# Local Android signing. No credentials are stored in the checkout.
[CmdletBinding()]
param([switch]$Initialize)
$ErrorActionPreference = 'Stop'
$planDirectory = Join-Path ([Environment]::GetFolderPath('UserProfile')) '.android'
$planStore = Join-Path $planDirectory 'plan-focus-release.p12'
$planVault = Join-Path $planDirectory 'plan-focus-pass.clixml'
$planTool = Join-Path $env:JAVA_HOME 'bin/keytool.exe'
if ($Initialize) {
    if ((Test-Path -LiteralPath $planStore) -or (Test-Path -LiteralPath $planVault)) {
        throw 'Signing material already exists. Never replace it automatically.'
    }
    $planRandom = [byte[]]::new(32)
    $planRng = [Security.Cryptography.RandomNumberGenerator]::Create()
    $planRng.GetBytes($planRandom)
    $planRng.Dispose()
    $planSecure = ConvertTo-SecureString ([Convert]::ToBase64String($planRandom)) -AsPlainText -Force
    $planSecure | Export-Clixml -LiteralPath $planVault -NoClobber
}
$planSecure = Import-Clixml -LiteralPath $planVault
try {
    $env:PLAN_SIGN_STORE=$planStore
    $env:PLAN_SIGN_PASSWORD=[System.Net.NetworkCredential]::new('plan',$planSecure).Password
    if ($Initialize) {
        & $planTool -genkeypair -keystore $planStore -storetype PKCS12 -storepass:env PLAN_SIGN_PASSWORD -keypass:env PLAN_SIGN_PASSWORD -alias planrelease -keyalg RSA -keysize 3072 -validity 11000 -dname 'CN=Plan and Focus, OU=Android' -noprompt
        if ($LASTEXITCODE -ne 0) { throw 'Signing key generation failed.' }
    } else {
        if (-not (Test-Path -LiteralPath $planStore)) { throw 'Missing signing key.' }
        $env:ANTIPRO_STABLE='true'
        $env:ANTIPRO_PARALLEL='false'
        $env:ANTIPRO_PREVIEW='false'
        & flutter build apk --release --no-pub --target-platform android-arm64
        if ($LASTEXITCODE -ne 0) { throw 'Release build failed.' }
    }
} finally {
    $env:PLAN_SIGN_PASSWORD=$null
    $env:PLAN_SIGN_STORE=$null
    $env:ANTIPRO_STABLE=$null
}

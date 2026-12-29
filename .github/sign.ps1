# Signs the Windows files, so that Windows can tell who made them.
#
#   sign.ps1 -Prepare release   gets Microsoft's signing tool. Signing in to Azure comes before.
#   sign.ps1 -Prepare try       makes up a certificate that only this computer trusts
#   sign.ps1 <file>             signs a file and checks the result
#
# The first two leave a settings file for "tauri bundle --config". With it, Tauri calls the third
# for the program, the uninstaller and the installer. It has to be Tauri that does this, because it
# writes the kind of package into the program just before, which would break an earlier signature.
#
# None of this is in tauri.conf.json: what is in there counts for the text by which managers in a
# modded lobby compare themselves, and signing doesn't change what the program does.
param(
    [Parameter(Position = 0)][string]$File,
    [ValidateSet('release', 'try')][string]$Prepare
)
$ErrorActionPreference = 'Stop'
# A failed try to sign is looked at below, and mustn't end this script.
$PSNativeCommandUseErrorActionPreference = $false

function Set-JobValue($name, $value) {
    Set-Item "env:$name" $value
    "$name=$value" | Add-Content $env:GITHUB_ENV
}

if ($Prepare) {
    $dir = "$env:RUNNER_TEMP\signing-$Prepare"
    New-Item -ItemType Directory $dir | Out-Null
    if ($Prepare -eq 'release') {
        foreach ($name in 'SIGNING_ENDPOINT', 'SIGNING_ACCOUNT', 'SIGNING_PROFILE') {
            if (![Environment]::GetEnvironmentVariable($name)) { throw "$name is missing in the environment 'release' on GitHub" }
        }
        # To update it, look up the newest version on nuget.org and its SHA-256.
        $version = '1.0.151'
        $sum = '35375a4bc4e1102da729fc3d8d9925f774c3baae6b8b7ff6398d948ca9ab0d8a'
        $id = 'microsoft.artifactsigning.client'
        Invoke-WebRequest "https://api.nuget.org/v3-flatcontainer/$id/$version/$id.$version.nupkg" -OutFile "$dir\client.zip"
        if ((Get-FileHash "$dir\client.zip" -Algorithm SHA256).Hash -ne $sum) { throw 'The signing tool is not the one we know' }
        Expand-Archive "$dir\client.zip" "$dir\client"
        # Only the sign-in that the job made a moment ago.
        @{
            Endpoint = $env:SIGNING_ENDPOINT
            CodeSigningAccountName = $env:SIGNING_ACCOUNT
            CertificateProfileName = $env:SIGNING_PROFILE
            ExcludeCredentials = @(
                'EnvironmentCredential', 'WorkloadIdentityCredential', 'ManagedIdentityCredential',
                'SharedTokenCacheCredential', 'VisualStudioCredential', 'VisualStudioCodeCredential',
                'AzurePowerShellCredential', 'AzureDeveloperCliCredential', 'InteractiveBrowserCredential'
            )
        } | ConvertTo-Json | Set-Content "$dir\account.json"
        Set-JobValue SIGN_LIBRARY "$dir\client\bin\x64\Azure.CodeSigning.Dlib.dll"
        Set-JobValue SIGN_ACCOUNT "$dir\account.json"
        Set-JobValue SIGN_CERTIFICATE ''
    } else {
        $made = New-SelfSignedCertificate -Type CodeSigningCert -Subject 'CN=Made up for a try' -CertStoreLocation Cert:\CurrentUser\My
        # Among the computer's own, because Windows would ask somebody about the user's.
        $public = Get-Item "Cert:\CurrentUser\My\$($made.Thumbprint)"
        $trusted = [Security.Cryptography.X509Certificates.X509Store]::new('Root', 'LocalMachine')
        $trusted.Open('ReadWrite')
        $trusted.Add([Security.Cryptography.X509Certificates.X509Certificate2]::new($public.RawData))
        $trusted.Close()
        Set-JobValue SIGN_CERTIFICATE $made.Thumbprint
    }
    $command = @{ cmd = 'pwsh'; args = @('-NoProfile', '-NonInteractive', '-File', $PSCommandPath, '%1') }
    @{ bundle = @{ windows = @{ signCommand = $command } } } | ConvertTo-Json -Depth 9 | Set-Content "$dir\tauri.json"
    Set-JobValue SIGN_CONFIG "$dir\tauri.json"
    exit 0
}

$File = (Resolve-Path -LiteralPath $File).Path
$tool = Get-Item "${env:ProgramFiles(x86)}\Windows Kits\10\bin\10.*\x64\signtool.exe" |
    Sort-Object { [version]$_.Directory.Parent.Name } | Select-Object -Last 1
if (!$tool) { throw 'signtool is not on this computer' }
$how = @('sign', '/fd', 'SHA256', '/tr', 'http://timestamp.acs.microsoft.com', '/td', 'SHA256', '/d', 'Defilade Mod Management')
if ($env:SIGN_CERTIFICATE) {
    $how += '/sha1', $env:SIGN_CERTIFICATE
} elseif ($env:SIGN_LIBRARY) {
    $how += '/dlib', $env:SIGN_LIBRARY, '/dmdf', $env:SIGN_ACCOUNT
} else {
    throw 'Nothing to sign with. Run this with -Prepare first.'
}
# The server that says when a file was signed doesn't always answer. Without its word, a signature
# ends with the certificate, which lasts only a few days.
foreach ($wait in 5, 20, 0) {
    & $tool.FullName @how $File
    if (!$LASTEXITCODE) { break }
    if (!$wait) { throw "Could not sign $File" }
    Start-Sleep $wait
}
$signature = Get-AuthenticodeSignature -LiteralPath $File
if ($signature.Status -ne 'Valid') { throw "The signature of $File is not valid: $($signature.StatusMessage)" }
if (!$signature.TimeStamperCertificate) { throw "The signature of $File has no time" }
# Not who signed it: anybody can read the log, and it is somebody's own name.
Write-Host "Signed $File"

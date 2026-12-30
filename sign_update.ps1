# Release maintainer only. Signing never creates a new key or exports a secret.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$ReleaseLine, [Parameter(Mandatory)][string]$OutputPath)
$ErrorActionPreference = 'Stop'
if ($ReleaseLine -cnotmatch '\AOQT1 [0-9]+\.[0-9]+\.[0-9]+ [0-9]{4}\.[0-9]{2}\.[0-9]{2} [a-f0-9]{64}\z') {
    throw 'Not a canonical update record.'
}
$source = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'QuickBaselines.cs'))
if ($source -cnotmatch 'const string PublicKey = "(<RSAKeyValue>[^"]+</RSAKeyValue>)";') {
    throw 'Update trust anchor missing.'
}
$publicKey = $Matches[1]
$parameters = [Security.Cryptography.CspParameters]::new(24)
$parameters.KeyContainerName = 'OrCADQuickTools.Release.1'
$parameters.Flags = [Security.Cryptography.CspProviderFlags]::UseExistingKey
$key = [Security.Cryptography.RSACryptoServiceProvider]::new($parameters)
try {
    if ($key.KeySize -ne 3072 -or $key.ToXmlString($false) -cne $publicKey -or $key.PublicOnly) {
        throw 'Signing identity does not match the embedded update public key.'
    }
    $bytes = [Text.Encoding]::ASCII.GetBytes($ReleaseLine + [char]10)
    $oid = [Security.Cryptography.CryptoConfig]::MapNameToOID('SHA256')
    $sig = $key.SignData($bytes, $oid)
    if (!$key.VerifyData($bytes, $oid, $sig)) { throw 'Local manifest signature verification failed.' }
    [IO.File]::WriteAllText($OutputPath, [Convert]::ToBase64String($sig) + [char]10, [Text.Encoding]::ASCII)
} finally { $key.Dispose() }

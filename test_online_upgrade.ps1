# Offline only. Pass a signed *-runtime.zip and its two matching sidecars
# with -SignedPackage. Optional -InstalledSources takes capAutoLoad folders
# to copy from, never install into. No live Capture process is started.
[CmdletBinding()]
param([string]$SignedPackage, [string[]]$InstalledSources = @())
$ErrorActionPreference = 'Stop'
$compiler = Join-Path $env:WINDIR 'Microsoft.NET\Framework\v4.0.30319\csc.exe'
$folder = Join-Path ([IO.Path]::GetTempPath()) ('OqtTests-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $folder | Out-Null
$fixtures = @()
if ($SignedPackage) {
    if ($SignedPackage -notlike '*-runtime.zip') {throw 'Expected a signed *-runtime.zip'}
    $fixtures += (Resolve-Path -LiteralPath $SignedPackage).ProviderPath
    foreach ($path in $InstalledSources) { $fixtures += (Resolve-Path -LiteralPath $path).ProviderPath }
} elseif ($InstalledSources) {throw 'Supply a signed package to verify upgrades of local copies.'}
function Invoke-UpgradeTest([string]$Name, [string[]]$Sources, [string[]]$TestArgs) {
    $output = Join-Path $folder "$Name-$platform.exe"
    $files = foreach ($namePart in $Sources) { Join-Path $PSScriptRoot $namePart }
    & $compiler /nologo /target:exe "/platform:$platform" "/main:$Name" /reference:System.IO.Compression.dll /reference:System.Drawing.dll /reference:System.Windows.Forms.dll /reference:System.Runtime.Serialization.dll /reference:System.Xml.dll "/out:$output" @files
    if ($LASTEXITCODE -ne 0) {throw "$Name compilation failed."}
    try {
        & $output @TestArgs
        if ($LASTEXITCODE -ne 0) {throw "$Name failed on $platform."}
    } finally { Remove-Item -LiteralPath $output -ErrorAction SilentlyContinue }
}
try {
    foreach ($platform in @('x86','x64')) {
        Write-Output "Offline upgrade tests ($platform)"
        Invoke-UpgradeTest 'QuickInstallTests' @('QuickInstall.cs', 'test_quick_install.cs')
        Invoke-UpgradeTest 'UpgradeDialogTests' @('UpgradeDialog.cs', 'test_upgrade_dialog.cs')
        Invoke-UpgradeTest 'OnlineUpgradeTests' @('QuickUpdate.cs','QuickUpgrade.cs','QuickBaselines.cs','QuickInstall.cs','UpgradeDialog.cs','test_online_upgrade.cs') $fixtures
    }
} finally {
    [IO.Directory]::Delete($folder, $false)
}

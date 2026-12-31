[CmdletBinding()]
param([switch]$SignalsGuardSmoke, [switch]$SignalsServerSmoke, [switch]$FindFilterSmoke)
$ErrorActionPreference = 'Stop'
$compiler = Join-Path $env:WINDIR 'Microsoft.NET\Framework\v4.0.30319\csc.exe'
$testDir = Join-Path $env:TEMP ('OrCADWheelNativeTests-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $testDir | Out-Null
foreach ($platform in @('x86','x64')) {
    $testExe = Join-Path $testDir ('WheelTests-' + $platform + '.exe')
    $logExe = Join-Path $testDir ('DiagnosticTests-' + $platform + '.exe')
    & $compiler /nologo /target:exe "/platform:$platform" /main:DiagnosticTests "/out:$logExe" "$PSScriptRoot\QuickDiagnostics.cs" "$PSScriptRoot\test_quick_diagnostics.cs"
    if ($LASTEXITCODE -ne 0) {throw 'Diagnostic tests did not compile.'}
    & $logExe
    if ($LASTEXITCODE -ne 0) {throw "Diagnostic tests failed: $platform"}
    $updateExe = Join-Path $testDir ('UpdateTests-' + $platform + '.exe')
    & $compiler /nologo /target:exe "/platform:$platform" /main:QuickUpdateTests /reference:System.IO.Compression.dll "/out:$updateExe" "$PSScriptRoot\QuickUpdate.cs" "$PSScriptRoot\test_quick_update.cs"
    if ($LASTEXITCODE -ne 0) {throw 'Update test compilation failed.'}
    & $updateExe
    if ($LASTEXITCODE -ne 0) {throw "Update tests failed: $platform"}
    $sources = @('OrCADWheelZoom.cs', 'QuickDiagnostics.cs', 'QuickBomReader.cs', 'QuickUpdate.cs', 'QuickBaselines.cs', 'QuickUpgrade.cs', 'QuickInstall.cs', 'UpgradeDialog.cs', 'test_wheel_zoom_native.cs') | ForEach-Object { Join-Path $PSScriptRoot $_ }
    & $compiler /nologo /target:exe "/platform:$platform" /main:WheelNativeTests /reference:System.Windows.Forms.dll /reference:System.Drawing.dll /reference:Accessibility.dll /reference:System.IO.Compression.dll /reference:System.Runtime.Serialization.dll /reference:System.Xml.dll "/out:$testExe" @sources
    if ($LASTEXITCODE -ne 0) {throw 'Native test compilation failed.'}
    & $testExe
    if ($LASTEXITCODE -ne 0) {throw "Native tests failed: $platform"}
    if ($FindFilterSmoke) {
        & $testExe --find-filter-smoke
        if ($LASTEXITCODE -ne 0) {throw "Find lifecycle tests failed: $platform"}
    }
    if ($SignalsGuardSmoke) {
        & $testExe --signals-guard-smoke
        if ($LASTEXITCODE -ne 0) {throw "Signals observer lifecycle tests failed: $platform"}
    }
    if ($SignalsServerSmoke) {
        & $testExe --signals-server-smoke
        if ($LASTEXITCODE -ne 0) {throw "Signals reusable server tests failed: $platform"}
    }
}

[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$compiler = Join-Path $env:WINDIR 'Microsoft.NET\Framework\v4.0.30319\csc.exe'
$root = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$dir = Join-Path $root ('OqtBom-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $dir | Out-Null
try {
    foreach ($platform in @('x86','x64')) {
        $test = Join-Path $dir ("BomTests-$platform.exe")
        & $compiler /nologo /target:exe "/platform:$platform" /main:BomReaderTests /reference:System.IO.Compression.dll /reference:System.Xml.dll "/out:$test" "$PSScriptRoot\QuickBomReader.cs" "$PSScriptRoot\test_bom_reader.cs"
        if ($LASTEXITCODE -ne 0) {throw "Compilation failed on $platform"}
        Write-Output "BOM tests ($platform)"
        & $test $dir
        if ($LASTEXITCODE -ne 0) {throw "Reader tests failed on $platform"}
    }
} finally {
    if ((Resolve-Path -LiteralPath $dir).ProviderPath -eq $dir -and [IO.Path]::GetDirectoryName($dir) -eq $root) {
        foreach ($name in @('BomTests-x86.exe', 'BomTests-x64.exe','input.xlsx','example.tsv')) {
            $file = Join-Path $dir $name
            if (Test-Path -LiteralPath $file -PathType Leaf) {Remove-Item -LiteralPath $file}
        }
        if (-not (Get-ChildItem -LiteralPath $dir -Force)) {Remove-Item -LiteralPath $dir}
    }
}

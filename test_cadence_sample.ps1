# Isolated read checks using only the four vendor examples. Do not point
# this runner at a user project. The script never starts Capture.exe.
[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][string[]]$CadenceRoots,
    [string]$RuntimeDirectory = $PSScriptRoot
)
$ErrorActionPreference = 'Stop'
$temp = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$base = (Resolve-Path -LiteralPath $RuntimeDirectory).ProviderPath
foreach ($location in $CadenceRoots) {
    $root = (Resolve-Path -LiteralPath $location).ProviderPath
    $tools = Join-Path $root 'tools'
    $classic = Test-Path -LiteralPath (Join-Path $tools 'capture\orDb_Dll_Tcl.dll') -PathType Leaf
    $exe = if ($classic) {Join-Path $tools 'tcl84\bin\tclsh.exe'} else {Join-Path $tools 'bin\tclsh.exe'}
    $dll = if ($classic) {Join-Path $tools 'capture\orDb_Dll_Tcl.dll'} else {Join-Path $tools 'bin\orDb_Dll_Tcl64.dll'}
    if (-not (Test-Path -LiteralPath $exe -PathType Leaf) -or -not (Test-Path -LiteralPath $dll -PathType Leaf)) {throw 'Missing Cadence runtime.'}
    $examples = Join-Path $tools 'capture\samples'
    foreach ($kind in @('bench_allegro','BCD','CMOSCPU','TUTOR2')) {
        $folder = if ($kind -eq 'bench_allegro') {'Bench'} else {$kind}
        $relative = if ($classic) {"$kind.dsn"} else {"Schematic\$folder\$kind.dsn"}
        $inputPath = Join-Path $examples $relative
        $digest = (Get-FileHash -LiteralPath $inputPath).Hash
        $dir = Join-Path $temp ('OqtCadenceSample-' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $dir | Out-Null
        $copy = Join-Path $dir 'MOCK.DSN'
        try {
            Copy-Item -LiteralPath $inputPath -Destination $copy
            Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'verify_cadence_sample.tcl') -Destination $dir
            Copy-Item -LiteralPath (Join-Path $base 'OrCADQuickTools.tcl') -Destination $dir
            $start = New-Object System.Diagnostics.ProcessStartInfo
            $start.FileName = $exe
            $start.WorkingDirectory = $dir
            $start.Arguments = 'verify_cadence_sample.tcl'
            $start.UseShellExecute = $false
            $start.CreateNoWindow = $true
            $start.RedirectStandardOutput = $true
            $start.RedirectStandardError = $true
            foreach ($key in @('TEMP','TMP','LOCALAPPDATA','APPDATA','HOME','CDS_HOME')) { $start.EnvironmentVariables[$key] = $dir }
            $start.EnvironmentVariables['CDSROOT'] = $root
            $start.EnvironmentVariables['PATH'] = "$tools\bin;$tools\capture;" + (Split-Path $exe) + ";$env:PATH"
            $start.EnvironmentVariables['OQT_DATABASE_DLL'] = $dll
            $start.EnvironmentVariables['OQT_SAMPLE_ONLY'] = $kind
            $start.EnvironmentVariables['ORCAD_CAPTCL_ADOPT_CHILD'] = '0'
            $child = [Diagnostics.Process]::Start($start)
            try {
                $out = $child.StandardOutput.ReadToEndAsync()
                $err = $child.StandardError.ReadToEndAsync()
                if (-not $child.WaitForExit(60000)) {$child.Kill(); $child.WaitForExit(); throw "Timeout with $kind"}
                $result = $out.Result
                $result -split '\r?\n' | Where-Object {$_ -like 'PASS:*' -or $_ -like 'Verified *'}
                if ($child.ExitCode -ne 0 -or $result -notlike "*PASS: $kind *" -or $err.Result) {throw "Sample $kind returned $($child.ExitCode). $($err.Result)"}
            } finally { $child.Dispose() }
            if ((Get-FileHash -LiteralPath $copy).Hash -ne $digest -or (Get-FileHash -LiteralPath $inputPath).Hash -ne $digest) {
                throw 'Example changed during read.'
            }
        } finally {
            if ((Resolve-Path -LiteralPath $dir).ProviderPath -eq $dir -and [IO.Path]::GetDirectoryName($dir) -eq $temp) {
                foreach ($name in @('MOCK.DSN','MOCK.DSNlck','OrCADQuickTools.tcl','verify_cadence_sample.tcl')) {
                    $file = Join-Path $dir $name
                    if (Test-Path -LiteralPath $file -PathType Leaf) {Remove-Item -LiteralPath $file -Force}
                }
                if (-not (Get-ChildItem -LiteralPath $dir -Force)) {Remove-Item -LiteralPath $dir}
            }
        }
    }
}

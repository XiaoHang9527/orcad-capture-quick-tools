# Verify edits against bundled Cadence samples, never a user DSN.
# Independent Tcl processes are essential: reopening in the same session may
# return the original in-memory objects rather than the bytes written to disk.
[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][string[]]$CadenceRoots,
    [string]$RuntimeDirectory = $PSScriptRoot,
    [ValidateSet('F5','F7','F10','R','F8','F9')][string[]]$Actions = @('F5','F7','F10','R','F8','F9')
)
$ErrorActionPreference = 'Stop'
$temp = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$runtime = Join-Path (Resolve-Path -LiteralPath $RuntimeDirectory).ProviderPath 'OrCADQuickTools.tcl'
$known = @{
    bench_allegro = 'DB878F3C899F9B771090EE9A52A86B79AF18E69F5EDDE2DEB803442F727F13DE'
    TUTOR2 = '92EB692E9666323C79D7FF2C57D75CE0D3D786B420C488514FAF5B5BF565E818'
    CMOSCPU = '5D10DFBDF841E44862DC4C2D0D78A08C640967EE8C40CD38710A6E04A0B3E9D0'
}
$cases = @{
    F5 = @('bench_allegro')
    F7 = @('bench_allegro')
    F10 = @('bench_allegro')
    R = @('TUTOR2','bench_allegro')
    F8 = @('TUTOR2','bench_allegro')
    F9 = @('TUTOR2','CMOSCPU')
}
if (!$CadenceRoots.Count -or !$Actions.Count) {throw 'No database tests selected.'}
foreach ($location in $CadenceRoots) {
    $root = (Resolve-Path -LiteralPath $location).ProviderPath
    $tools = Join-Path $root 'tools'
    $classic = Test-Path -LiteralPath (Join-Path $tools 'capture\orDb_Dll_Tcl.dll') -PathType Leaf
    $exe = if ($classic) {Join-Path $tools 'tcl84\bin\tclsh.exe'} else {Join-Path $tools 'bin\tclsh.exe'}
    $dll = if ($classic) {Join-Path $tools 'capture\orDb_Dll_Tcl.dll'} else {Join-Path $tools 'bin\orDb_Dll_Tcl64.dll'}
    if (!(Test-Path -LiteralPath $exe -PathType Leaf) -or !(Test-Path -LiteralPath $dll -PathType Leaf)) {
        throw "Missing Cadence runtime in $tools"
    }
    $tests = foreach ($action in $Actions) {
        foreach ($kind in $cases[$action]) {[pscustomobject]@{Key=$action.ToUpperInvariant(); Kind=$kind}}
    }
    foreach ($test in $tests) {
        $key = $test.Key
        $kind = $test.Kind
        $runner = if ($key -in @('F5','F7','F10')) {'verify_edit_persistence.tcl'} else {'verify_reference_persistence.tcl'}
        $folder = if ($kind -eq 'bench_allegro') {'Bench'} else {$kind}
        $sample = if ($classic) {"$kind.dsn"} else {"Schematic\$folder\$kind.dsn"}
        $original = Join-Path (Join-Path $tools 'capture\samples') $sample
        $fixtureHash = $known[$kind]
        if ((Get-FileHash -LiteralPath $original).Hash -ne $fixtureHash) {throw "Unsupported vendor example: $original"}
        $dir = Join-Path $temp ('OqtEdit-' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $dir | Out-Null
        $copy = Join-Path $dir 'MOCK.DSN'
        try {
            Copy-Item -LiteralPath $original -Destination $copy
            (Get-Item -LiteralPath $copy).IsReadOnly = $false
            if ((Get-FileHash -LiteralPath $copy).Hash -ne $fixtureHash) {throw 'Invalid sample copy.'}
            Copy-Item -LiteralPath (Join-Path $PSScriptRoot $runner) -Destination $dir
            Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'verify_edit_view.tcl') -Destination $dir
            Copy-Item -LiteralPath $runtime -Destination $dir
            $steps = @('discard','save','verify')
            if ($key -eq 'F10' -or $kind -eq 'TUTOR2') {$steps = @('seed') + $steps}
            foreach ($step in $steps) {
                $before = (Get-FileHash -LiteralPath $copy).Hash
                $start = New-Object System.Diagnostics.ProcessStartInfo
                $start.FileName = $exe
                $start.WorkingDirectory = $dir
                $start.Arguments = "$runner $key $step"
                $start.UseShellExecute = $false
                $start.CreateNoWindow = $true
                $start.RedirectStandardOutput = $true
                $start.RedirectStandardError = $true
                foreach ($name in @('TEMP','TMP','LOCALAPPDATA','APPDATA','HOME','CDS_HOME')) {
                    $start.EnvironmentVariables[$name] = $dir
                }
                $start.EnvironmentVariables['CDSROOT'] = $root
                $start.EnvironmentVariables['PATH'] = "$tools\bin;$tools\capture;" + (Split-Path $exe) + ";$env:PATH"
                $start.EnvironmentVariables['OQT_DATABASE_DLL'] = $dll
                $start.EnvironmentVariables['OQT_EDIT_DIR'] = $dir
                $start.EnvironmentVariables['OQT_EDIT_SAMPLE'] = $kind
                $start.EnvironmentVariables['ORCAD_CAPTCL_ADOPT_CHILD'] = '0'
                $child = [Diagnostics.Process]::Start($start)
                try {
                    $out = $child.StandardOutput.ReadToEndAsync()
                    $err = $child.StandardError.ReadToEndAsync()
                    if (!$child.WaitForExit(60000)) {$child.Kill(); $child.WaitForExit(); throw "Timeout on $key $step"}
                    $pass = @($out.Result -split '\r?\n' | Where-Object {$_ -like "PASS: $key $step $kind *"})
                    if ($child.ExitCode -ne 0 -or $err.Result -or $pass.Count -ne 1) {
                        throw "$key $step failed on $kind in $root. $($err.Result) $($out.Result)"
                    }
                    $changed = $before -ne (Get-FileHash -LiteralPath $copy).Hash
                    if ($changed -ne ($step -in @('seed','save'))) {throw "Unexpected disk state on $key $step"}
                    $pass
                } finally {$child.Dispose()}
            }
        } finally {
            if ((Resolve-Path -LiteralPath $dir).ProviderPath -eq $dir -and [IO.Path]::GetDirectoryName($dir) -eq $temp) {
                foreach ($name in @('MOCK.DSN','MOCK.DBK','MOCK_0.DBK','MOCK_1.DBK','MOCK.DSNlck',
                    'OrCADQuickTools.tcl',$runner,'verify_edit_view.tcl','OrCADOffPageToggle.log','expected.txt')) {
                    $file = Join-Path $dir $name
                    if (Test-Path -LiteralPath $file -PathType Leaf) {Remove-Item -LiteralPath $file -Force}
                }
                if (!(Get-ChildItem -LiteralPath $dir -Force)) {Remove-Item -LiteralPath $dir}
            }
            if ((Get-FileHash -LiteralPath $original).Hash -ne $fixtureHash) {throw 'Vendor example changed.'}
        }
    }
}

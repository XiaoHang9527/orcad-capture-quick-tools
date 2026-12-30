# Real Cadence DB tests on private temporary copies of known vendor examples.
# No Capture.exe, user design path, production settings, or automatic save.
[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][string[]]$CadenceRoots,
    [string]$RuntimeDirectory = $PSScriptRoot,
    [ValidateSet('TUTOR2','bench_allegro')][string[]]$Samples = @('TUTOR2','bench_allegro')
)
$ErrorActionPreference = 'Stop'
$temp = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$base = (Resolve-Path -LiteralPath $RuntimeDirectory).ProviderPath
$known = @{
    TUTOR2 = '92EB692E9666323C79D7FF2C57D75CE0D3D786B420C488514FAF5B5BF565E818'
    bench_allegro = 'DB878F3C899F9B771090EE9A52A86B79AF18E69F5EDDE2DEB803442F727F13DE'
}
foreach ($location in $CadenceRoots) {
    $root = (Resolve-Path -LiteralPath $location).ProviderPath
    $tools = Join-Path $root 'tools'
    $classic = Test-Path -LiteralPath (Join-Path $tools 'capture\orDb_Dll_Tcl.dll') -PathType Leaf
    $exe = if ($classic) {Join-Path $tools 'tcl84\bin\tclsh.exe'} else {Join-Path $tools 'bin\tclsh.exe'}
    $dll = if ($classic) {Join-Path $tools 'capture\orDb_Dll_Tcl.dll'} else {Join-Path $tools 'bin\orDb_Dll_Tcl64.dll'}
    if (-not (Test-Path -LiteralPath $exe -PathType Leaf) -or -not (Test-Path -LiteralPath $dll -PathType Leaf)) {throw 'Missing Cadence runtime.'}
    foreach ($sample in $Samples) {
        $kind = if ($sample -eq 'TUTOR2') {'TUTOR2'} else {'bench_allegro'}
        $folder = if ($kind -eq 'bench_allegro') {'Bench'} else {$kind}
        $relative = if ($classic) {"$kind.dsn"} else {"Schematic\$folder\$kind.dsn"}
        $inputPath = Join-Path (Join-Path $tools 'capture\samples') $relative
        if ((Get-FileHash -LiteralPath $inputPath).Hash -ne $known[$kind]) {throw "Not the supported vendor example: $kind"}
        $dir = Join-Path $temp ('OqtNC-' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $dir | Out-Null
        $copy = Join-Path $dir 'MOCK.DSN'
        try {
            Copy-Item -LiteralPath $inputPath -Destination $copy
            (Get-Item -LiteralPath $copy).IsReadOnly = $false
            if ((Get-FileHash -LiteralPath $copy).Hash -ne $known[$kind]) {throw 'Invalid sample copy'}
            Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'verify_nc_persistence.tcl') -Destination $dir
            Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'verify_edit_view.tcl') -Destination $dir
            Copy-Item -LiteralPath (Join-Path $base 'OrCADQuickTools.tcl') -Destination $dir
            foreach ($stage in @('discard-add','add','discard-remove','remove','verify')) {
                $before = (Get-FileHash -LiteralPath $copy).Hash
                $start = New-Object System.Diagnostics.ProcessStartInfo
                $start.FileName = $exe
                $start.WorkingDirectory = $dir
                $start.Arguments = "verify_nc_persistence.tcl $stage"
                $start.UseShellExecute = $false
                $start.CreateNoWindow = $true
                $start.RedirectStandardOutput = $true
                $start.RedirectStandardError = $true
                foreach ($key in @('TEMP','TMP','LOCALAPPDATA','APPDATA','HOME','CDS_HOME')) { $start.EnvironmentVariables[$key] = $dir }
                $start.EnvironmentVariables['CDSROOT'] = $root
                $start.EnvironmentVariables['PATH'] = "$tools\bin;$tools\capture;" + (Split-Path $exe) + ";$env:PATH"
                $start.EnvironmentVariables['OQT_DATABASE_DLL'] = $dll
                $start.EnvironmentVariables['OQT_NC_SAMPLE'] = $kind
                $start.EnvironmentVariables['OQT_NC_DIR'] = $dir
                $start.EnvironmentVariables['ORCAD_CAPTCL_ADOPT_CHILD'] = '0'
                $child = [Diagnostics.Process]::Start($start)
                try {
                    $out = $child.StandardOutput.ReadToEndAsync()
                    $err = $child.StandardError.ReadToEndAsync()
                    if (-not $child.WaitForExit(60000)) {$child.Kill(); $child.WaitForExit(); throw "Timeout with $kind $stage"}
                    if ($child.ExitCode -ne 0 -or $out.Result -notlike "*PASS: $kind $stage *" -or $err.Result) {
                        throw "$kind $stage returned $($child.ExitCode). $($err.Result) $($out.Result)"
                    }
                    $after = (Get-FileHash -LiteralPath $copy).Hash
                    $saving = $stage -in @('add','remove')
                    if (($before -ne $after) -ne $saving) {throw "Unexpected file change or missing saved change for $kind $stage"}
                    $out.Result -split '\r?\n' | Where-Object {$_ -like 'PASS:*'}
                } finally { $child.Dispose() }
            }
        } finally {
            if ((Resolve-Path -LiteralPath $dir).ProviderPath -eq $dir -and [IO.Path]::GetDirectoryName($dir) -eq $temp) {
                foreach ($name in @('MOCK.DSN','MOCK.DBK','MOCK_0.DBK','MOCK_1.DBK','MOCK.DSNlck','OrCADQuickTools.tcl','verify_nc_persistence.tcl','verify_edit_view.tcl')) {
                    $file = Join-Path $dir $name
                    if (Test-Path -LiteralPath $file -PathType Leaf) {Remove-Item -LiteralPath $file -Force}
                }
                if (-not (Get-ChildItem -LiteralPath $dir -Force)) {Remove-Item -LiteralPath $dir}
            }
            if ((Get-FileHash -LiteralPath $inputPath).Hash -ne $known[$kind]) {throw "Vendor example changed: $kind"}
        }
    }
}

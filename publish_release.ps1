# Automated dual-mirror release script for OrCAD Quick Tools.
# Pure ASCII for Windows PowerShell 5.1 compatibility.
[CmdletBinding()]
param(
    [string]$ReleaseLabel,
    [string]$DeterministicCompiler = (Join-Path $PSScriptRoot 'dist\roslyn48\tasks\net472\csc.exe'),
    [string]$GitHubProxy = 'http://127.0.0.1:7897',
    [switch]$DryRun
)
$ErrorActionPreference = 'Stop'
$ws = $PSScriptRoot
$bundleBuilder = Join-Path $ws 'build_tcl_bundle.ps1'
$releaseVersion = & $bundleBuilder -PrintVersion
$toolsVersion = & $bundleBuilder -PrintToolsVersion
if (-not $ReleaseLabel) { $ReleaseLabel = "v$toolsVersion" }
if ($ReleaseLabel -notmatch '^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$') {
    throw 'ReleaseLabel must be filename-safe.'
}
if (-not (Test-Path -LiteralPath $DeterministicCompiler -PathType Leaf)) {
    throw "Roslyn csc.exe not found: $DeterministicCompiler"
}

Write-Output "=== Release check: $ReleaseLabel ($toolsVersion / $releaseVersion) DryRun=$DryRun ==="
& $bundleBuilder -Check

$sourceNames = @(& (Join-Path $ws 'package_release.ps1') -ListSourceFiles)
$textFiles = @($sourceNames + @('downloads/README.md')) | Where-Object { $_ -notmatch '\.png$' -and $_ -ne 'publish_release.ps1' }
$forbidden = @(
    '\bVX\b',
    '(?<!\d)1[3-9]\d{9}(?!\d)',
    '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}',
    ([string][char]0x516C + [char]0x53F8 + [char]0x6599 + [char]0x53F7),
    ([string][char]0x5FAE + [char]0x4FE1)
)
$localBlocklist = if ($env:LOCALAPPDATA) { Join-Path $env:LOCALAPPDATA 'OrCADQuickTools\release-blocklist.txt' } else { '' }
if ($localBlocklist -and (Test-Path -LiteralPath $localBlocklist -PathType Leaf)) {
    foreach ($line in (Get-Content -LiteralPath $localBlocklist -Encoding UTF8)) {
        $trimmed = $line.Trim()
        if ($trimmed -and -not $trimmed.StartsWith('#')) { $forbidden += [regex]::Escape($trimmed) }
    }
}
$zipForbidden = $forbidden + @('CadenceToolboxProfile')
foreach ($rel in $textFiles) {
    $full = Join-Path $ws $rel
    if (-not (Test-Path -LiteralPath $full -PathType Leaf)) { throw "Missing release file: $rel" }
    foreach ($pat in $forbidden) {
        $hit = Select-String -LiteralPath $full -Pattern $pat -ErrorAction SilentlyContinue
        if ($hit) { throw "Privacy/contact check failed: '$pat' in $rel (line $($hit[0].LineNumber))" }
    }
}
Write-Output ("PASS: privacy and personal-contact scan across " + $textFiles.Count + " release files.")

if ($DryRun) {
    $zipName = "OrCADQuickTools-$releaseVersion-runtime.zip"
    Write-Output "DRY RUN complete. Would stage and publish $ReleaseLabel ($zipName) to GitHub and Gitee."
    return
}

$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$stage = Join-Path $ws "dist\publish-$ReleaseLabel-$stamp"
[void](New-Item -ItemType Directory -Path $stage -Force)
$ghDir = Join-Path $stage 'github-repo'
$gtDir = Join-Path $stage 'gitee-repo'
$ghUrl = 'https://github.com/XiaoHang9527/orcad-capture-quick-tools.git'
$gtUrl = 'https://gitee.com/xiaohang_hw/orcad-capture-quick-tools.git'
$ghRaw = 'https://raw.githubusercontent.com/XiaoHang9527/orcad-capture-quick-tools/main/downloads'
$gtRaw = 'https://gitee.com/xiaohang_hw/orcad-capture-quick-tools/raw/main/downloads'

git -c "http.proxy=$GitHubProxy" clone --branch main --single-branch $ghUrl $ghDir
if ($LASTEXITCODE -ne 0) { throw 'GitHub clone failed.' }
$ghBase = (git -C $ghDir rev-parse HEAD).Trim()

git clone --branch main --single-branch $gtUrl $gtDir
if ($LASTEXITCODE -ne 0) { throw 'Gitee clone failed.' }

foreach ($rel in ($sourceNames + @('downloads/README.md'))) {
    $src = Join-Path $ws $rel
    $dst = Join-Path $ghDir $rel
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($dst))
    Copy-Item -LiteralPath $src -Destination $dst -Force
}
git -C $ghDir add -A
if ($LASTEXITCODE -ne 0) { throw 'Staging git add failed.' }
git -C $ghDir commit -m "Prepare Quick Tools $ReleaseLabel source for deterministic build"
if ($LASTEXITCODE -ne 0) { throw 'Staging temp commit failed.' }

$pkgOut = Join-Path $stage 'packages'
Push-Location $ghDir
try {
    & (Join-Path $ghDir 'package_release.ps1') -PrepareDownload -ReleaseLabel $ReleaseLabel `
        -DeterministicCompiler $DeterministicCompiler -OutputRoot $pkgOut
} finally { Pop-Location }

$zipName = "OrCADQuickTools-$releaseVersion-runtime.zip"
$dlFiles = @($zipName, "$zipName.sha256", "OrCADQuickTools-$releaseVersion-files.sha256", 'latest.txt', 'latest.sig')
$stagedDl = Join-Path $stage 'staged-downloads'
[void](New-Item -ItemType Directory -Path $stagedDl -Force)
foreach ($f in $dlFiles) {
    Copy-Item -LiteralPath (Join-Path (Join-Path $ghDir 'downloads') $f) -Destination (Join-Path $stagedDl $f) -Force
}

Add-Type -AssemblyName System.IO.Compression.FileSystem
$extractDir = Join-Path $stage 'zip-check'
[IO.Compression.ZipFile]::ExtractToDirectory((Join-Path $stagedDl $zipName), $extractDir)
$entries = @(Get-ChildItem -LiteralPath $extractDir -Recurse -File | ForEach-Object { $_.FullName.Substring($extractDir.Length + 1) } | Sort-Object)
if (($entries -join ',') -cne 'OrCADQuickTools.tcl,OrCADWheelZoom.exe') {
    throw "Unexpected ZIP entries: $($entries -join ',')"
}
foreach ($pat in $zipForbidden) {
    $hit = Select-String -LiteralPath (Join-Path $extractDir 'OrCADQuickTools.tcl') -Pattern $pat -ErrorAction SilentlyContinue
    if ($hit) { throw "Forbidden pattern '$pat' inside runtime ZIP Tcl!" }
}

$expectedZipSha = (Get-FileHash -LiteralPath (Join-Path $stagedDl $zipName) -Algorithm SHA256).Hash.ToLowerInvariant()
git -C $ghDir reset --hard $ghBase
git -C $ghDir clean -fd

function Push-Gitee([string]$RepoPath) {
    $helperSh = Join-Path $env:TEMP ('oqt-gitee-cred-' + [guid]::NewGuid().ToString('N') + '.sh')
    try {
        $shBody = "#!/bin/sh`n[ `"`$1`" = `"get`" ] || exit 0`necho `"username=xiaohang_hw`"`necho `"password=`$(gitee auth token)`"`n"
        [IO.File]::WriteAllText($helperSh, $shBody, [Text.Encoding]::ASCII)
        $helperArg = $helperSh.Replace('\', '/')
        git -C $RepoPath -c credential.helper= -c "credential.helper=!sh '$helperArg'" push origin main
        if ($LASTEXITCODE -ne 0) { throw 'Gitee push failed.' }
    } finally {
        Remove-Item -LiteralPath $helperSh -Force -ErrorAction SilentlyContinue
    }
}

# Phase 1: push runtime ZIP and checksums first.
$phase1 = @($zipName, "$zipName.sha256", "OrCADQuickTools-$releaseVersion-files.sha256")
foreach ($repo in @($ghDir, $gtDir)) {
    foreach ($f in $phase1) {
        Copy-Item -LiteralPath (Join-Path $stagedDl $f) -Destination (Join-Path (Join-Path $repo 'downloads') $f) -Force
    }
    git -C $repo add -- @($phase1 | ForEach-Object { "downloads/$_" })
    git -C $repo commit -m "Publish Quick Tools $ReleaseLabel runtime and SHA-256 files for $releaseVersion"
}
git -C $ghDir -c "http.proxy=$GitHubProxy" push origin main
if ($LASTEXITCODE -ne 0) { throw 'GitHub Phase 1 push failed.' }
Push-Gitee $gtDir

$cb1 = [guid]::NewGuid().ToString('N').Substring(0, 8)
$tmpGh = Join-Path $stage 'verify-gh.zip'
$tmpGt = Join-Path $stage 'verify-gt.zip'
Invoke-WebRequest -Uri "$ghRaw/${zipName}?cb=$cb1" -Proxy $GitHubProxy -OutFile $tmpGh -UseBasicParsing
Invoke-WebRequest -Uri "$gtRaw/${zipName}?cb=$cb1" -OutFile $tmpGt -UseBasicParsing
if ((Get-FileHash -LiteralPath $tmpGh -Algorithm SHA256).Hash.ToLowerInvariant() -cne $expectedZipSha -or
    (Get-FileHash -LiteralPath $tmpGt -Algorithm SHA256).Hash.ToLowerInvariant() -cne $expectedZipSha) {
    throw 'Phase 1 live ZIP hash verification failed.'
}

# Phase 2: push source, docs, manifests, and remove superseded downloads.
foreach ($repo in @($ghDir, $gtDir)) {
    foreach ($rel in ($sourceNames + @('downloads/README.md'))) {
        $dst = Join-Path $repo $rel
        [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($dst))
        Copy-Item -LiteralPath (Join-Path $ws $rel) -Destination $dst -Force
    }
    foreach ($f in @('latest.txt', 'latest.sig')) {
        Copy-Item -LiteralPath (Join-Path $stagedDl $f) -Destination (Join-Path (Join-Path $repo 'downloads') $f) -Force
    }
    Get-ChildItem -LiteralPath (Join-Path $repo 'downloads') -File -Filter 'OrCADQuickTools-*-*.zip*' |
        Where-Object { $_.Name -notlike "OrCADQuickTools-$releaseVersion-*" } | Remove-Item -Force
    Get-ChildItem -LiteralPath (Join-Path $repo 'downloads') -File -Filter 'OrCADQuickTools-*-files.sha256' |
        Where-Object { $_.Name -notlike "OrCADQuickTools-$releaseVersion-*" } | Remove-Item -Force
    git -C $repo add -A
    git -C $repo commit -m "Release OrCAD Quick Tools $ReleaseLabel ($releaseVersion)"
}
git -C $ghDir -c "http.proxy=$GitHubProxy" push origin main
if ($LASTEXITCODE -ne 0) { throw 'GitHub Phase 2 push failed.' }
Push-Gitee $gtDir

# Live manifest + RSA-3072 signature verification.
$cb = [guid]::NewGuid().ToString('N').Substring(0, 8)
$ghTxt = (Invoke-WebRequest -Uri "$ghRaw/latest.txt?cb=$cb" -Proxy $GitHubProxy -UseBasicParsing).Content.Trim()
$gtTxt = (Invoke-WebRequest -Uri "$gtRaw/latest.txt?cb=$cb" -UseBasicParsing).Content.Trim()
$ghSig = (Invoke-WebRequest -Uri "$ghRaw/latest.sig?cb=$cb" -Proxy $GitHubProxy -UseBasicParsing).Content.Trim()
$gtSig = (Invoke-WebRequest -Uri "$gtRaw/latest.sig?cb=$cb" -UseBasicParsing).Content.Trim()
if ($ghTxt -cne $gtTxt -or $ghSig -cne $gtSig) { throw 'Mirror mismatch on latest.txt or latest.sig.' }
$qb = [IO.File]::ReadAllText((Join-Path $ws 'QuickBaselines.cs'))
if ($qb -cnotmatch 'const string PublicKey = "(<RSAKeyValue>[^"]+</RSAKeyValue>)";') { throw 'PublicKey missing.' }
$rsa = [Security.Cryptography.RSACryptoServiceProvider]::new()
try {
    $rsa.FromXmlString($Matches[1])
    if (-not $rsa.VerifyData([Text.Encoding]::ASCII.GetBytes($ghTxt + [char]10),
        [Security.Cryptography.CryptoConfig]::MapNameToOID('SHA256'), [Convert]::FromBase64String($ghSig))) {
        throw 'RSA-3072 signature verification failed.'
    }
} finally { $rsa.Dispose() }

Write-Output "RELEASE PUBLISHED AND VERIFIED: $ghTxt"

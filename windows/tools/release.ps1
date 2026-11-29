# Pengu for Windows: build, package (Velopack), sign the update manifest. Port of scripts/release.sh (Mac).
# PUBLISHES NOTHING. At the end it prints the `gh release create` command for the maintainer to run.
#
#   powershell -File windows/tools/release.ps1 -Version 0.1.0 -Build 1 [-Notes notes.md] [-Key <file>] [-LocalFeed]
#
#   -Version   semver (1.2.3 or 1.2.3-beta.1); -Build  a positive integer that only grows
#   -Notes     markdown release notes (default: "Pengu for Windows <version>.")
#   -Key       Ed25519 private key (default %USERPROFILE%\.pengu-release\windows-ed25519.key; never printed)
#   -LocalFeed the manifest's url is a file: URL into the output folder, for a local update test with
#              PENGU_UPDATE_FEED=<output folder> (signature and hash checks unchanged). Never publish a local feed.
#
# Output: windows/out/release/<version>/ with PenguApp-win-Setup.exe, PenguApp-<version>-full.nupkg,
# releases.win.json, assets.win.json and latest-windows.json (+ notes.md).
# Windows releases are tagged windows-v<version> and created with --latest=false, so the Mac's
# releases/latest/download/latest.json keeps pointing at a Mac release.
param(
    [Parameter(Mandatory)] [string] $Version,
    [Parameter(Mandatory)] [int] $Build,
    [string] $Notes = '',
    [string] $Key = "$env:USERPROFILE\.pengu-release\windows-ed25519.key",
    [switch] $LocalFeed
)
$ErrorActionPreference = 'Stop'
function Fail($m) { Write-Host "release: $m" -ForegroundColor Red; exit 1 }
function Step($m) { Write-Host "== $m" -ForegroundColor Cyan }

$env:Path = [Environment]::GetEnvironmentVariable('Path','Machine') + ';' + [Environment]::GetEnvironmentVariable('Path','User')
$win = (Resolve-Path "$PSScriptRoot\..").Path
$repoRoot = Split-Path $win
$repo = 'charchilnama/pengu'
$packId = 'PenguApp'
$tag = "windows-v$Version"

if ($Version -notmatch '^\d{1,9}(\.\d{1,9}){0,2}(-[0-9A-Za-z.-]+)?$') { Fail "bad version '$Version'" }
if ($Build -lt 1) { Fail 'build must be 1 or more' }
if (-not (Test-Path $Key)) { Fail "no signing key at $Key (create it: dotnet run --project windows/tools/Pengu.ReleaseSign -- keygen `"$Key`")" }

$out = Join-Path $win "out\release\$Version"
$pub = Join-Path $win "out\release\publish-$Version"
foreach ($d in $out, $pub) { if (Test-Path $d) { Remove-Item $d -Recurse -Force } }
New-Item -ItemType Directory -Force $out, $pub | Out-Null

Push-Location $win
try {
    $dirty = git -C $repoRoot status --porcelain
    if ($dirty) { Write-Host "release: note: the working tree has uncommitted changes (the build includes them)" -ForegroundColor Yellow }

    Step 'release-sign tool'
    dotnet build tools/Pengu.ReleaseSign/Pengu.ReleaseSign.csproj -c Release -nologo -v q --artifacts-path out\ship-tools | Out-Null
    if ($LASTEXITCODE -ne 0) { Fail 'release-sign tool did not build' }
    $sign = Join-Path $win 'out\ship-tools\bin\Pengu.ReleaseSign\release\Pengu.ReleaseSign.exe'
    if (-not (Test-Path $sign)) { Fail "release-sign tool not found at $sign" }

    # The key in the app must be the one we sign with (Mac release.sh: the same check against Info.plist).
    $pubKey = (& $sign pubkey $Key).Trim()
    if ($LASTEXITCODE -ne 0) { Fail 'cannot read the signing key' }
    $csproj = Get-Content (Join-Path $win 'src\Pengu.Pet\Pengu.Pet.csproj') -Raw
    if ($csproj -notmatch "<PenguUpdatePublicKey>$([regex]::Escape($pubKey))</PenguUpdatePublicKey>") { Fail "Pengu.Pet.csproj's PenguUpdatePublicKey is not the public key of $Key" }

    Step 'hook helper (Native AOT)'
    & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $win 'tools\publish-hook.ps1') -Ship | Out-Host
    $hook = Join-Path $win 'src\Pengu.Hook\bin\aot\pengu-hook.exe'
    if (-not (Test-Path $hook)) { Fail 'pengu-hook.exe was not built' }

    Step "Pengu $Version ($Build), self-contained"
    # PDBs embedded (stack traces in pengu.log keep line numbers) and every build path mapped to X:\pengu\windows,
    # so the public binaries carry no local user folder.
    dotnet publish src/Pengu.Pet/Pengu.Pet.csproj -c Release -r win-x64 -p:PenguShip=true -p:Version=$Version -p:PenguBuild=$Build `
        -p:DebugType=embedded "-p:PathMap=$win=X:\pengu\windows" --artifacts-path out\ship-build -o $pub -nologo -v q
    if ($LASTEXITCODE -ne 0) { Fail 'publish failed' }
    Copy-Item $hook $pub
    foreach ($f in 'Pengu.Pet.exe', 'Pengu.Pet.pri', 'pengu-hook.exe', 'Resources\penguin\blockout.glb', 'Resources\penguin\params.json', 'Microsoft.WindowsAppRuntime.Bootstrap.dll') {
        if (-not (Test-Path (Join-Path $pub $f))) { Fail "the build is missing $f" }
    }
    # The release is public: no shipped file may contain this machine's user folder (ASCII or UTF-16).
    $home8 = [Text.Encoding]::ASCII.GetBytes($env:USERPROFILE); $home16 = [Text.Encoding]::Unicode.GetBytes($env:USERPROFILE)
    $leaks = Get-ChildItem $pub -Recurse -File | Where-Object {
        $s = [Text.Encoding]::GetEncoding(28591).GetString([IO.File]::ReadAllBytes($_.FullName))
        $s.Contains([Text.Encoding]::GetEncoding(28591).GetString($home8)) -or $s.Contains([Text.Encoding]::GetEncoding(28591).GetString($home16))
    }
    if ($leaks) { Fail "these files contain the local user folder path: $(($leaks | ForEach-Object Name) -join ', ')" }

    Step 'Velopack package'
    if (-not $Notes) { $Notes = Join-Path $out 'notes.md'; "Pengu for Windows $Version." | Out-File $Notes -Encoding utf8 } else { Copy-Item $Notes (Join-Path $out 'notes.md') }
    dotnet vpk pack --skip-updates --runtime win-x64 --packId $packId --packVersion $Version --packTitle Pengu --packAuthors charchilnama `
        --packDir $pub --mainExe Pengu.Pet.exe --icon (Join-Path $win 'src\Pengu.Pet\Assets\Pengu.ico') `
        --releaseNotes $Notes --delta None --noPortable --shortcuts StartMenuRoot --outputDir $out
    if ($LASTEXITCODE -ne 0) { Fail 'vpk pack failed' }
    $nupkg = Join-Path $out "$packId-$Version-full.nupkg"
    if (-not (Test-Path $nupkg)) { Fail "no $nupkg" }

    Step 'signed manifest'
    $url = if ($LocalFeed) { ([Uri]$nupkg).AbsoluteUri } else { "https://github.com/$repo/releases/download/$tag/$packId-$Version-full.nupkg" }
    $minOS = '10.0.18362'   # D12: Windows 10 1903+
    & $sign manifest $Key $nupkg $Version $Build $url $minOS (Join-Path $out 'notes.md') (Join-Path $out 'latest-windows.json')
    if ($LASTEXITCODE -ne 0) { Fail 'signing failed' }
    & $sign check $pubKey (Join-Path $out 'latest-windows.json') $nupkg $(if ($LocalFeed) { '--local' })
    if ($LASTEXITCODE -ne 0) { Fail 'the signed manifest does not verify' }
} finally { Pop-Location }

Step 'done'
Get-ChildItem $out -File | ForEach-Object { '  {0,-40} {1,10:N0} bytes' -f $_.Name, $_.Length }
if ($LocalFeed) {
    Write-Host "`nLocal feed (do NOT publish this one): set PENGU_UPDATE_FEED=$out before starting the installed Pengu."
} else {
    $assets = @("$packId-win-Setup.exe", "$packId-$Version-full.nupkg", 'releases.win.json', 'assets.win.json', 'latest-windows.json') | ForEach-Object { "`"$(Join-Path $out $_)`"" }
    Write-Host "`nNothing was published. To publish, the maintainer runs:"
    Write-Host "  gh release create $tag $($assets -join ' ') --repo $repo --title `"Pengu for Windows $Version`" --notes-file `"$(Join-Path $out 'notes.md')`" --latest=false"
}

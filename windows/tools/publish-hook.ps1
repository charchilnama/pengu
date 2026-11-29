# Publishes pengu-hook.exe as Native AOT to windows/src/Pengu.Hook/bin/aot/ (git-ignored), where a development build of
# Pengu finds it for the Claude Code installer. Needs the VS Build Tools "Desktop development with C++" workload.
#   -Ship  release build (tools/release.ps1): no native PDB, so the exe carries no local build path.
param([switch] $Ship)
$ErrorActionPreference = 'Stop'
$vs = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer'
if ($env:Path -notlike "*$vs*") { $env:Path += ";$vs" }   # the AOT linker setup calls vswhere.exe
$proj = Join-Path $PSScriptRoot '..\src\Pengu.Hook'
$out = Join-Path $proj 'bin\aot'
$extra = if ($Ship) { @('-p:NativeDebugSymbols=false', '-p:DebugType=none', '-p:DebugSymbols=false') } else { @() }
dotnet publish $proj -c Release -o $out @extra
if ($LASTEXITCODE -ne 0) { throw "publish failed ($LASTEXITCODE)" }
Get-Item (Join-Path $out 'pengu-hook.exe') | Select-Object FullName, Length, LastWriteTime

# RecastNavigation revision: 1078bfe346d9bb560faa748c8fde2e7aae73a3ab (LSB server).
param(
    [Parameter(Mandatory = $true)]
    [string]$RecastRoot,
    [string]$LsbRoot = 'C:\Games\LSBserver'
)

$ErrorActionPreference = 'Stop'
$recast = (Resolve-Path $RecastRoot).Path
$source = Join-Path $recast 'Detour\Source'
$include = Join-Path $recast 'Detour\Include'
$inset = Join-Path $LsbRoot 'src\map\navmesh\path_inset.cpp'
$insetInclude = Join-Path $LsbRoot 'src\map\navmesh'
$vcvars = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\2022\BuildTools\VC\Auxiliary\Build\vcvars32.bat"
if (-not (Test-Path $vcvars) -or -not (Test-Path (Join-Path $include 'DetourNavMesh.h')) -or -not (Test-Path $inset)) {
    throw 'Visual Studio 2022 x86 build tools, RecastNavigation Detour sources and LSB path_inset sources are required.'
}
$build = Join-Path $PSScriptRoot 'build'
New-Item -ItemType Directory -Force $build | Out-Null
$sources = (Get-ChildItem (Join-Path $source '*.cpp') | ForEach-Object { '"' + $_.FullName + '"' }) -join ' '
$bridge = Join-Path $PSScriptRoot 'navmesh.cpp'
$probe = Join-Path $PSScriptRoot 'probe.cpp'
$dll = Join-Path $PSScriptRoot 'overflow_nav_clearance.dll'
$exe = Join-Path $build 'navprobe.exe'
$command = 'call "' + $vcvars + '" >nul && cd /d "' + $build +
    '" && cl /nologo /std:c++20 /EHsc /O2 /MT /LD /I"' + $include + '" /I"' + $insetInclude + '" "' + $bridge +
    '" "' + $inset + '" ' + $sources + ' /Fe:"' + $dll + '" /link /MACHINE:X86 && cl /nologo /std:c++20 /EHsc /O2 /MT /I"' +
    $include + '" /I"' + $insetInclude + '" "' + $probe + '" "' + $bridge + '" "' + $inset + '" ' + $sources +
    ' /Fe:"' + $exe + '" /link /MACHINE:X86'
& $env:ComSpec /c $command
if ($LASTEXITCODE -ne 0) { throw 'Navmesh bridge build failed.' }
Write-Host "Built $dll and $exe"

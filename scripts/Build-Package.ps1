<#
.SYNOPSIS
    Builds all AutoSRLNL native tools and creates a portable distributable ZIP package
    for installing on any Intel Core Ultra Series 2 (Lunar Lake) PC.
#>
[CmdletBinding()]
param(
    [string]$Version = "1.0.0"
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
$BuildDir = Join-Path $RepoRoot "build"
$DistDir  = Join-Path $RepoRoot "dist"
$PkgRoot  = Join-Path $DistDir "AutoSRLNL-v$Version-win64"

Write-Host "=== Building AutoSRLNL v$Version Portable Package ===" -ForegroundColor Cyan

# Locate vcvars64.bat
$vcvars = Get-ChildItem "C:\Program Files\Microsoft Visual Studio" -Recurse -Filter "vcvars64.bat" -ErrorAction SilentlyContinue |
          Select-Object -First 1 -ExpandProperty FullName
if (-not $vcvars) {
    throw "Could not find Visual Studio vcvars64.bat. Install Visual Studio C++ Desktop Build Tools."
}

New-Item -ItemType Directory -Force -Path $BuildDir | Out-Null

# 1. Compile all C++ tools (Release x64)
Write-Host "[1/3] Compiling native x64 tools..."
$tools = @(
    @("make_onnx_sr.exe",    "tools\make_onnx_sr.cpp",    ""),
    @("wrap_sr_onnx.exe",    "tools\wrap_sr_onnx.cpp",    ""),
    @("probe_srext.exe",     "tools\probe_srext.cpp",     "advapi32.lib dxcore.lib d3d12.lib dxgi.lib"),
    @("dbg_run.exe",         "tools\dbg_run.cpp",         ""),
    @("test_dx12_autosr.exe","tools\test_dx12_autosr.cpp","d3d12.lib dxgi.lib user32.lib")
)

foreach ($t in $tools) {
    $outExe = Join-Path $BuildDir $t[0]
    $srcCpp = Join-Path $RepoRoot $t[1]
    $libs   = $t[2]
    $objOut = Join-Path $BuildDir ([System.IO.Path]::ChangeExtension($t[0], ".obj"))
    cmd /c "`"$vcvars`" >nul && cl /nologo /O2 /EHsc /std:c++17 /Fo:`"$objOut`" /Fe:`"$outExe`" `"$srcCpp`" $libs"
    if ($LASTEXITCODE -ne 0) { throw "Failed to compile $($t[1])" }
}

# 2. Assemble clean portable package (zero Microsoft proprietary DLLs included)
Write-Host "[2/3] Assembling portable package layout at $PkgRoot ..."
if (Test-Path $PkgRoot) { Remove-Item -Recurse -Force $PkgRoot }
New-Item -ItemType Directory -Force -Path (Join-Path $PkgRoot "assets") | Out-Null
New-Item -ItemType Directory -Force -Path (Join-Path $PkgRoot "bin") | Out-Null
New-Item -ItemType Directory -Force -Path (Join-Path $PkgRoot "scripts") | Out-Null
New-Item -ItemType Directory -Force -Path (Join-Path $PkgRoot "config") | Out-Null
New-Item -ItemType Directory -Force -Path (Join-Path $PkgRoot "models") | Out-Null
New-Item -ItemType Directory -Force -Path (Join-Path $PkgRoot "package") | Out-Null

# If user placed a Microsoft Auto SR .msix/.msixbundle in package\, include it in the release ZIP
$localPkgDir = Join-Path $RepoRoot "package"
if (Test-Path $localPkgDir) {
    Get-ChildItem -Path $localPkgDir -File -ErrorAction SilentlyContinue |
        Where-Object { $_.Extension -in ".msixbundle", ".msix", ".appxbundle", ".appx" } |
        ForEach-Object { Copy-Item $_.FullName (Join-Path $PkgRoot "package\$($_.Name)") -Force }
}

foreach ($t in $tools) {
    Copy-Item (Join-Path $BuildDir $t[0]) (Join-Path $PkgRoot "bin\$($t[0])") -Force
}
Copy-Item (Join-Path $RepoRoot "scripts\Game-Discovery.ps1")      (Join-Path $PkgRoot "scripts\") -Force
Copy-Item (Join-Path $RepoRoot "scripts\Install-AutoSRLNL.ps1")   (Join-Path $PkgRoot "scripts\") -Force
Copy-Item (Join-Path $RepoRoot "scripts\Update-AutoSRLNL.ps1")    (Join-Path $PkgRoot "scripts\") -Force
Copy-Item (Join-Path $RepoRoot "scripts\Uninstall-AutoSRLNL.ps1") (Join-Path $PkgRoot "scripts\") -Force
Copy-Item (Join-Path $RepoRoot "scripts\Check-AutoSRLNL.ps1")     (Join-Path $PkgRoot "scripts\") -Force
Copy-Item (Join-Path $RepoRoot "scripts\AutoSRLNL-UI.ps1")        (Join-Path $PkgRoot "scripts\") -Force
Copy-Item (Join-Path $RepoRoot "scripts\AutoSRLNL-Setup.ps1")     (Join-Path $PkgRoot "scripts\") -Force
Copy-Item (Join-Path $RepoRoot "config\compatible-games.json")    (Join-Path $PkgRoot "config\") -Force
if (Test-Path (Join-Path $RepoRoot "assets\logo.png")) {
    Copy-Item (Join-Path $RepoRoot "assets\logo.png")             (Join-Path $PkgRoot "assets\logo.png") -Force
}
Copy-Item (Join-Path $RepoRoot "Setup.cmd")                       (Join-Path $PkgRoot "Setup.cmd") -Force
Copy-Item (Join-Path $RepoRoot "AutoSRLNL-UI.cmd")                (Join-Path $PkgRoot "AutoSRLNL-UI.cmd") -Force
Copy-Item (Join-Path $RepoRoot "Install.cmd")                     (Join-Path $PkgRoot "Install.cmd") -Force
Copy-Item (Join-Path $RepoRoot "Update.cmd")                      (Join-Path $PkgRoot "Update.cmd") -Force
Copy-Item (Join-Path $RepoRoot "Status.cmd")                      (Join-Path $PkgRoot "Status.cmd") -Force
Copy-Item (Join-Path $RepoRoot "Uninstall.cmd")                   (Join-Path $PkgRoot "Uninstall.cmd") -Force
Copy-Item (Join-Path $RepoRoot "README.md")                       (Join-Path $PkgRoot "README.md") -Force

# Pre-generate default Lunar Lake ONNX models (1080p, 1200p, 1440p, 1600p, 2.8K OLED)
$makeOnnx = Join-Path $PkgRoot "bin\make_onnx_sr.exe"
$specs = @(
    @("640_899_1920_1080.onnx",    1920, 1080, 0.35),
    @("640_899_1920_1080_p.onnx",  1920, 1080, 0.25),
    @("640_899_1920_1200.onnx",    1920, 1200, 0.35),
    @("640_899_1920_1200_p.onnx",  1920, 1200, 0.25),
    @("640_899_2560_1440.onnx",    2560, 1440, 0.35),
    @("640_899_2560_1440_p.onnx",  2560, 1440, 0.25),
    @("900_1279_2560_1440.onnx",   2560, 1440, 0.30),
    @("900_1279_2560_1440_p.onnx", 2560, 1440, 0.20),
    @("640_899_2560_1600.onnx",    2560, 1600, 0.35),
    @("640_899_2560_1600_p.onnx",  2560, 1600, 0.25),
    @("900_1279_2560_1600.onnx",   2560, 1600, 0.30),
    @("900_1279_2560_1600_p.onnx", 2560, 1600, 0.20),
    @("640_899_2880_1800.onnx",    2880, 1800, 0.35),
    @("640_899_2880_1800_p.onnx",  2880, 1800, 0.25),
    @("900_1279_2880_1800.onnx",   2880, 1800, 0.30),
    @("900_1279_2880_1800_p.onnx", 2880, 1800, 0.20)
)
foreach ($s in $specs) {
    & $makeOnnx (Join-Path $PkgRoot "models\$($s[0])") $s[1] $s[2] $s[3]
}

# 3. Create ZIP archive
$zipPath = Join-Path $DistDir "AutoSRLNL-v$Version-win64.zip"
if (Test-Path $zipPath) { Remove-Item $zipPath -Force }
Write-Host "[3/3] Creating $zipPath ..."
Add-Type -AssemblyName System.IO.Compression.FileSystem
[System.IO.Compression.ZipFile]::CreateFromDirectory($PkgRoot, $zipPath, [System.IO.Compression.CompressionLevel]::Optimal, $false)

Write-Host "Package ready: $zipPath" -ForegroundColor Green

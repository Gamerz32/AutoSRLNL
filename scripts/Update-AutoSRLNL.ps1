<#
.SYNOPSIS
    Syncs the latest Microsoft Auto Super Resolution runtime DLLs with Lunar Lake (NPU 4000) support.
.DESCRIPTION
    Run this whenever Microsoft Store updates Microsoft.AutoSuperResolution (9PDJP3D6HQK2).
    If Microsoft.AutoSuperResolution is not yet installed, attempts to install it via winget.
    Copies the latest Microsoft-signed SuperResExt.dll, onnxruntime.dll, and OpenVINO NPU DLLs
    into InstallDir (default: %LOCALAPPDATA%\srext), deploys Lunar Lake ONNX models,
    and optionally precompiles them on NPU 4000.
#>
[CmdletBinding()]
param(
    [string]$InstallDir = "",
    [string]$MsixPath = "",
    [switch]$PrecompileNPU,
    [switch]$SkipStoreInstall,
    [float]$SharpenStrength = 0.35
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot

function Resolve-SafeInstallDir([string]$Requested) {
    if ($Requested -ne "") {
        $norm = $Requested.TrimEnd('\') + '\'
        if ($norm.Length -gt 63) {
            throw "InstallDir '$norm' is $($norm.Length) chars; dxgi.dll caps SREXTPATH at 63 characters. Choose a shorter path (e.g. C:\srext)."
        }
        return $Requested.TrimEnd('\')
    }
    $localCandidate = Join-Path $env:LOCALAPPDATA "srext"
    if (($localCandidate.Length + 1) -le 63) {
        return $localCandidate
    }
    return "C:\srext"
}

$InstallDir = Resolve-SafeInstallDir $InstallDir

function Find-LatestAutoSRPackage {
    $regBase = "HKCU:\Software\Classes\Local Settings\Software\Microsoft\Windows\CurrentVersion\AppModel\Repository\Packages"
    $candidates = @()

    if (Test-Path $regBase) {
        Get-ChildItem $regBase -ErrorAction SilentlyContinue | Where-Object {
            $_.PSChildName -match '^Microsoft\.AutoSuperResolution2?_.*_x64__8wekyb3d8bbwe$'
        } | ForEach-Object {
            $root = (Get-ItemProperty $_.PSPath -ErrorAction SilentlyContinue).PackageRootFolder
            if ($root -and (Test-Path $root)) {
                $ver = [version](($_.PSChildName -split '_')[1])
                $candidates += [pscustomobject]@{ Name = $_.PSChildName; Version = $ver; Path = $root }
            }
        }
    }

    if ($candidates.Count -eq 0) {
        try {
            Get-AppxPackage -Name "Microsoft.AutoSuperResolution*" -ErrorAction SilentlyContinue | ForEach-Object {
                if ($_.InstallLocation -and (Test-Path $_.InstallLocation)) {
                    $candidates += [pscustomobject]@{ Name = $_.PackageFullName; Version = [version]$_.Version; Path = $_.InstallLocation }
                }
            }
        } catch {}
    }

    if ($candidates.Count -eq 0) { return $null }
    return ($candidates | Sort-Object Version -Descending | Select-Object -First 1)
}

Write-Host "=== AutoSRLNL Runtime Updater ===" -ForegroundColor Cyan

$sourceDir = $null
$tempExtract = $null

if ($MsixPath -ne "") {
    if (-not (Test-Path $MsixPath)) { throw "MSIX/MSIXBundle not found: $MsixPath" }
    $tempExtract = Join-Path $env:TEMP ("AutoSRLNL_msix_" + [guid]::NewGuid().ToString("N"))
    New-Item -ItemType Directory -Force -Path $tempExtract | Out-Null
    Write-Host "[1/4] Extracting $MsixPath ..."
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [System.IO.Compression.ZipFile]::ExtractToDirectory($MsixPath, $tempExtract)
    $innerMsix = Get-ChildItem $tempExtract -Recurse -Filter "*x64*.msix" | Select-Object -First 1
    if ($innerMsix) {
        $innerDir = Join-Path $tempExtract "inner_x64"
        [System.IO.Compression.ZipFile]::ExtractToDirectory($innerMsix.FullName, $innerDir)
        $sourceDir = $innerDir
    } else {
        $sourceDir = $tempExtract
    }
    $pkgLabel = Split-Path -Leaf $MsixPath
} else {
    $pkg = Find-LatestAutoSRPackage
    if (-not $pkg -and -not $SkipStoreInstall) {
        $winget = Get-Command winget -ErrorAction SilentlyContinue
        if ($winget) {
            Write-Host "[1/4] Microsoft.AutoSuperResolution not found. Installing from Microsoft Store via winget (9PDJP3D6HQK2)..." -ForegroundColor Yellow
            & winget install --id 9PDJP3D6HQK2 --source msstore --accept-package-agreements --accept-source-agreements
            $pkg = Find-LatestAutoSRPackage
        }
    }
    if (-not $pkg) {
        Write-Warning "Microsoft.AutoSuperResolution (x64) is not installed on this PC."
        Write-Host "Install it from Microsoft Store (Product ID: 9PDJP3D6HQK2):" -ForegroundColor Yellow
        Write-Host "  https://apps.microsoft.com/detail/9PDJP3D6HQK2" -ForegroundColor Yellow
        Write-Host "Or pass -MsixPath <path-to-msixbundle>." -ForegroundColor Yellow
        exit 1
    }
    $sourceDir = $pkg.Path
    $pkgLabel = "$($pkg.Name) (v$($pkg.Version))"
}

Write-Host "[1/4] Source package: $pkgLabel" -ForegroundColor Green
Write-Host "      Path: $sourceDir"

# 2. Stage runtime DLLs
Write-Host "[2/4] Syncing Microsoft-signed Auto SR & OpenVINO runtime DLLs to $InstallDir ..."
New-Item -ItemType Directory -Force -Path $InstallDir | Out-Null
New-Item -ItemType Directory -Force -Path (Join-Path $InstallDir "ptl") | Out-Null

$dlls = Get-ChildItem -Path $sourceDir -Filter "*.dll"
foreach ($d in $dlls) {
    Copy-Item -Path $d.FullName -Destination (Join-Path $InstallDir $d.Name) -Force
}
$manifest = Join-Path $sourceDir "openvino_runtime.manifest"
if (Test-Path $manifest) {
    Copy-Item -Path $manifest -Destination (Join-Path $InstallDir "openvino_runtime.manifest") -Force
}

@{
    SyncedFrom      = $pkgLabel
    SyncedAtUtc     = (Get-Date).ToUniversalTime().ToString("o")
    InstallDir      = $InstallDir
    SharpenStrength = $SharpenStrength
} | ConvertTo-Json | Set-Content -Path (Join-Path $InstallDir "autosrlnl_state.json") -Encoding UTF8

# 3. Check if Microsoft ever shipped official LNL models; otherwise deploy Lunar Lake ONNX models
$officialLnl = Join-Path $sourceDir "lnl"
if ((Test-Path $officialLnl) -and ((Get-ChildItem $officialLnl -Filter "*.epctx" -ErrorAction SilentlyContinue).Count -gt 0)) {
    Write-Host "[3/4] Found official Microsoft LNL models in package! Copying to $InstallDir\lnl ..." -ForegroundColor Green
    New-Item -ItemType Directory -Force -Path (Join-Path $InstallDir "lnl") | Out-Null
    Copy-Item -Path (Join-Path $officialLnl "*") -Destination (Join-Path $InstallDir "lnl") -Force
} else {
    Write-Host "[3/4] Deploying Lunar Lake (NPU 4000) ONNX models to $InstallDir\ptl ..."
    $ptlDir = Join-Path $InstallDir "ptl"
    $makeOnnx = @(
        (Join-Path $RepoRoot "bin\make_onnx_sr.exe"),
        (Join-Path $RepoRoot "build\make_onnx_sr.exe")
    ) | Where-Object { Test-Path $_ } | Select-Object -First 1

    $prebuiltModels = Join-Path $RepoRoot "models"
    if ($makeOnnx) {
        $perfStrength = [math]::Round([math]::Max(0.10, $SharpenStrength - 0.10), 2)
        $specs = @(
            @("640_899_1920_1080.onnx",    1920, 1080, $SharpenStrength),
            @("640_899_1920_1080_p.onnx",  1920, 1080, $perfStrength),
            @("640_899_1920_1200.onnx",    1920, 1200, $SharpenStrength),
            @("640_899_1920_1200_p.onnx",  1920, 1200, $perfStrength),
            @("640_899_2560_1600.onnx",    2560, 1600, $SharpenStrength),
            @("640_899_2560_1600_p.onnx",  2560, 1600, $perfStrength),
            @("900_1279_2560_1600.onnx",   2560, 1600, $SharpenStrength),
            @("900_1279_2560_1600_p.onnx", 2560, 1600, $perfStrength)
        )
        foreach ($s in $specs) {
            $outFile = Join-Path $ptlDir $s[0]
            & $makeOnnx $outFile $s[1] $s[2] $s[3]
        }
    } elseif (Test-Path $prebuiltModels) {
        Copy-Item -Path (Join-Path $prebuiltModels "*.onnx") -Destination $ptlDir -Force
        Write-Host "      Copied prebuilt ONNX models from $prebuiltModels"
    } else {
        throw "Neither make_onnx_sr.exe nor prebuilt models\ folder found. Run scripts\Build-Package.ps1 first."
    }
}

# 4. Optional NPU 4000 precompilation
if ($PrecompileNPU) {
    $probe = @(
        (Join-Path $RepoRoot "bin\probe_srext.exe"),
        (Join-Path $RepoRoot "build\probe_srext.exe")
    ) | Where-Object { Test-Path $_ } | Select-Object -First 1

    if ($probe) {
        Write-Host "[4/4] Precompiling Lunar Lake models on Intel NPU 4000 (this takes ~15s per model) ..."
        & $probe (Join-Path $InstallDir "SuperResExt.dll") --compile-all
    } else {
        Write-Warning "probe_srext.exe not found; skipping precompilation (models will compile on first game launch)."
    }
} else {
    Write-Host "[4/4] Skipping NPU precompilation (pass -PrecompileNPU to warm the NPU4000 cache now)."
}

if ($tempExtract -and (Test-Path $tempExtract)) {
    Remove-Item -Recurse -Force $tempExtract -ErrorAction SilentlyContinue
}

Write-Host "Done! AutoSRLNL runtime synced at $InstallDir" -ForegroundColor Green

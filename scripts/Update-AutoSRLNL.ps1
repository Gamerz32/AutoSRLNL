<#
.SYNOPSIS
    Syncs the latest Microsoft Auto Super Resolution runtime DLLs with Lunar Lake (NPU 4000) support.
.DESCRIPTION
    Run this whenever Microsoft updates Microsoft.AutoSuperResolution (9PDJP3D6HQK2).
    Resolves the runtime from: (1) -MsixPath, (2) a bundled .msixbundle/.msix in the package\ folder,
    or (3) an existing local WindowsApps installation. Copies the Microsoft-signed SuperResExt.dll,
    onnxruntime.dll, and OpenVINO NPU DLLs into InstallDir (default: %LOCALAPPDATA%\srext),
    deploys Lunar Lake ONNX models, and optionally precompiles them on NPU 4000.
#>
[CmdletBinding()]
param(
    [string]$InstallDir = "",
    [string]$MsixPath = "",
    [ValidateSet("QuickSRNetSmall", "XLSR", "Sharpen3x3")]
    [string]$ModelPreset = "QuickSRNetSmall",
    [switch]$PrecompileNPU,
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

# Priority order:
#   1) Explicit -MsixPath
#   2) Installed Microsoft.AutoSuperResolution in WindowsApps (e.g. installed via App Installer)
#   3) Adjacent .msixbundle/.msix in package\, root, or parent folder as fallback
$pkg = $null
if ($MsixPath -eq "") {
    $pkg = Find-LatestAutoSRPackage
    if (-not $pkg) {
        $searchDirs = @(
            (Join-Path $RepoRoot "package"),
            $RepoRoot,
            (Split-Path -Parent $RepoRoot)
        ) | Where-Object { $_ -and (Test-Path $_) }

        foreach ($dir in $searchDirs) {
            $bundled = Get-ChildItem -Path $dir -File -ErrorAction SilentlyContinue |
                       Where-Object { $_.Extension -in ".msixbundle", ".msix", ".appxbundle", ".appx" } |
                       Sort-Object LastWriteTime -Descending | Select-Object -First 1
            if ($bundled) {
                $MsixPath = $bundled.FullName
                break
            }
        }
    }
}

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
} elseif ($pkg) {
    $sourceDir = $pkg.Path
    $pkgLabel = "$($pkg.Name) (v$($pkg.Version))"
} else {
    Write-Warning "Microsoft.AutoSuperResolution (x64) is not installed."
    Write-Host "Install the Microsoft.AutoSuperResolution .msixbundle/.msix from the GitHub Release page using Windows App Installer, then re-run Install.cmd." -ForegroundColor Yellow
    exit 1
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
    ModelPreset     = $ModelPreset
    SharpenStrength = $SharpenStrength
} | ConvertTo-Json | Set-Content -Path (Join-Path $InstallDir "autosrlnl_state.json") -Encoding UTF8

# 3. Check if Microsoft ever shipped official LNL models; otherwise deploy Lunar Lake ONNX models
$officialLnl = Join-Path $sourceDir "lnl"
if ((Test-Path $officialLnl) -and ((Get-ChildItem $officialLnl -Filter "*.epctx" -ErrorAction SilentlyContinue).Count -gt 0)) {
    Write-Host "[3/4] Found official Microsoft LNL models in package! Copying to $InstallDir\lnl ..." -ForegroundColor Green
    New-Item -ItemType Directory -Force -Path (Join-Path $InstallDir "lnl") | Out-Null
    Copy-Item -Path (Join-Path $officialLnl "*") -Destination (Join-Path $InstallDir "lnl") -Force
} else {
    Write-Host "[3/4] Deploying Lunar Lake (NPU 4000) ONNX models (Preset: $ModelPreset) to $InstallDir\ptl ..."
    $ptlDir = Join-Path $InstallDir "ptl"
    $makeOnnx = @(
        (Join-Path $RepoRoot "bin\make_onnx_sr.exe"),
        (Join-Path $RepoRoot "build\make_onnx_sr.exe")
    ) | Where-Object { Test-Path $_ } | Select-Object -First 1

    $wrapOnnx = @(
        (Join-Path $RepoRoot "bin\wrap_sr_onnx.exe"),
        (Join-Path $RepoRoot "build\wrap_sr_onnx.exe")
    ) | Where-Object { Test-Path $_ } | Select-Object -First 1

    $trainedSrcOnnx = $null
    if ($ModelPreset -ne "Sharpen3x3" -and $wrapOnnx) {
        $modelUrls = @{
            "QuickSRNetSmall" = @{
                Url  = "https://qaihub-public-assets.s3.us-west-2.amazonaws.com/qai-hub-models/models/quicksrnetsmall/releases/v0.69.0/quicksrnetsmall-onnx-w8a8.zip"
                File = "quicksrnetsmall.onnx"
            }
            "XLSR" = @{
                Url  = "https://qaihub-public-assets.s3.us-west-2.amazonaws.com/qai-hub-models/models/xlsr/releases/v0.69.0/xlsr-onnx-w8a8.zip"
                File = "xlsr.onnx"
            }
        }
        $info = $modelUrls[$ModelPreset]
        $cacheDir = Join-Path $InstallDir ".model_cache\$ModelPreset"
        $zipFile  = Join-Path $cacheDir "$ModelPreset-w8a8.zip"
        try {
            New-Item -ItemType Directory -Force -Path $cacheDir | Out-Null
            if (-not (Test-Path $zipFile)) {
                Write-Host "      Downloading trained $ModelPreset (w8a8 INT8) from Qualcomm AI Hub..." -ForegroundColor Cyan
                & curl.exe -sL -o $zipFile $info.Url
            }
            $extractDir = Join-Path $cacheDir "extracted"
            if (-not (Test-Path $extractDir)) {
                Add-Type -AssemblyName System.IO.Compression.FileSystem
                [System.IO.Compression.ZipFile]::ExtractToDirectory($zipFile, $extractDir)
            }
            $foundOnnx = Get-ChildItem -Path $extractDir -Recurse -Filter $info.File | Select-Object -First 1
            if ($foundOnnx) { $trainedSrcOnnx = $foundOnnx.FullName }
        } catch {
            Write-Warning "Failed to download $ModelPreset ($($_.Exception.Message)); falling back to Sharpen3x3."
        }
    }

    $prebuiltModels = Join-Path $RepoRoot "models"
    if ($makeOnnx) {
        $perfStrength = [math]::Round([math]::Max(0.10, $SharpenStrength - 0.10), 2)
        $targets = @(
            @("640_899_1920_1080",   1920, 1080),
            @("640_899_1920_1200",   1920, 1200),
            @("640_899_2560_1600",   2560, 1600),
            @("900_1279_2560_1600",  2560, 1600)
        )
        foreach ($t in $targets) {
            $qualOut = Join-Path $ptlDir "$($t[0]).onnx"
            $perfOut = Join-Path $ptlDir "$($t[0])_p.onnx"
            # Quality variant: trained neural SR (if selected & available), else Sharpen3x3
            if ($trainedSrcOnnx -and $wrapOnnx) {
                & $wrapOnnx $trainedSrcOnnx $qualOut $t[1] $t[2] 4
            } else {
                & $makeOnnx $qualOut $t[1] $t[2] $SharpenStrength
            }
            # Performance variant (_p): always fast 100+ FPS Sharpen3x3 for high-framerate mode
            & $makeOnnx $perfOut $t[1] $t[2] $perfStrength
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

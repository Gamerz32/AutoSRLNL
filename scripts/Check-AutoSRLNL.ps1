<#
.SYNOPSIS
    Read-only diagnostic & status check for AutoSRLNL on Intel Core Ultra Series 2 (Lunar Lake).
.EXAMPLE
    .\scripts\Check-AutoSRLNL.ps1
    .\scripts\Check-AutoSRLNL.ps1 -AsObject
#>
[CmdletBinding()]
param(
    [switch]$AsObject
)

$ErrorActionPreference = "SilentlyContinue"
$gpuPrefKey = "HKCU:\Software\Microsoft\DirectX\UserGpuPreferences"

# 1. Windows version
$cv = Get-ItemProperty "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion" -ErrorAction SilentlyContinue
$winVer = if ($cv) { "Windows 11 $($cv.DisplayVersion) (Build $($cv.CurrentBuildNumber).$($cv.UBR))" } else { "Unknown" }

# 2. Lunar Lake NPU 4000 detection (PCI\VEN_8086&DEV_643E)
$npuKey = Get-ChildItem "HKLM:\SYSTEM\CurrentControlSet\Enum\PCI" -ErrorAction SilentlyContinue |
          Where-Object { $_.PSChildName -like "VEN_8086&DEV_643E*" } | Select-Object -First 1
$npuDetected = [bool]$npuKey
$npuLabel = if ($npuDetected) { "Intel AI Boost NPU 4000 (VEN_8086&DEV_643E)" } else { "Not detected (VEN_8086&DEV_643E not found)" }

# 3. Microsoft Auto SR Store package
$storePkg = $null
$regBase = "HKCU:\Software\Classes\Local Settings\Software\Microsoft\Windows\CurrentVersion\AppModel\Repository\Packages"
if (Test-Path $regBase) {
    $storePkg = Get-ChildItem $regBase -ErrorAction SilentlyContinue |
        Where-Object { $_.PSChildName -match '^Microsoft\.AutoSuperResolution2?_.*_x64__8wekyb3d8bbwe$' } |
        ForEach-Object {
            $root = (Get-ItemProperty $_.PSPath -ErrorAction SilentlyContinue).PackageRootFolder
            if ($root -and (Test-Path $root)) {
                [pscustomobject]@{ Name = $_.PSChildName; Version = [version](($_.PSChildName -split '_')[1]); Path = $root }
            }
        } | Sort-Object Version -Descending | Select-Object -First 1
}
if (-not $storePkg) {
    try {
        $storePkg = Get-AppxPackage -Name "Microsoft.AutoSuperResolution*" -ErrorAction SilentlyContinue |
            ForEach-Object { [pscustomobject]@{ Name = $_.PackageFullName; Version = [version]$_.Version; Path = $_.InstallLocation } } |
            Sort-Object Version -Descending | Select-Object -First 1
    } catch {}
}

# 4. SREXTPATH & staged runtime
$srExtPath = [Environment]::GetEnvironmentVariable("SREXTPATH", "User")
$stageDir  = if ($srExtPath) { $srExtPath.TrimEnd('\') } else { "" }
$state     = $null
$dllValid  = $false
$modelCount = 0
$cacheCount = 0
if ($stageDir -and (Test-Path $stageDir)) {
    $stateFile = Join-Path $stageDir "autosrlnl_state.json"
    if (Test-Path $stateFile) {
        try { $state = Get-Content $stateFile -Raw | ConvertFrom-Json } catch {}
    }
    $srDll = Join-Path $stageDir "SuperResExt.dll"
    if (Test-Path $srDll) {
        $sig = Get-AuthenticodeSignature -FilePath $srDll
        $dllValid = ($sig.Status -eq "Valid") -and $sig.SignerCertificate -and ($sig.SignerCertificate.Subject -match 'CN=Microsoft Corporation(,|$)')
    }
    $ptlDir = Join-Path $stageDir "ptl"
    $lnlDir = Join-Path $stageDir "lnl"
    if (Test-Path $ptlDir) { $modelCount += (Get-ChildItem $ptlDir -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -in ".onnx", ".epctx" }).Count }
    if (Test-Path $lnlDir) { $modelCount += (Get-ChildItem $lnlDir -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -in ".onnx", ".epctx" }).Count }
}
$asrCache = Join-Path $env:LOCALAPPDATA "Microsoft\.asrcache"
if (Test-Path $asrCache) {
    $cacheCount = (Get-ChildItem $asrCache -File -Recurse -ErrorAction SilentlyContinue).Count
}

$presetRaw = if ($state -and $state.ModelPreset) { $state.ModelPreset } else { "Not configured" }
$modeFriendly = switch ($presetRaw) {
    "QuickSRNetSmall" { "Balanced (QuickSRNetSmall)" }
    "XLSR"            { "Quality (XLSR)" }
    "Sharpen3x3"      { "Performance (Sharpen3x3)" }
    default           { $presetRaw }
}

# 5. Registry SRExtConfig & enabled games
$srExtCfg = $null
$globalAutoSR = $false
$enabledGames = @()
if (Test-Path $gpuPrefKey) {
    $props = Get-ItemProperty $gpuPrefKey -ErrorAction SilentlyContinue
    if ($props.PSObject.Properties["SRExtConfig"]) {
        $srExtCfg = [uint32]$props.SRExtConfig
    }
    if ($props.PSObject.Properties["DirectXUserGlobalSettings"]) {
        $globalAutoSR = ([string]$props.DirectXUserGlobalSettings -match "DXGIEffects=1028")
    }
    foreach ($p in $props.PSObject.Properties) {
        if ($p.Name -match '\.exe$' -and ([string]$p.Value -match 'DXGIEffects=1028')) {
            $enabledGames += $p.Name
        }
    }
}
$srExtCfgOk = ($null -ne $srExtCfg) -and (($srExtCfg -band 0x04000800) -eq 0x04000800)

# 6. Velocity Feature 60066416
function Get-FeatureState60066416([uint32]$ConfigType) {
    if (-not ("AutoSRLNLStatusFeat" -as [type])) {
        $cs = @"
using System;
using System.Runtime.InteropServices;
[StructLayout(LayoutKind.Sequential)]
public struct RTL_FEATURE_CFG_STATUS {
    public uint FeatureId;
    public uint Flags;
    public uint VariantPayload;
}
public static class AutoSRLNLStatusFeat {
    [DllImport("ntdll.dll")]
    public static extern int RtlQueryFeatureConfiguration(uint featureId, uint configType, out ulong changeStamp, out RTL_FEATURE_CFG_STATUS config);
    public static int Query(uint featureId, uint configType) {
        ulong s; RTL_FEATURE_CFG_STATUS c;
        int r = RtlQueryFeatureConfiguration(featureId, configType, out s, out c);
        if (r != 0) return -1;
        return (int)((c.Flags >> 4) & 0x3);
    }
}
"@
        Add-Type -TypeDefinition $cs -ErrorAction SilentlyContinue
    }
    try { return [AutoSRLNLStatusFeat]::Query(60066416, $ConfigType) } catch { return -1 }
}

$rtState   = Get-FeatureState60066416 0
$bootState = Get-FeatureState60066416 1
$featureStatus = if ($rtState -eq 2) {
    "Enabled"
} elseif ($bootState -eq 2) {
    "Pending Reboot"
} else {
    "Not Enabled"
}

$result = [pscustomobject]@{
    WindowsVersion = $winVer
    NpuDetected    = $npuDetected
    NpuLabel       = $npuLabel
    StoreInstalled = [bool]$storePkg
    StoreVersion   = if ($storePkg) { "$($storePkg.Version)" } else { "Not installed" }
    SrExtPath      = if ($srExtPath) { $srExtPath } else { "Not set" }
    DllSignatureOk = $dllValid
    ModelPreset    = $presetRaw
    ModeFriendly   = $modeFriendly
    ModelCount     = $modelCount
    NpuCacheFiles  = $cacheCount
    SrExtConfig    = if ($null -ne $srExtCfg) { "0x{0:X8}" -f $srExtCfg } else { "Not set" }
    SrExtConfigOk  = $srExtCfgOk
    GlobalAutoSR   = $globalAutoSR
    Feature60066416 = $featureStatus
    EnabledGames   = ($enabledGames | Sort-Object)
}

if ($AsObject) {
    return $result
}

Write-Host "==========================================================" -ForegroundColor Cyan
Write-Host "  AutoSRLNL Status & Diagnostics Report" -ForegroundColor Cyan
Write-Host "==========================================================" -ForegroundColor Cyan
Write-Host ("  Windows          : {0}" -f $result.WindowsVersion)
Write-Host ("  Lunar Lake NPU   : {0}" -f $result.NpuLabel) -ForegroundColor $(if ($result.NpuDetected) { "Green" } else { "Yellow" })
Write-Host ("  Auto SR Store App: {0}" -f $(if ($result.StoreInstalled) { "Installed (v$($result.StoreVersion))" } else { "NOT INSTALLED (https://apps.microsoft.com/detail/9pdjp3d6hqk2)" })) -ForegroundColor $(if ($result.StoreInstalled) { "Green" } else { "Red" })
Write-Host ("  SREXTPATH        : {0}" -f $result.SrExtPath) -ForegroundColor $(if ($result.SrExtPath -ne "Not set") { "Green" } else { "Yellow" })
Write-Host ("  Runtime DLL Sig  : {0}" -f $(if ($result.DllSignatureOk) { "Valid (Microsoft Signed)" } else { "Missing or Not Staged" })) -ForegroundColor $(if ($result.DllSignatureOk) { "Green" } else { "Yellow" })
Write-Host ("  Active Mode      : {0}" -f $result.ModeFriendly)
Write-Host ("  Staged Models    : {0} model(s) ({1} cached NPU file(s))" -f $result.ModelCount, $result.NpuCacheFiles)
Write-Host ("  SRExtConfig      : {0} ({1})" -f $result.SrExtConfig, $(if ($result.SrExtConfigOk) { "OK" } else { "Not configured" })) -ForegroundColor $(if ($result.SrExtConfigOk) { "Green" } else { "Yellow" })
Write-Host ("  Anti-Cheat Guard : {0}" -f $(if (-not $result.GlobalAutoSR) { "Safe (Per-game mode only)" } else { "WARNING: Global DXGIEffects is set" })) -ForegroundColor $(if (-not $result.GlobalAutoSR) { "Green" } else { "Red" })
Write-Host ("  Feature 60066416 : {0}" -f $result.Feature60066416) -ForegroundColor $(if ($result.Feature60066416 -eq "Enabled") { "Green" } elseif ($result.Feature60066416 -eq "Pending Reboot") { "Yellow" } else { "Red" })
Write-Host ""
Write-Host ("  Enabled Games ({0}):" -f $result.EnabledGames.Count) -ForegroundColor Cyan
if ($result.EnabledGames.Count -eq 0) {
    Write-Host "    (None yet — run Install.cmd or AutoSRLNL-UI.cmd)" -ForegroundColor Yellow
} else {
    foreach ($g in $result.EnabledGames) {
        $exists = if (Test-Path $g) { "" } else { " [file missing]" }
        Write-Host ("    - {0}{1}" -f $g, $exists)
    }
}
Write-Host "==========================================================" -ForegroundColor Cyan

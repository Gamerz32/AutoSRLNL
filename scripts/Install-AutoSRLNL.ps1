<#
.SYNOPSIS
    Installs and configures AutoSRLNL (Windows Automatic Super Resolution for Intel Core Ultra Series 2 / Lunar Lake).
    Uses STRICT per-game opt-in (never touches non-listed games) and built-in anti-cheat detection.
.EXAMPLE
    .\scripts\Install-AutoSRLNL.ps1
    .\scripts\Install-AutoSRLNL.ps1 -GamesListUrl "https://raw.githubusercontent.com/<user>/AutoSRLNL/main/config/compatible-games.json"
    .\scripts\Install-AutoSRLNL.ps1 -AddGame "D:\Games\MyGame\game.exe"
    .\scripts\Install-AutoSRLNL.ps1 -RemoveGame "D:\Games\MyGame\game.exe"
#>
[CmdletBinding()]
param(
    [string]$InstallDir = "",
    [string]$MsixPath = "",
    [ValidateSet("QuickSRNetSmall", "XLSR", "Sharpen3x3")]
    [string]$ModelPreset = "QuickSRNetSmall",
    [string]$GamesListUrl = "",
    [string[]]$AddGame = @(),
    [string[]]$RemoveGame = @(),
    [switch]$NoAutoDetectGames,
    [switch]$PrecompileNPU,
    [switch]$VerboseLog,
    [switch]$SkipViVeTool,
    [switch]$EnableWindowsSettingsToggle,
    [switch]$DisableWindowsSettingsToggle,
    [switch]$Force,
    [float]$SharpenStrength = 0.35
)

$ErrorActionPreference = "Stop"
$RepoRoot   = Split-Path -Parent $PSScriptRoot
$gpuPrefKey = "HKCU:\Software\Microsoft\DirectX\UserGpuPreferences"
$d3dconfig  = "$env:SystemRoot\System32\d3dconfig.exe"

# Resolve default InstallDir (%LOCALAPPDATA%\srext if <= 63 chars, else C:\srext)
if ($InstallDir -eq "") {
    $localCandidate = Join-Path $env:LOCALAPPDATA "srext"
    $InstallDir = if (($localCandidate.Length + 1) -le 63) { $localCandidate } else { "C:\srext" }
}
$normDir = $InstallDir.TrimEnd('\') + '\'
if ($normDir.Length -gt 63) {
    throw "InstallDir '$normDir' is $($normDir.Length) chars; dxgi.dll caps SREXTPATH at 63 characters."
}

function Test-GameHasAntiCheat([string]$ExePath) {
    $leaf = Split-Path -Leaf $ExePath
    if ($leaf -match '(?i)(_be\.exe$|_eac\.exe$|start_protected_game\.exe|easyanticheat|battleye)') {
        return $leaf
    }

    $exeDir = Split-Path -Parent $ExePath
    $scanDirs = [System.Collections.Generic.List[string]]::new()
    if ($exeDir) { [void]$scanDirs.Add($exeDir) }

    # Walk up to 3 levels to reach the true game root (handles Unreal Engine <Game>\Binaries\Win64\*.exe)
    # while stopping before shared library folders like steamapps\common or Epic Games.
    $stopNames = @("common", "steamapps", "epic games", "games", "program files", "program files (x86)", "xboxgames")
    $cur = $exeDir
    for ($i = 0; $i -lt 3; $i++) {
        $parent = Split-Path -Parent $cur
        if (-not $parent -or $parent -eq $cur) { break }
        $parentLeaf = (Split-Path -Leaf $parent).ToLowerInvariant()
        if ($stopNames -contains $parentLeaf) { break }
        [void]$scanDirs.Add($parent)
        $cur = $parent
    }

    $acPatterns = @(
        "*EasyAntiCheat*", "start_protected_game.exe", "*BattlEye*", "*BEService*", "*BEClient*",
        "*EAAntiCheat*", "*vgc.exe", "*vgk.sys", "*randgrid*",
        "*ACE-Guard*", "*AntiCheatExpert*", "*SGuard*", "*TenProtect*",
        "*mhyprot*", "*HoYoKProtect*", "*GameGuard*", "*nProtect*",
        "*XIGNCODE*", "*FairFight*", "*EQU8*", "*DenuvoAntiCheat*", "*Wellbia*"
    )
    foreach ($dir in ($scanDirs | Select-Object -Unique)) {
        if (-not (Test-Path $dir)) { continue }
        foreach ($pat in $acPatterns) {
            $hit = Get-ChildItem -Path $dir -Filter $pat -Depth 2 -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($hit) {
                return $hit.Name
            }
        }
    }
    return $null
}

function Test-SafeExePath([string]$PathValue) {
    if ([string]::IsNullOrWhiteSpace($PathValue)) { return $false }
    if ($PathValue -match '[\x00-\x1F;]') { return $false }
    if ($PathValue -notmatch '\.exe$') { return $false }
    return $true
}

function Expand-ArchiveSafe([string]$ZipPath, [string]$DestDir) {
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    New-Item -ItemType Directory -Force -Path $DestDir | Out-Null
    $destFull = [System.IO.Path]::GetFullPath($DestDir)
    if (-not $destFull.EndsWith([System.IO.Path]::DirectorySeparatorChar)) {
        $destFull += [System.IO.Path]::DirectorySeparatorChar
    }
    $zip = [System.IO.Compression.ZipFile]::OpenRead($ZipPath)
    try {
        foreach ($entry in $zip.Entries) {
            if ([string]::IsNullOrEmpty($entry.Name)) { continue }
            $targetPath = [System.IO.Path]::GetFullPath((Join-Path $destFull $entry.FullName))
            if (-not $targetPath.StartsWith($destFull, [System.StringComparison]::OrdinalIgnoreCase)) {
                throw "Blocked unsafe archive entry (path traversal): $($entry.FullName)"
            }
            $parent = Split-Path -Parent $targetPath
            if (-not (Test-Path $parent)) { New-Item -ItemType Directory -Force -Path $parent | Out-Null }
            [System.IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $targetPath, $true)
        }
    } finally {
        $zip.Dispose()
    }
}

function Enable-GameAutoSR([string]$ExePath, [string]$Label, [bool]$AllowForce) {
    if (-not (Test-SafeExePath $ExePath)) {
        Write-Warning "Rejected invalid executable path (must be a .exe path without ';' or control characters): $ExePath"
        return $false
    }
    if (-not (Test-Path $ExePath -PathType Leaf)) {
        Write-Warning "Game executable not found: $ExePath"
        return $false
    }
    $fullExe = (Resolve-Path $ExePath).Path
    if (-not (Test-SafeExePath $fullExe)) {
        Write-Warning "Rejected resolved executable path: $fullExe"
        return $false
    }

    $acHit = Test-GameHasAntiCheat $fullExe
    if ($acHit -and -not $AllowForce) {
        Write-Warning "[Anti-Cheat Guard] Skipped '$Label' ($fullExe) — detected '$acHit'. Pass -Force to override at your own risk."
        return $false
    }

    $beh = "PresentFx.DeviceConfigOverride=0x04040404;AutoSR.LoadFromPath=1;AutoSR.AllowFallback=1;"
    if ($VerboseLog) { $beh += "AutoSR.DebugLog=1;" }

    # Per-app DXGIEffects=1028 (preserves any existing flags like GpuPreference)
    $existing = (Get-ItemProperty -Path $gpuPrefKey -Name $fullExe -ErrorAction SilentlyContinue).$fullExe
    if (-not $existing) {
        $val = "DXGIEffects=1028;"
    } elseif ($existing -match "DXGIEffects=\d+") {
        $val = $existing -replace "DXGIEffects=\d+", "DXGIEffects=1028"
    } else {
        $val = $existing.TrimEnd(';') + ";DXGIEffects=1028;"
    }
    New-ItemProperty -Path $gpuPrefKey -Name $fullExe -PropertyType String -Value $val -Force | Out-Null

    if (Test-Path $d3dconfig) {
        & $d3dconfig apps --add $fullExe | Out-Null
        foreach ($base in @("HKCU:\Software\Microsoft\Direct3D", "HKCU:\Software\Microsoft\Direct3D\Direct3D12")) {
            if (Test-Path $base) {
                Get-ChildItem $base -ErrorAction SilentlyContinue | Where-Object { $_.PSChildName -like "Application*" } | ForEach-Object {
                    $nameVal = (Get-ItemProperty $_.PSPath -Name "Name" -ErrorAction SilentlyContinue).Name
                    if ($nameVal -and ($nameVal.ToLowerInvariant() -eq $fullExe.ToLowerInvariant())) {
                        New-ItemProperty -Path $_.PSPath -Name "D3DBehaviors" -PropertyType String -Value $beh -Force | Out-Null
                    }
                }
            }
        }
    }
    Write-Host "  [Enabled] $Label -> $fullExe" -ForegroundColor Green
    return $true
}

function Disable-GameAutoSR([string]$ExePath) {
    if (-not (Test-SafeExePath $ExePath)) {
        Write-Warning "Rejected invalid executable path: $ExePath"
        return
    }
    $fullExe = if (Test-Path $ExePath -PathType Leaf) { (Resolve-Path $ExePath).Path } else { $ExePath }
    if (Test-Path $gpuPrefKey) {
        $existing = (Get-ItemProperty -Path $gpuPrefKey -Name $fullExe -ErrorAction SilentlyContinue).$fullExe
        if ($existing) {
            $cleaned = ($existing -replace "DXGIEffects=\d+;?", "").Trim()
            if ($cleaned -eq "") {
                Remove-ItemProperty -Path $gpuPrefKey -Name $fullExe -ErrorAction SilentlyContinue
            } else {
                New-ItemProperty -Path $gpuPrefKey -Name $fullExe -PropertyType String -Value $cleaned -Force | Out-Null
            }
        }
    }
    if (Test-Path $d3dconfig) {
        & $d3dconfig apps --remove $fullExe 2>$null | Out-Null
    }
    Write-Host "  [Disabled] $fullExe" -ForegroundColor Yellow
}

function Get-MicrosoftDirectXAppsGames {
    $map = @{}
    $sdbFiles = Get-ChildItem -Path "$env:SystemRoot\AppPatch\DirectXApps*.sdb" -ErrorAction SilentlyContinue
    if (-not $sdbFiles) { return $map }

    if (-not ("AutoSRLNLSdbReader" -as [type])) {
        $cs = @"
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;

public static class AutoSRLNLSdbReader {
    [DllImport("apphelp.dll", CharSet = CharSet.Unicode)]
    public static extern IntPtr SdbOpenDatabase(string path, int pathType);
    [DllImport("apphelp.dll")]
    public static extern void SdbCloseDatabase(IntPtr pdb);
    [DllImport("apphelp.dll")]
    public static extern uint SdbFindFirstTag(IntPtr pdb, uint tiParent, ushort tTag);
    [DllImport("apphelp.dll")]
    public static extern uint SdbFindNextTag(IntPtr pdb, uint tiParent, uint tiPrev);
    [DllImport("apphelp.dll")]
    public static extern IntPtr SdbGetStringTagPtr(IntPtr pdb, uint tiWhich);
    [DllImport("apphelp.dll")]
    public static extern ulong SdbReadQWORDTag(IntPtr pdb, uint tiWhich, ulong qwDefault);

    public static List<string[]> ReadAutoSRGames(string path) {
        var results = new List<string[]>();
        IntPtr pdb = SdbOpenDatabase(path, 0);
        if (pdb == IntPtr.Zero) return results;
        try {
            uint tiDb = SdbFindFirstTag(pdb, 0, 0x7001);
            for (uint tiExe = SdbFindFirstTag(pdb, tiDb, 0x7007); tiExe != 0; tiExe = SdbFindNextTag(pdb, tiDb, tiExe)) {
                uint tiName = SdbFindFirstTag(pdb, tiExe, 0x6001);
                uint tiApp  = SdbFindFirstTag(pdb, tiExe, 0x6006);
                string exeName = tiName != 0 ? Marshal.PtrToStringUni(SdbGetStringTagPtr(pdb, tiName)) : "";
                string appName = tiApp  != 0 ? Marshal.PtrToStringUni(SdbGetStringTagPtr(pdb, tiApp))  : "";
                if (string.IsNullOrEmpty(exeName)) continue;

                for (uint tiData = SdbFindFirstTag(pdb, tiExe, 0x700F); tiData != 0; tiData = SdbFindNextTag(pdb, tiExe, tiData)) {
                    uint tiDName = SdbFindFirstTag(pdb, tiData, 0x6001);
                    string dName = tiDName != 0 ? Marshal.PtrToStringUni(SdbGetStringTagPtr(pdb, tiDName)) : "";
                    if (dName == "DXGIEffects" || dName.StartsWith("DXGIEffects_Intel", StringComparison.OrdinalIgnoreCase)) {
                        uint tiQ = SdbFindFirstTag(pdb, tiData, 0x5007);
                        if (tiQ != 0) {
                            ulong q = SdbReadQWORDTag(pdb, tiQ, 0);
                            // Upper 32 bits carry Auto SR platform support flags (0 = non-AutoSR DXGIEffects entry)
                            if ((q >> 32) != 0) {
                                results.Add(new string[] { exeName, string.IsNullOrEmpty(appName) ? exeName : appName });
                                break;
                            }
                        }
                    }
                }
            }
        } finally {
            SdbCloseDatabase(pdb);
        }
        return results;
    }
}
"@
        Add-Type -TypeDefinition $cs -ErrorAction SilentlyContinue
    }

    # Skip overly generic or internal test executable names that could false-match unrelated apps
    $ignoreExes = @("game.exe", "launcher.exe", "client.exe", "trivflip12.exe", "trivflip11.exe")

    foreach ($sdb in $sdbFiles) {
        try {
            $entries = [AutoSRLNLSdbReader]::ReadAutoSRGames($sdb.FullName)
            foreach ($pair in $entries) {
                $exeLower = $pair[0].ToLowerInvariant()
                if ($ignoreExes -contains $exeLower) { continue }
                if (-not $map.ContainsKey($exeLower)) {
                    $map[$exeLower] = $pair[1]
                }
            }
        } catch {
            Write-Warning "Could not read $($sdb.Name): $($_.Exception.Message)"
        }
    }
    return $map
}

function Get-CompatibleGamesCatalog([string]$Url) {
    if ($Url -ne "") {
        if ($Url -notmatch '^https://') {
            throw "GamesListUrl must use https:// (got: $Url)"
        }
        try {
            Write-Host "[Games] Fetching extra compatible games list from $Url ..." -ForegroundColor Cyan
            return (Invoke-RestMethod -Uri $Url -TimeoutSec 10)
        } catch {
            Write-Warning "Could not fetch remote games list ($($_.Exception.Message)); using built-in lists."
        }
    }
    $localJson = Join-Path $RepoRoot "config\compatible-games.json"
    if (Test-Path $localJson) {
        return (Get-Content $localJson -Raw | ConvertFrom-Json)
    }
    return $null
}

function Find-InstalledGameRoots {
    $roots = @()

    # 1. Steam library folders (reads libraryfolders.vdf across all drives)
    $steamPaths = @(
        "${env:ProgramFiles(x86)}\Steam",
        "$env:ProgramFiles\Steam"
    )
    foreach ($sp in $steamPaths) {
        $vdf = Join-Path $sp "steamapps\libraryfolders.vdf"
        if (Test-Path $vdf) {
            $content = Get-Content $vdf -Raw -ErrorAction SilentlyContinue
            [regex]::Matches($content, '"path"\s+"([^"]+)"') | ForEach-Object {
                $lib = ($_.Groups[1].Value -replace '\\\\', '\')
                $common = [System.IO.Path]::Combine($lib, "steamapps\common")
                if ($common -and (Test-Path $common -ErrorAction SilentlyContinue)) { $roots += $common }
            }
        }
        $defCommon = Join-Path $sp "steamapps\common"
        if (Test-Path $defCommon) { $roots += $defCommon }
    }

    # 2. Epic Games manifests
    $epicManifestDir = "$env:ProgramData\Epic\EpicGamesLauncher\Data\Manifests"
    if (Test-Path $epicManifestDir) {
        Get-ChildItem $epicManifestDir -Filter "*.item" -ErrorAction SilentlyContinue | ForEach-Object {
            try {
                $j = Get-Content $_.FullName -Raw | ConvertFrom-Json
                if ($j.InstallLocation -and (Test-Path $j.InstallLocation)) { $roots += $j.InstallLocation }
            } catch {}
        }
    }

    # 3. Xbox Game Pass / XboxGames folders across all fixed drives
    try {
        [System.IO.DriveInfo]::GetDrives() | Where-Object { $_.DriveType -eq 'Fixed' -and $_.IsReady } | ForEach-Object {
            $xboxDir = Join-Path $_.RootDirectory.FullName "XboxGames"
            if (Test-Path $xboxDir) { $roots += $xboxDir }
        }
    } catch {}

    # 4. Ubisoft & GOG common locations
    foreach ($p in @(
        "${env:ProgramFiles(x86)}\Ubisoft\Ubisoft Game Launcher\games",
        "$env:ProgramFiles\Ubisoft\Ubisoft Game Launcher\games",
        "${env:ProgramFiles(x86)}\GOG Galaxy\Games",
        "$env:ProgramFiles\GOG Galaxy\Games",
        "$env:ProgramFiles\Epic Games"
    )) {
        if (Test-Path $p) { $roots += $p }
    }

    return ($roots | Sort-Object -Unique)
}

Write-Host "=== AutoSRLNL Installer for Intel Core Ultra Series 2 (Lunar Lake) ===" -ForegroundColor Cyan

# Handle -RemoveGame quickly if requested
if ($RemoveGame.Count -gt 0) {
    foreach ($g in $RemoveGame) { Disable-GameAutoSR $g }
    if ($AddGame.Count -eq 0 -and $NoAutoDetectGames) { exit 0 }
}

# 1. Configure SRExtConfig in HKCU (strictly no global DXGIEffects toggle!)
$srExtCfg = if ($VerboseLog) { 0x04002805 } else { 0x04002800 }
if (-not (Test-Path $gpuPrefKey)) {
    New-Item -Path $gpuPrefKey -Force | Out-Null
}
New-ItemProperty -Path $gpuPrefKey -Name "SRExtConfig" -PropertyType DWord -Value $srExtCfg -Force | Out-Null
Write-Host ("[Config] Set SRExtConfig = 0x{0:X8} (bTreatUnknownAsLnlptl + ONNX)" -f $srExtCfg) -ForegroundColor Green

$sysSettingsExe = Join-Path $env:SystemRoot "ImmersiveControlPanel\SystemSettings.exe"
if ($EnableWindowsSettingsToggle) {
    Write-Warning "[Experimental / Not Recommended] Enabling Windows Settings Auto SR toggle (SystemSettings.exe override + global DXGIEffects=1028). This may affect multiplayer/anti-cheat games!"
    $beh = "PresentFx.DeviceConfigOverride=0x04040404;AutoSR.LoadFromPath=1;AutoSR.AllowFallback=1;"
    if ($VerboseLog) { $beh += "AutoSR.DebugLog=1;" }
    if ((Test-Path $d3dconfig) -and (Test-Path $sysSettingsExe)) {
        & $d3dconfig apps --add $sysSettingsExe | Out-Null
        foreach ($base in @("HKCU:\Software\Microsoft\Direct3D", "HKCU:\Software\Microsoft\Direct3D\Direct3D12")) {
            if (Test-Path $base) {
                Get-ChildItem $base -ErrorAction SilentlyContinue | Where-Object { $_.PSChildName -like "Application*" } | ForEach-Object {
                    $nameVal = (Get-ItemProperty $_.PSPath -Name "Name" -ErrorAction SilentlyContinue).Name
                    if ($nameVal -and ($nameVal.ToLowerInvariant() -eq $sysSettingsExe.ToLowerInvariant())) {
                        New-ItemProperty -Path $_.PSPath -Name "D3DBehaviors" -PropertyType String -Value $beh -Force | Out-Null
                    }
                }
            }
        }
    }
    $curGlobal = (Get-ItemProperty -Path $gpuPrefKey -Name "DirectXUserGlobalSettings" -ErrorAction SilentlyContinue).DirectXUserGlobalSettings
    if (-not $curGlobal) {
        $newGlobal = "DXGIEffects=1028;"
    } elseif ($curGlobal -match "DXGIEffects=\d+") {
        $newGlobal = $curGlobal -replace "DXGIEffects=\d+", "DXGIEffects=1028"
    } else {
        $newGlobal = $curGlobal.TrimEnd(';') + ";DXGIEffects=1028;"
    }
    New-ItemProperty -Path $gpuPrefKey -Name "DirectXUserGlobalSettings" -PropertyType String -Value $newGlobal -Force | Out-Null
    Write-Host "[Config] Windows Settings Auto SR toggle enabled (reopen Settings > Display > Graphics)." -ForegroundColor Yellow
} elseif ($DisableWindowsSettingsToggle) {
    if (Test-Path $d3dconfig) {
        & $d3dconfig apps --remove $sysSettingsExe 2>$null | Out-Null
    }
    $curGlobal = (Get-ItemProperty -Path $gpuPrefKey -Name "DirectXUserGlobalSettings" -ErrorAction SilentlyContinue).DirectXUserGlobalSettings
    if ($curGlobal -and ($curGlobal -match "DXGIEffects=1028")) {
        $cleaned = ($curGlobal -replace "DXGIEffects=1028;?", "").Trim()
        if ($cleaned -eq "") {
            Remove-ItemProperty -Path $gpuPrefKey -Name "DirectXUserGlobalSettings" -ErrorAction SilentlyContinue
        } else {
            New-ItemProperty -Path $gpuPrefKey -Name "DirectXUserGlobalSettings" -PropertyType String -Value $cleaned -Force | Out-Null
        }
    }
    Write-Host "[Config] Disabled Windows Settings Auto SR toggle (restored strict per-game mode)." -ForegroundColor Green
} else {
    Write-Host "[Config] Strict per-game mode: global DXGIEffects is NOT modified (non-listed games stay untouched)." -ForegroundColor Green
}

# 2. Set SREXTPATH user environment variable
[Environment]::SetEnvironmentVariable("SREXTPATH", $normDir, "User")
$env:SREXTPATH = $normDir
Write-Host "[Config] Set User SREXTPATH = $normDir" -ForegroundColor Green

# 3. Sync Microsoft Auto SR runtime DLLs & Lunar Lake models (from package\ MSIX or local WindowsApps)
$updateArgs = @{
    InstallDir      = $InstallDir
    ModelPreset     = $ModelPreset
    SharpenStrength = $SharpenStrength
}
if ($MsixPath -ne "") { $updateArgs.MsixPath = $MsixPath }
if ($PrecompileNPU)   { $updateArgs.PrecompileNPU = $true }
& (Join-Path $PSScriptRoot "Update-AutoSRLNL.ps1") @updateArgs

# 4. Auto-detect installed compatible games (from Windows DirectXApps.sdb + optional compatible-games.json)
if (-not $NoAutoDetectGames) {
    # Primary source: Microsoft's official Windows 11 Auto SR database (updated automatically via Windows Update)
    $exeMap = Get-MicrosoftDirectXAppsGames
    $sdbCount = $exeMap.Count

    # Merge any additional titles from compatible-games.json (or custom -GamesListUrl)
    $catalog = Get-CompatibleGamesCatalog $GamesListUrl
    if ($catalog -and $catalog.games) {
        foreach ($g in $catalog.games) {
            foreach ($e in $g.executables) {
                $k = $e.ToLowerInvariant()
                if (-not $exeMap.ContainsKey($k)) {
                    $exeMap[$k] = $g.name
                }
            }
        }
    }

    if ($exeMap.Count -gt 0) {
        Write-Host ""
        if ($sdbCount -gt 0) {
            Write-Host "[Games] Loaded $sdbCount official Auto SR entries from Windows DirectXApps.sdb (+ $($exeMap.Count - $sdbCount) extra). Scanning installed game libraries..." -ForegroundColor Cyan
        } else {
            Write-Host "[Games] Scanning installed game libraries against $($exeMap.Count) compatible executables..." -ForegroundColor Cyan
        }

        $foundExes = @{}

        # Check existing UserGpuPreferences paths first (instant!)
        $props = (Get-ItemProperty -Path $gpuPrefKey -ErrorAction SilentlyContinue).PSObject.Properties
        foreach ($p in $props) {
            if ($p.Name -match '\.exe$' -and (Test-Path $p.Name)) {
                $leaf = (Split-Path -Leaf $p.Name).ToLowerInvariant()
                if ($exeMap.ContainsKey($leaf)) {
                    $foundExes[$p.Name.ToLowerInvariant()] = @{ Path = $p.Name; Name = $exeMap[$leaf] }
                }
            }
        }

        # Scan Steam / Epic / Ubisoft / GOG roots (depth <= 4)
        $roots = Find-InstalledGameRoots
        foreach ($r in $roots) {
            Get-ChildItem -Path $r -Filter "*.exe" -Depth 4 -ErrorAction SilentlyContinue | ForEach-Object {
                $leaf = $_.Name.ToLowerInvariant()
                if ($exeMap.ContainsKey($leaf)) {
                    $foundExes[$_.FullName.ToLowerInvariant()] = @{ Path = $_.FullName; Name = $exeMap[$leaf] }
                }
            }
        }

        if ($foundExes.Count -eq 0) {
            Write-Host "  No catalog games detected automatically. You can add any game manually with:" -ForegroundColor Yellow
            Write-Host "    .\scripts\Install-AutoSRLNL.ps1 -AddGame `"C:\Path\To\Game.exe`"" -ForegroundColor Yellow
        } else {
            $enabledCount = 0
            foreach ($item in $foundExes.Values) {
                if (Enable-GameAutoSR $item.Path $item.Name $false) { $enabledCount++ }
            }
            Write-Host "[Games] Enabled AutoSRLNL for $enabledCount safe compatible game(s)." -ForegroundColor Green
        }
    }
}

# 5. Manually requested -AddGame entries
if ($AddGame.Count -gt 0) {
    Write-Host ""
    Write-Host "[Games] Processing manual -AddGame entries..." -ForegroundColor Cyan
    foreach ($exe in $AddGame) {
        Enable-GameAutoSR $exe (Split-Path -Leaf $exe) $Force.IsPresent | Out-Null
    }
}

function Get-VelocityFeatureState([uint32]$FeatureId, [uint32]$ConfigType = 0) {
    if (-not ("AutoSRLNLFeatureCheck" -as [type])) {
        $cs = @"
using System;
using System.Runtime.InteropServices;
[StructLayout(LayoutKind.Sequential)]
public struct RTL_FEATURE_CONFIGURATION {
    public uint FeatureId;
    public uint Flags;
    public uint VariantPayload;
}
public static class AutoSRLNLFeatureCheck {
    [DllImport("ntdll.dll")]
    public static extern int RtlQueryFeatureConfiguration(
        uint featureId,
        uint configType,
        out ulong changeStamp,
        out RTL_FEATURE_CONFIGURATION config);
    public static int QueryState(uint featureId, uint configType) {
        ulong stamp;
        RTL_FEATURE_CONFIGURATION cfg;
        int status = RtlQueryFeatureConfiguration(featureId, configType, out stamp, out cfg);
        if (status != 0) return -1;
        return (int)((cfg.Flags >> 4) & 0x3);
    }
}
"@
        Add-Type -TypeDefinition $cs -ErrorAction SilentlyContinue
    }
    try {
        return [AutoSRLNLFeatureCheck]::QueryState($FeatureId, $ConfigType)
    } catch {
        return -1
    }
}

function Ensure-AutoSRLoadFromPathFeature([string]$ToolsRoot) {
    $fid = [uint32]60066416
    $runtimeState = Get-VelocityFeatureState $fid 0
    $bootState    = Get-VelocityFeatureState $fid 1

    if ($runtimeState -eq 2) {
        Write-Host "[Feature] Windows Feature 60066416 (AutoSR.LoadFromPath) is already enabled!" -ForegroundColor Green
        return
    }
    if ($bootState -eq 2) {
        Write-Host "[Feature] Windows Feature 60066416 is already staged for next boot — reboot to activate." -ForegroundColor Yellow
        return
    }

    Write-Host ""
    Write-Host "[Feature] Windows Feature 60066416 (AutoSR.LoadFromPath) is not enabled on this PC." -ForegroundColor Yellow
    if ($SkipViVeTool) {
        Write-Host "          To enable later, run as Administrator and reboot: vivetool /enable /id:60066416" -ForegroundColor Yellow
        return
    }

    $reply = Read-Host "Would you like to download ViVeTool (from github.com/thebookisclosed/ViVe) and enable feature 60066416 now? (Requires Admin UAC + reboot) [Y/n]"
    if ($reply -ne "" -and $reply -notmatch '^(?i)y(es)?$') {
        Write-Host "Skipped. You can enable it anytime as Admin with: vivetool /enable /id:60066416" -ForegroundColor Yellow
        return
    }

    # Pinned ViVeTool v0.3.4 (Intel/AMD x64) release URL and verified SHA-256 digests
    $pinnedViveUrl     = "https://github.com/thebookisclosed/ViVe/releases/download/v0.3.4/ViVeTool-v0.3.4-IntelAmd.zip"
    $pinnedZipSha256   = "CC27F073F3FE5DD2C3D947FAF558FD4B2F8E34454F812689B0D65EE8A52E4147"
    $pinnedExeSha256   = "D3B69C982622A26AD0B37C65B8F006B5139E50AEB45FDA68734A33CA28706DEA"

    # Check if vivetool.exe is already installed on PATH or in $ToolsRoot\vivetool
    $viveExe = $null
    $isManagedVive = $false
    $cmd = Get-Command vivetool.exe -ErrorAction SilentlyContinue
    if ($cmd) {
        $viveExe = $cmd.Source
    } else {
        $localVive = Join-Path $ToolsRoot "vivetool\ViVeTool.exe"
        if (Test-Path $localVive) {
            $localHash = (Get-FileHash -Path $localVive -Algorithm SHA256).Hash
            if ($localHash -eq $pinnedExeSha256) {
                $viveExe = $localVive
                $isManagedVive = $true
            } else {
                Write-Warning "Cached ViVeTool.exe hash mismatch; re-downloading pinned v0.3.4..."
            }
        }
    }

    if (-not $viveExe) {
        Write-Host "[ViVeTool] Downloading pinned ViVeTool v0.3.4 (IntelAmd) from GitHub..." -ForegroundColor Cyan
        try {
            $viveDir = Join-Path $ToolsRoot "vivetool"
            New-Item -ItemType Directory -Force -Path $viveDir | Out-Null
            $zipPath = Join-Path $viveDir "ViVeTool-v0.3.4-IntelAmd.zip"
            & curl.exe -fsSL -o $zipPath $pinnedViveUrl
            if ($LASTEXITCODE -ne 0 -or -not (Test-Path $zipPath)) {
                throw "Failed to download ViVeTool archive."
            }

            $actualZipHash = (Get-FileHash -Path $zipPath -Algorithm SHA256).Hash
            if ($actualZipHash -ne $pinnedZipSha256) {
                Remove-Item $zipPath -Force -ErrorAction SilentlyContinue
                throw "ViVeTool ZIP SHA-256 mismatch! Expected $pinnedZipSha256, got $actualZipHash."
            }

            Expand-ArchiveSafe $zipPath $viveDir
            Remove-Item $zipPath -Force -ErrorAction SilentlyContinue
            $found = Get-ChildItem -Path $viveDir -Recurse -Filter "ViVeTool.exe" | Select-Object -First 1
            if (-not $found) { throw "ViVeTool.exe not found after extraction." }

            $actualExeHash = (Get-FileHash -Path $found.FullName -Algorithm SHA256).Hash
            if ($actualExeHash -ne $pinnedExeSha256) {
                Remove-Item $found.FullName -Force -ErrorAction SilentlyContinue
                throw "Extracted ViVeTool.exe SHA-256 mismatch! Expected $pinnedExeSha256, got $actualExeHash."
            }

            $viveExe = $found.FullName
            $isManagedVive = $true
            Write-Host "[ViVeTool] Verified (SHA-256 OK) and installed to $viveExe" -ForegroundColor Green
        } catch {
            Write-Warning "Failed to download/verify ViVeTool: $($_.Exception.Message)"
            Write-Host "You can download ViVeTool manually from https://github.com/thebookisclosed/ViVe/releases and run:" -ForegroundColor Yellow
            Write-Host "  vivetool /enable /id:60066416" -ForegroundColor Yellow
            return
        }
    }

    if ($isManagedVive) {
        $preRunHash = (Get-FileHash -Path $viveExe -Algorithm SHA256).Hash
        if ($preRunHash -ne $pinnedExeSha256) {
            Write-Warning "Refusing to elevate ViVeTool.exe: SHA-256 verification failed ($preRunHash)."
            return
        }
    }

    Write-Host "[ViVeTool] Requesting Administrator elevation to enable feature 60066416..." -ForegroundColor Cyan
    try {
        $proc = Start-Process -FilePath $viveExe -ArgumentList "/enable /id:60066416" -Verb RunAs -Wait -PassThru
        if ($proc.ExitCode -eq 0) {
            Write-Host "[Feature] Feature 60066416 enabled! Please reboot your PC for it to take effect." -ForegroundColor Green
        } else {
            Write-Warning "ViVeTool exited with code $($proc.ExitCode)."
        }
    } catch {
        Write-Warning "Elevation cancelled or failed ($($_.Exception.Message)). Run manually as Admin: vivetool /enable /id:60066416"
    }
}

Write-Host ""
Ensure-AutoSRLoadFromPathFeature (Join-Path $InstallDir "tools")

Write-Host ""
Write-Host "=== Installation Complete ===" -ForegroundColor Green
Write-Host "To update after a Microsoft Auto SR update, double-click Update.cmd or run:" -ForegroundColor Cyan
Write-Host "        .\scripts\Update-AutoSRLNL.ps1" -ForegroundColor Cyan

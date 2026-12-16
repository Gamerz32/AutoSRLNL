<#
.SYNOPSIS
    Shared game discovery & anti-cheat detection helpers for AutoSRLNL CLI, GUI, and Setup Wizard.
#>

function Test-GameHasAntiCheat([string]$ExePath) {
    $leaf = Split-Path -Leaf $ExePath
    if ($leaf -match '(?i)(_be\.exe$|_eac\.exe$|start_protected_game\.exe|easyanticheat|battleye)') {
        return $leaf
    }

    $exeDir = Split-Path -Parent $ExePath
    $scanDirs = [System.Collections.Generic.List[string]]::new()
    if ($exeDir) { [void]$scanDirs.Add($exeDir) }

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
            if ($hit) { return $hit.Name }
        }
    }
    return $null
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
        } catch {}
    }
    return $map
}

function Find-InstalledGameRoots {
    $roots = @()

    # 1. Steam library folders (reads libraryfolders.vdf across all drives)
    foreach ($sp in @("${env:ProgramFiles(x86)}\Steam", "$env:ProgramFiles\Steam")) {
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

    # 4. Ubisoft, GOG & default Epic paths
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

function Get-DetectedCompatibleGames([string]$RepoRoot) {
    $gpuPrefKey = "HKCU:\Software\Microsoft\DirectX\UserGpuPreferences"
    $exeMap = Get-MicrosoftDirectXAppsGames

    $localJson = Join-Path $RepoRoot "config\compatible-games.json"
    if (Test-Path $localJson) {
        try {
            $cat = Get-Content $localJson -Raw | ConvertFrom-Json
            if ($cat -and $cat.games) {
                foreach ($g in $cat.games) {
                    foreach ($e in $g.executables) {
                        $k = $e.ToLowerInvariant()
                        if (-not $exeMap.ContainsKey($k)) { $exeMap[$k] = $g.name }
                    }
                }
            }
        } catch {}
    }

    $enabledSet = @{}
    $found = @{}

    if (Test-Path $gpuPrefKey) {
        $props = (Get-ItemProperty -Path $gpuPrefKey -ErrorAction SilentlyContinue).PSObject.Properties
        foreach ($p in $props) {
            if ($p.Name -match '\.exe$') {
                $keyLower = $p.Name.ToLowerInvariant()
                $isEnabled = ([string]$p.Value -match 'DXGIEffects=1028')
                if ($isEnabled) { $enabledSet[$keyLower] = $true }
                if (Test-Path $p.Name -PathType Leaf) {
                    $leaf = (Split-Path -Leaf $p.Name).ToLowerInvariant()
                    if ($exeMap.ContainsKey($leaf) -or $isEnabled) {
                        $title = if ($exeMap.ContainsKey($leaf)) { $exeMap[$leaf] } else { [System.IO.Path]::GetFileNameWithoutExtension($p.Name) }
                        $found[$keyLower] = @{ Path = $p.Name; Name = $title }
                    }
                }
            }
        }
    }

    foreach ($r in (Find-InstalledGameRoots)) {
        Get-ChildItem -Path $r -Filter "*.exe" -Depth 4 -ErrorAction SilentlyContinue | ForEach-Object {
            $leaf = $_.Name.ToLowerInvariant()
            if ($exeMap.ContainsKey($leaf)) {
                $keyLower = $_.FullName.ToLowerInvariant()
                if (-not $found.ContainsKey($keyLower)) {
                    $found[$keyLower] = @{ Path = $_.FullName; Name = $exeMap[$leaf] }
                }
            }
        }
    }

    $list = @()
    foreach ($kv in $found.GetEnumerator()) {
        $path = $kv.Value.Path
        $acHit = Test-GameHasAntiCheat $path
        $list += [pscustomobject]@{
            Name         = $kv.Value.Name
            Path         = $path
            Enabled      = $enabledSet.ContainsKey($kv.Key)
            AntiCheatHit = $acHit
        }
    }
    return ($list | Sort-Object @{Expression={$_.Enabled}; Descending=$true}, Name)
}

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
    [string]$GamesListUrl = "https://raw.githubusercontent.com/Gamerz32/AutoSRLNL/main/config/compatible-games.json",
    [string[]]$AddGame = @(),
    [string[]]$RemoveGame = @(),
    [switch]$NoAutoDetectGames,
    [switch]$PrecompileNPU,
    [switch]$VerboseLog,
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
    $exeDir = Split-Path -Parent $ExePath
    $parentDir = Split-Path -Parent $exeDir
    $scanDirs = @($exeDir)
    # Check one level up for games whose exe is in bin/ or Win64/
    if ($parentDir -and ($exeDir -match '(?i)\\(bin|win64|x64|retail|binaries)$')) {
        $scanDirs += $parentDir
    }
    $acPatterns = @(
        "*EasyAntiCheat*", "*BattlEye*", "*BEService*", "*BEClient*",
        "*EAAntiCheat*", "*vgc.exe", "*vgk.sys", "*randgrid*",
        "*ACE-Guard*", "*mhyprot*", "*HoYoKProtect*", "*GameGuard*",
        "*XIGNCODE*", "*FairFight*", "*AntiCheatExpert*"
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

function Enable-GameAutoSR([string]$ExePath, [string]$Label, [bool]$AllowForce) {
    if (-not (Test-Path $ExePath)) {
        Write-Warning "Game executable not found: $ExePath"
        return $false
    }
    $fullExe = (Resolve-Path $ExePath).Path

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
    $fullExe = if (Test-Path $ExePath) { (Resolve-Path $ExePath).Path } else { $ExePath }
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

function Get-CompatibleGamesCatalog([string]$Url) {
    if ($Url -ne "") {
        try {
            Write-Host "[Games] Fetching latest compatible games list from $Url ..." -ForegroundColor Cyan
            return (Invoke-RestMethod -Uri $Url -TimeoutSec 10)
        } catch {
            Write-Warning "Could not fetch remote games list ($($_.Exception.Message)); falling back to bundled config\compatible-games.json."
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
                $common = Join-Path $lib "steamapps\common"
                if (Test-Path $common) { $roots += $common }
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

    # 3. Ubisoft & GOG common locations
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
Write-Host "[Config] Strict per-game mode: global DXGIEffects is NOT modified (non-listed games stay untouched)." -ForegroundColor Green

# 2. Set SREXTPATH user environment variable
[Environment]::SetEnvironmentVariable("SREXTPATH", $normDir, "User")
$env:SREXTPATH = $normDir
Write-Host "[Config] Set User SREXTPATH = $normDir" -ForegroundColor Green

# 3. Sync Microsoft Auto SR runtime DLLs & Lunar Lake models (auto-installs 9PDJP3D6HQK2 via winget if missing)
$updateArgs = @{
    InstallDir      = $InstallDir
    ModelPreset     = $ModelPreset
    SharpenStrength = $SharpenStrength
}
if ($MsixPath -ne "") { $updateArgs.MsixPath = $MsixPath }
if ($PrecompileNPU)   { $updateArgs.PrecompileNPU = $true }
& (Join-Path $PSScriptRoot "Update-AutoSRLNL.ps1") @updateArgs

# 4. Auto-detect installed compatible games (from Panther Lake / Auto SR compatible catalog)
if (-not $NoAutoDetectGames) {
    $catalog = Get-CompatibleGamesCatalog $GamesListUrl
    if ($catalog -and $catalog.games) {
        Write-Host ""
        Write-Host "[Games] Scanning installed game libraries against $($catalog.games.Count) Auto SR compatible titles..." -ForegroundColor Cyan

        # Build lookup table: lowercase exe name -> game title
        $exeMap = @{}
        foreach ($g in $catalog.games) {
            foreach ($e in $g.executables) {
                $exeMap[$e.ToLowerInvariant()] = $g.name
            }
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

Write-Host ""
Write-Host "=== Installation Complete ===" -ForegroundColor Green
Write-Host "Note: On Windows 11 builds where AutoSR.LoadFromPath is gated by Velocity," -ForegroundColor Yellow
Write-Host "      enable feature ID 60066416 with ViVeTool (as Admin) and reboot:" -ForegroundColor Yellow
Write-Host "        vivetool /enable /id:60066416" -ForegroundColor Yellow
Write-Host "To update after a Microsoft Store Auto SR update, double-click Update.cmd or run:" -ForegroundColor Cyan
Write-Host "        .\scripts\Update-AutoSRLNL.ps1" -ForegroundColor Cyan

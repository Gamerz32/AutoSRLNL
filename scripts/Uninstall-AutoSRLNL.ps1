<#
.SYNOPSIS
    Cleanly uninstalls AutoSRLNL registry overrides, environment variables, and staged files.
#>
[CmdletBinding()]
param(
    [string]$InstallDir = "",
    [switch]$ResetD3DConfig
)

$ErrorActionPreference = "Continue"
Write-Host "=== Uninstalling AutoSRLNL ===" -ForegroundColor Yellow

# Resolve install dir from parameter, SREXTPATH env var, or default %LOCALAPPDATA%\srext
if ($InstallDir -eq "") {
    $envPath = [Environment]::GetEnvironmentVariable("SREXTPATH", "User")
    if ($envPath) {
        $InstallDir = $envPath.TrimEnd('\')
    } else {
        $InstallDir = Join-Path $env:LOCALAPPDATA "srext"
    }
}

$gpuPrefKey = "HKCU:\Software\Microsoft\DirectX\UserGpuPreferences"
$d3dconfig  = "$env:SystemRoot\System32\d3dconfig.exe"
$hasD3DConfig = Test-Path $d3dconfig
if (Test-Path $gpuPrefKey) {
    Remove-ItemProperty -Path $gpuPrefKey -Name "SRExtConfig" -ErrorAction SilentlyContinue
    Write-Host "[Removed] HKCU\...\UserGpuPreferences\SRExtConfig"

    # Strip DXGIEffects=1028 from any per-game or global entries, and remove AutoSRLNL's per-game d3dconfig entries
    $props = (Get-ItemProperty -Path $gpuPrefKey -ErrorAction SilentlyContinue).PSObject.Properties
    foreach ($p in $props) {
        if ($p.Value -is [string] -and $p.Value -match "DXGIEffects=1028") {
            $cleaned = ($p.Value -replace "DXGIEffects=1028;?", "").Trim()
            if ($cleaned -eq "") {
                Remove-ItemProperty -Path $gpuPrefKey -Name $p.Name -ErrorAction SilentlyContinue
            } else {
                New-ItemProperty -Path $gpuPrefKey -Name $p.Name -PropertyType String -Value $cleaned -Force | Out-Null
            }
            if ($hasD3DConfig -and ($p.Name -match '\.exe$')) {
                & $d3dconfig apps --remove $p.Name 2>$null | Out-Null
            }
            Write-Host "[Cleaned] $($p.Name)"
        }
    }
}

[Environment]::SetEnvironmentVariable("SREXTPATH", $null, "User")
Write-Host "[Removed] User environment variable SREXTPATH"

if ($hasD3DConfig) {
    $sysSettingsExe = Join-Path $env:SystemRoot "ImmersiveControlPanel\SystemSettings.exe"
    & $d3dconfig apps --remove $sysSettingsExe 2>$null | Out-Null
    if ($ResetD3DConfig) {
        & $d3dconfig apps --clear | Out-Null
        Write-Host "[Cleared] d3dconfig app overrides"
    }
}

if (Test-Path $InstallDir) {
    Remove-Item -Path $InstallDir -Recurse -Force -ErrorAction SilentlyContinue
    Write-Host "[Removed] $InstallDir"
}

Write-Host "AutoSRLNL uninstalled cleanly." -ForegroundColor Green

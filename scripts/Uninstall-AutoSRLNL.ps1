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

function Remove-AutoSRBehaviors([string]$ExePath) {
    $targetLower = $ExePath.ToLowerInvariant()
    foreach ($base in @("HKCU:\Software\Microsoft\Direct3D", "HKCU:\Software\Microsoft\Direct3D\Direct3D12")) {
        if (-not (Test-Path $base)) { continue }
        Get-ChildItem $base -ErrorAction SilentlyContinue | Where-Object { $_.PSChildName -like "Application*" } | ForEach-Object {
            $props = Get-ItemProperty $_.PSPath -ErrorAction SilentlyContinue
            if ($props.Name -and ($props.Name.ToLowerInvariant() -eq $targetLower) -and $props.PSObject.Properties["D3DBehaviors"]) {
                $beh = [string]$props.D3DBehaviors
                $cleaned = $beh -replace 'PresentFx\.DeviceConfigOverride=0x04040404;?', ''
                $cleaned = $cleaned -replace 'AutoSR\.LoadFromPath=1;?', ''
                $cleaned = $cleaned -replace 'AutoSR\.AllowFallback=1;?', ''
                $cleaned = $cleaned -replace 'AutoSR\.DebugLog=1;?', ''
                $cleaned = $cleaned.Trim()
                if ($cleaned -eq "") {
                    Remove-ItemProperty -Path $_.PSPath -Name "D3DBehaviors" -ErrorAction SilentlyContinue
                } else {
                    New-ItemProperty -Path $_.PSPath -Name "D3DBehaviors" -PropertyType String -Value $cleaned -Force | Out-Null
                }
            }
        }
    }
}

$gpuPrefKey = "HKCU:\Software\Microsoft\DirectX\UserGpuPreferences"
$d3dconfig  = "$env:SystemRoot\System32\d3dconfig.exe"
$hasD3DConfig = Test-Path $d3dconfig
if (Test-Path $gpuPrefKey) {
    Remove-ItemProperty -Path $gpuPrefKey -Name "SRExtConfig" -ErrorAction SilentlyContinue
    Write-Host "[Removed] HKCU\...\UserGpuPreferences\SRExtConfig"

    # Strip DXGIEffects=1028 and AutoSRLNL's D3DBehaviors tokens (preserving any pre-existing d3dconfig settings)
    $props = (Get-ItemProperty -Path $gpuPrefKey -ErrorAction SilentlyContinue).PSObject.Properties
    foreach ($p in $props) {
        if ($p.Value -is [string] -and $p.Value -match "DXGIEffects=1028") {
            $cleaned = ($p.Value -replace "DXGIEffects=1028;?", "").Trim()
            if ($cleaned -eq "") {
                Remove-ItemProperty -Path $gpuPrefKey -Name $p.Name -ErrorAction SilentlyContinue
            } else {
                New-ItemProperty -Path $gpuPrefKey -Name $p.Name -PropertyType String -Value $cleaned -Force | Out-Null
            }
            if ($p.Name -match '\.exe$') {
                Remove-AutoSRBehaviors $p.Name
            }
            Write-Host "[Cleaned] $($p.Name)"
        }
    }
}

[Environment]::SetEnvironmentVariable("SREXTPATH", $null, "User")
Write-Host "[Removed] User environment variable SREXTPATH"

$sysSettingsExe = Join-Path $env:SystemRoot "ImmersiveControlPanel\SystemSettings.exe"
Remove-AutoSRBehaviors $sysSettingsExe
if ($hasD3DConfig -and $ResetD3DConfig) {
    & $d3dconfig apps --clear | Out-Null
    Write-Host "[Cleared] d3dconfig app overrides"
}

if (Test-Path $InstallDir) {
    Remove-Item -Path $InstallDir -Recurse -Force -ErrorAction SilentlyContinue
    Write-Host "[Removed] $InstallDir"
}

Write-Host "AutoSRLNL uninstalled cleanly." -ForegroundColor Green

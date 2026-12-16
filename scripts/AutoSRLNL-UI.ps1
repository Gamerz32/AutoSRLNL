<#
.SYNOPSIS
    Zero-dependency Windows Forms Manager GUI for AutoSRLNL (Windows 11 Auto SR on Intel Core Ultra Series 2 / Lunar Lake).
#>
[CmdletBinding()]
param()

$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

$ScriptDir    = $PSScriptRoot
$RepoRoot     = Split-Path -Parent $ScriptDir
$CheckPs1     = Join-Path $ScriptDir "Check-AutoSRLNL.ps1"
$InstallPs1   = Join-Path $ScriptDir "Install-AutoSRLNL.ps1"
$UpdatePs1    = Join-Path $ScriptDir "Update-AutoSRLNL.ps1"
$UninstallPs1 = Join-Path $ScriptDir "Uninstall-AutoSRLNL.ps1"

. (Join-Path $ScriptDir "Game-Discovery.ps1")

function Get-PersistedInstallDir {
    $srExtPath = [Environment]::GetEnvironmentVariable("SREXTPATH", "User")
    if (-not [string]::IsNullOrWhiteSpace($srExtPath)) {
        return $srExtPath.TrimEnd('\')
    }
    return ""
}

function Get-PersistedInstallDirArgs {
    $dir = Get-PersistedInstallDir
    if ($dir.Length -gt 0) {
        return @("-InstallDir", "`"$dir`"")
    }
    return @()
}

# Main Form
$form = New-Object System.Windows.Forms.Form
$form.Text = "AutoSRLNL — Automatic Super Resolution for Lunar Lake"
$form.Size = New-Object System.Drawing.Size(720, 706)
$form.StartPosition = "CenterScreen"
$form.FormBorderStyle = "FixedDialog"
$form.MaximizeBox = $false
$form.BackColor = [System.Drawing.Color]::FromArgb(245, 247, 250)
$form.Font = New-Object System.Drawing.Font("Segoe UI", 9.5)

$logoPath = Join-Path $RepoRoot "assets\logo.png"
if (Test-Path $logoPath) {
    try {
        $bmp = [System.Drawing.Bitmap]::FromFile($logoPath)
        $form.Icon = [System.Drawing.Icon]::FromHandle($bmp.GetHicon())
    } catch {}
}

$script:ActionButtons = @()
$script:ActiveProcess = $null
$script:ActiveProbe   = $null
$script:ActiveProbeTimer = $null
$script:SuppressItemCheck = $false
$script:DetectedGames = @()

$form.Add_FormClosing({
    if ($null -ne $script:ActiveProbeTimer) {
        try { $script:ActiveProbeTimer.Stop(); $script:ActiveProbeTimer.Dispose() } catch {}
        $script:ActiveProbeTimer = $null
    }
    if ($null -ne $script:ActiveProbe) {
        try { if (-not $script:ActiveProbe.HasExited) { $script:ActiveProbe.Kill() } } catch {}
        try { $script:ActiveProbe.Dispose() } catch {}
        $script:ActiveProbe = $null
    }
})

function Set-ActionsEnabled([bool]$Enabled) {
    foreach ($b in $script:ActionButtons) { $b.Enabled = $Enabled }
    $form.Cursor = if ($Enabled) { [System.Windows.Forms.Cursors]::Default } else { [System.Windows.Forms.Cursors]::AppStarting }
}

function Format-PsSingleQuote([string]$Value) {
    return "'" + ($Value -replace "'", "''") + "'"
}

function Start-ScriptCommandAsync([string]$ActionLabel, [string]$ScriptPath, [hashtable]$NamedParams, [string[]]$Switches = @()) {
    if ($null -ne $script:ActiveProcess -and -not $script:ActiveProcess.HasExited) {
        [System.Windows.Forms.MessageBox]::Show("Another operation is already running. Please wait for it to finish.", "AutoSRLNL", "OK", "Information") | Out-Null
        return
    }

    $parts = [System.Collections.Generic.List[string]]::new()
    [void]$parts.Add("& $(Format-PsSingleQuote $ScriptPath)")
    foreach ($kv in $NamedParams.GetEnumerator()) {
        if ($kv.Value -is [array]) {
            if ($kv.Value.Count -eq 0) { continue }
            $quoted = ($kv.Value | ForEach-Object { Format-PsSingleQuote ([string]$_) }) -join ","
            [void]$parts.Add("-$($kv.Key) @($quoted)")
        } elseif (-not [string]::IsNullOrWhiteSpace([string]$kv.Value)) {
            [void]$parts.Add("-$($kv.Key) $(Format-PsSingleQuote ([string]$kv.Value))")
        }
    }
    foreach ($sw in $Switches) { [void]$parts.Add("-$sw") }
    $cmdLine = ($parts -join " ")
    $encoded = [Convert]::ToBase64String([System.Text.Encoding]::Unicode.GetBytes($cmdLine))

    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = "powershell.exe"
    $psi.Arguments = "-NoProfile -ExecutionPolicy Bypass -EncodedCommand $encoded"
    $psi.WorkingDirectory = $RepoRoot
    $psi.UseShellExecute = $true

    $proc = New-Object System.Diagnostics.Process
    $proc.StartInfo = $psi
    $proc.EnableRaisingEvents = $true
    $proc.SynchronizingObject = $form

    $proc.add_Exited({
        param($sender, $e)
        $code = $sender.ExitCode
        $sender.Dispose()
        $script:ActiveProcess = $null
        Set-ActionsEnabled $true
        Refresh-Status
        if ($code -ne 0) {
            [System.Windows.Forms.MessageBox]::Show(
                "$ActionLabel failed (exit code $code).`n`nCommon cause: Microsoft Automatic Super Resolution is not installed yet from the Microsoft Store.`n`nRun Install.cmd or Status.cmd in a terminal to see the full error details.",
                "AutoSRLNL — Action Failed",
                "OK",
                "Error"
            ) | Out-Null
        }
    }.GetNewClosure())

    Set-ActionsEnabled $false
    try {
        [void]$proc.Start()
        $script:ActiveProcess = $proc
    } catch {
        $proc.Dispose()
        $script:ActiveProcess = $null
        Set-ActionsEnabled $true
        [System.Windows.Forms.MessageBox]::Show("Could not launch $ActionLabel`: $($_.Exception.Message)", "AutoSRLNL", "OK", "Error") | Out-Null
    }
}

# Header Banner
$header = New-Object System.Windows.Forms.Panel
$header.Dock = "Top"
$header.Height = 68
$header.BackColor = [System.Drawing.Color]::FromArgb(16, 24, 40)
$form.Controls.Add($header)

$lblTitle = New-Object System.Windows.Forms.Label
$lblTitle.Text = "AutoSRLNL"
$lblTitle.ForeColor = [System.Drawing.Color]::White
$lblTitle.Font = New-Object System.Drawing.Font("Segoe UI Semibold", 15)
$lblTitle.Location = New-Object System.Drawing.Point(18, 10)
$lblTitle.AutoSize = $true
$header.Controls.Add($lblTitle)

$lblSub = New-Object System.Windows.Forms.Label
$lblSub.Text = "Windows 11 Automatic Super Resolution for Intel Core Ultra Series 2 (Lunar Lake)"
$lblSub.ForeColor = [System.Drawing.Color]::FromArgb(180, 198, 224)
$lblSub.Font = New-Object System.Drawing.Font("Segoe UI", 9)
$lblSub.Location = New-Object System.Drawing.Point(20, 40)
$lblSub.AutoSize = $true
$header.Controls.Add($lblSub)

$btnVerifyNpu = New-Object System.Windows.Forms.Button
$btnVerifyNpu.Text = "Verify NPU"
$btnVerifyNpu.Size = New-Object System.Drawing.Size(96, 28)
$btnVerifyNpu.Location = New-Object System.Drawing.Point(510, 20)
$btnVerifyNpu.FlatStyle = "Flat"
$btnVerifyNpu.ForeColor = [System.Drawing.Color]::White
$btnVerifyNpu.BackColor = [System.Drawing.Color]::FromArgb(26, 127, 55)
$btnVerifyNpu.FlatAppearance.BorderSize = 0
$header.Controls.Add($btnVerifyNpu)

$btnRefresh = New-Object System.Windows.Forms.Button
$btnRefresh.Text = "Refresh"
$btnRefresh.Size = New-Object System.Drawing.Size(78, 28)
$btnRefresh.Location = New-Object System.Drawing.Point(614, 20)
$btnRefresh.FlatStyle = "Flat"
$btnRefresh.ForeColor = [System.Drawing.Color]::White
$btnRefresh.BackColor = [System.Drawing.Color]::FromArgb(40, 56, 84)
$btnRefresh.FlatAppearance.BorderSize = 0
$header.Controls.Add($btnRefresh)

# 1. System Status Group
$grpStatus = New-Object System.Windows.Forms.GroupBox
$grpStatus.Text = "System Status"
$grpStatus.Font = New-Object System.Drawing.Font("Segoe UI Semibold", 9.5)
$grpStatus.Location = New-Object System.Drawing.Point(16, 78)
$grpStatus.Size = New-Object System.Drawing.Size(674, 124)
$form.Controls.Add($grpStatus)

function New-StatusRow([int]$Y, [string]$LabelText) {
    $k = New-Object System.Windows.Forms.Label
    $k.Text = $LabelText
    $k.Font = New-Object System.Drawing.Font("Segoe UI", 9)
    $k.ForeColor = [System.Drawing.Color]::FromArgb(80, 90, 105)
    $k.Location = New-Object System.Drawing.Point(14, $Y)
    $k.Size = New-Object System.Drawing.Size(140, 20)
    $grpStatus.Controls.Add($k)

    $v = New-Object System.Windows.Forms.Label
    $v.Text = "Checking..."
    $v.Font = New-Object System.Drawing.Font("Segoe UI Semibold", 9)
    $v.Location = New-Object System.Drawing.Point(158, $Y)
    $v.Size = New-Object System.Drawing.Size(390, 20)
    $grpStatus.Controls.Add($v)
    return $v
}

$valNpu     = New-StatusRow 22 "Lunar Lake NPU:"
$valStore   = New-StatusRow 46 "Microsoft Auto SR:"
$valFeature = New-StatusRow 70 "Windows Feature:"
$valMode    = New-StatusRow 94 "Active Mode:"

$lnkStore = New-Object System.Windows.Forms.LinkLabel
$lnkStore.Text = "Get from Store"
$lnkStore.Location = New-Object System.Drawing.Point(562, 46)
$lnkStore.Size = New-Object System.Drawing.Size(98, 20)
$lnkStore.Visible = $false
$lnkStore.Add_LinkClicked({ Start-Process "https://apps.microsoft.com/detail/9pdjp3d6hqk2" })
$grpStatus.Controls.Add($lnkStore)

# 2. Upscaling Mode Group
$grpMode = New-Object System.Windows.Forms.GroupBox
$grpMode.Text = "Upscaling Mode"
$grpMode.Font = New-Object System.Drawing.Font("Segoe UI Semibold", 9.5)
$grpMode.Location = New-Object System.Drawing.Point(16, 210)
$grpMode.Size = New-Object System.Drawing.Size(674, 150)
$form.Controls.Add($grpMode)

$rbBalanced = New-Object System.Windows.Forms.RadioButton
$rbBalanced.Text = "Balanced (Default) — Best mix of sharper AI visuals and smooth gameplay (~42 FPS)"
$rbBalanced.Font = New-Object System.Drawing.Font("Segoe UI", 9)
$rbBalanced.Location = New-Object System.Drawing.Point(14, 24)
$rbBalanced.Size = New-Object System.Drawing.Size(644, 22)
$rbBalanced.Checked = $true
$grpMode.Controls.Add($rbBalanced)

$rbQuality = New-Object System.Windows.Forms.RadioButton
$rbQuality.Text = "Quality — Sharpest AI detail for story or slower-paced games (~37 FPS)"
$rbQuality.Font = New-Object System.Drawing.Font("Segoe UI", 9)
$rbQuality.Location = New-Object System.Drawing.Point(14, 48)
$rbQuality.Size = New-Object System.Drawing.Size(644, 22)
$grpMode.Controls.Add($rbQuality)

$rbPerf = New-Object System.Windows.Forms.RadioButton
$rbPerf.Text = "Performance — Maximum framerate & fastest response for 60-120 FPS games (~105 FPS)"
$rbPerf.Font = New-Object System.Drawing.Font("Segoe UI", 9)
$rbPerf.Location = New-Object System.Drawing.Point(14, 72)
$rbPerf.Size = New-Object System.Drawing.Size(644, 22)
$grpMode.Controls.Add($rbPerf)

$chkPrecompile = New-Object System.Windows.Forms.CheckBox
$chkPrecompile.Text = "Precompile models onto Lunar Lake NPU during install (avoids first-launch wait)"
$chkPrecompile.Font = New-Object System.Drawing.Font("Segoe UI", 8.5)
$chkPrecompile.ForeColor = [System.Drawing.Color]::FromArgb(70, 80, 95)
$chkPrecompile.Location = New-Object System.Drawing.Point(14, 96)
$chkPrecompile.Size = New-Object System.Drawing.Size(640, 22)
$grpMode.Controls.Add($chkPrecompile)

$chkWinSettings = New-Object System.Windows.Forms.CheckBox
$chkWinSettings.Text = "Enable Windows Settings Auto SR toggle (Not Recommended — enables global Auto SR; may affect anti-cheat games)"
$chkWinSettings.Font = New-Object System.Drawing.Font("Segoe UI", 8.5)
$chkWinSettings.ForeColor = [System.Drawing.Color]::FromArgb(165, 42, 42)
$chkWinSettings.Location = New-Object System.Drawing.Point(14, 120)
$chkWinSettings.Size = New-Object System.Drawing.Size(650, 22)
$grpMode.Controls.Add($chkWinSettings)

$script:SuppressWinSettingsPrompt = $false
$chkWinSettings.Add_CheckedChanged({
    if ($script:SuppressWinSettingsPrompt) { return }
    if ($chkWinSettings.Checked) {
        $warn = [System.Windows.Forms.MessageBox]::Show(
            "NOT RECOMMENDED:`n`nEnabling the Windows Settings Auto SR toggle adds a SystemSettings.exe DirectX override and turns on global Auto SR (DirectXUserGlobalSettings).`n`nThis can apply Auto SR globally to games outside the safe list, including multiplayer / anti-cheat titles.`n`nAre you sure you want to enable this?",
            "Experimental System Setting Warning",
            "YesNo",
            "Warning"
        )
        if ($warn -ne [System.Windows.Forms.DialogResult]::Yes) {
            $script:SuppressWinSettingsPrompt = $true
            $chkWinSettings.Checked = $false
            $script:SuppressWinSettingsPrompt = $false
        }
    }
})

# 3. Interactive Compatible Games Checklist
$grpGames = New-Object System.Windows.Forms.GroupBox
$grpGames.Text = "Compatible Games (Check to Enable Auto SR — Anti-Cheat Games Protected)"
$grpGames.Font = New-Object System.Drawing.Font("Segoe UI Semibold", 9.5)
$grpGames.Location = New-Object System.Drawing.Point(16, 368)
$grpGames.Size = New-Object System.Drawing.Size(674, 224)
$form.Controls.Add($grpGames)

$lvGames = New-Object System.Windows.Forms.ListView
$lvGames.View = [System.Windows.Forms.View]::Details
$lvGames.CheckBoxes = $true
$lvGames.FullRowSelect = $true
$lvGames.GridLines = $true
$lvGames.Font = New-Object System.Drawing.Font("Segoe UI", 8.8)
$lvGames.Location = New-Object System.Drawing.Point(14, 24)
$lvGames.Size = New-Object System.Drawing.Size(514, 186)
[void]$lvGames.Columns.Add("Game", 175)
[void]$lvGames.Columns.Add("Status", 130)
[void]$lvGames.Columns.Add("Executable Path", 205)
$grpGames.Controls.Add($lvGames)

$btnApplyGames = New-Object System.Windows.Forms.Button
$btnApplyGames.Text = "Apply Checkboxes"
$btnApplyGames.Font = New-Object System.Drawing.Font("Segoe UI Semibold", 8.8)
$btnApplyGames.Location = New-Object System.Drawing.Point(536, 24)
$btnApplyGames.Size = New-Object System.Drawing.Size(126, 34)
$grpGames.Controls.Add($btnApplyGames)

$btnAddGame = New-Object System.Windows.Forms.Button
$btnAddGame.Text = "Add Game (.exe)..."
$btnAddGame.Font = New-Object System.Drawing.Font("Segoe UI", 8.8)
$btnAddGame.Location = New-Object System.Drawing.Point(536, 66)
$btnAddGame.Size = New-Object System.Drawing.Size(126, 34)
$grpGames.Controls.Add($btnAddGame)

$btnRemoveGame = New-Object System.Windows.Forms.Button
$btnRemoveGame.Text = "Remove Selected"
$btnRemoveGame.Font = New-Object System.Drawing.Font("Segoe UI", 8.8)
$btnRemoveGame.Location = New-Object System.Drawing.Point(536, 108)
$btnRemoveGame.Size = New-Object System.Drawing.Size(126, 34)
$grpGames.Controls.Add($btnRemoveGame)

$btnDiag = New-Object System.Windows.Forms.Button
$btnDiag.Text = "Copy Diagnostics"
$btnDiag.Font = New-Object System.Drawing.Font("Segoe UI", 8.8)
$btnDiag.Location = New-Object System.Drawing.Point(536, 150)
$btnDiag.Size = New-Object System.Drawing.Size(126, 34)
$grpGames.Controls.Add($btnDiag)

# Prevent accidental checking of anti-cheat protected games
$lvGames.Add_ItemCheck({
    param($sender, $e)
    if ($script:SuppressItemCheck) { return }
    $item = $lvGames.Items[$e.Index]
    $gameObj = $item.Tag
    if ($gameObj -and $gameObj.AntiCheatHit -and $e.NewValue -eq [System.Windows.Forms.CheckState]::Checked) {
        $e.NewValue = [System.Windows.Forms.CheckState]::Unchecked
        [System.Windows.Forms.MessageBox]::Show(
            "'$($gameObj.Name)' contains anti-cheat files ($($gameObj.AntiCheatHit)) and is blocked to keep your account safe.",
            "Anti-Cheat Protection",
            "OK",
            "Warning"
        ) | Out-Null
    }
})

# 4. Bottom Action Buttons
$btnInstall = New-Object System.Windows.Forms.Button
$btnInstall.Text = "Install / Apply & Auto-Detect Games"
$btnInstall.Font = New-Object System.Drawing.Font("Segoe UI Semibold", 9.5)
$btnInstall.BackColor = [System.Drawing.Color]::FromArgb(0, 120, 212)
$btnInstall.ForeColor = [System.Drawing.Color]::White
$btnInstall.FlatStyle = "Flat"
$btnInstall.FlatAppearance.BorderSize = 0
$btnInstall.Location = New-Object System.Drawing.Point(16, 606)
$btnInstall.Size = New-Object System.Drawing.Size(300, 38)
$form.Controls.Add($btnInstall)

$btnUpdate = New-Object System.Windows.Forms.Button
$btnUpdate.Text = "Update Runtime"
$btnUpdate.Font = New-Object System.Drawing.Font("Segoe UI", 9.5)
$btnUpdate.Location = New-Object System.Drawing.Point(328, 606)
$btnUpdate.Size = New-Object System.Drawing.Size(172, 38)
$form.Controls.Add($btnUpdate)

$btnUninstall = New-Object System.Windows.Forms.Button
$btnUninstall.Text = "Uninstall"
$btnUninstall.Font = New-Object System.Drawing.Font("Segoe UI", 9.5)
$btnUninstall.ForeColor = [System.Drawing.Color]::FromArgb(180, 35, 24)
$btnUninstall.Location = New-Object System.Drawing.Point(512, 606)
$btnUninstall.Size = New-Object System.Drawing.Size(178, 38)
$form.Controls.Add($btnUninstall)

function Get-SelectedPreset {
    if ($rbQuality.Checked) { return "XLSR" }
    if ($rbPerf.Checked)    { return "Sharpen3x3" }
    return "QuickSRNetSmall"
}

function Refresh-Status {
    $s = & $CheckPs1 -AsObject

    $valNpu.Text = $s.NpuLabel
    $valNpu.ForeColor = if ($s.NpuDetected) { [System.Drawing.Color]::ForestGreen } else { [System.Drawing.Color]::DarkOrange }

    if ($s.StoreInstalled) {
        $valStore.Text = "Installed (v$($s.StoreVersion))"
        $valStore.ForeColor = [System.Drawing.Color]::ForestGreen
        $lnkStore.Visible = $false
    } else {
        $valStore.Text = "Not installed (required)"
        $valStore.ForeColor = [System.Drawing.Color]::Firebrick
        $lnkStore.Visible = $true
    }

    $valFeature.Text = "Feature 60066416: $($s.Feature60066416)"
    $valFeature.ForeColor = switch ($s.Feature60066416) {
        "Enabled"        { [System.Drawing.Color]::ForestGreen }
        "Pending Reboot" { [System.Drawing.Color]::DarkOrange }
        default          { [System.Drawing.Color]::Firebrick }
    }

    $valMode.Text = "$($s.ModeFriendly) — $($s.ModelCount) model(s) staged"
    $valMode.ForeColor = if ($s.DllSignatureOk -and $s.SrExtConfigOk) { [System.Drawing.Color]::FromArgb(20, 40, 80) } else { [System.Drawing.Color]::DimGray }

    switch ($s.ModelPreset) {
        "XLSR"            { $rbQuality.Checked = $true }
        "Sharpen3x3"      { $rbPerf.Checked = $true }
        "QuickSRNetSmall" { $rbBalanced.Checked = $true }
    }

    $script:SuppressWinSettingsPrompt = $true
    $chkWinSettings.Checked = [bool]$s.GlobalAutoSR
    $script:SuppressWinSettingsPrompt = $false

    # Populate interactive game checklist
    $script:SuppressItemCheck = $true
    try {
        $lvGames.BeginUpdate()
        $lvGames.Items.Clear()
        $script:DetectedGames = @(Get-DetectedCompatibleGames $RepoRoot)
        foreach ($g in $script:DetectedGames) {
            $statusText = if ($g.AntiCheatHit) {
                "Skipped (Anti-Cheat)"
            } elseif ($g.Enabled) {
                "Enabled"
            } else {
                "Available"
            }
            $lvi = New-Object System.Windows.Forms.ListViewItem($g.Name)
            [void]$lvi.SubItems.Add($statusText)
            [void]$lvi.SubItems.Add($g.Path)
            $lvi.Checked = ($g.Enabled -and -not $g.AntiCheatHit)
            $lvi.Tag = $g
            if ($g.AntiCheatHit) {
                $lvi.ForeColor = [System.Drawing.Color]::DarkGray
            } elseif ($g.Enabled) {
                $lvi.ForeColor = [System.Drawing.Color]::FromArgb(15, 110, 45)
            }
            [void]$lvGames.Items.Add($lvi)
        }
        $lvGames.EndUpdate()
    } finally {
        $script:SuppressItemCheck = $false
    }
}

$script:ActionButtons = @($btnInstall, $btnUpdate, $btnUninstall, $btnAddGame, $btnRemoveGame, $btnApplyGames, $btnRefresh, $btnVerifyNpu)

$btnRefresh.Add_Click({ Refresh-Status })

$btnVerifyNpu.Add_Click({
    $probe = @(
        (Join-Path $RepoRoot "bin\probe_srext.exe"),
        (Join-Path $RepoRoot "build\probe_srext.exe")
    ) | Where-Object { Test-Path $_ } | Select-Object -First 1

    $stageDir = Get-PersistedInstallDir
    if (-not $stageDir) { $stageDir = Join-Path $env:LOCALAPPDATA "srext" }
    $srDll = Join-Path $stageDir "SuperResExt.dll"

    if (-not $probe) {
        [System.Windows.Forms.MessageBox]::Show("probe_srext.exe not found in bin\. Download the official release ZIP or run Build-Package.ps1.", "Verify NPU", "OK", "Warning") | Out-Null
        return
    }
    if (-not (Test-Path $srDll)) {
        [System.Windows.Forms.MessageBox]::Show("AutoSRLNL is not staged yet ($srDll missing).`n`nClick 'Install / Apply' first, then click Verify NPU.", "Verify NPU", "OK", "Information") | Out-Null
        return
    }

    Set-ActionsEnabled $false
    try {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = $probe
        $psi.Arguments = "`"$srDll`""
        $psi.UseShellExecute = $false
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $psi.CreateNoWindow = $true

        $p = New-Object System.Diagnostics.Process
        $p.StartInfo = $psi
        $p.EnableRaisingEvents = $true
        $p.SynchronizingObject = $form

        $probeState = [pscustomobject]@{ Done = $false; OutTask = $null; ErrTask = $null }
        $timer = New-Object System.Windows.Forms.Timer
        $timer.Interval = 15000

        $timer.Add_Tick({
            if ($probeState.Done) { return }
            $probeState.Done = $true
            $timer.Stop()
            $timer.Dispose()
            $script:ActiveProbeTimer = $null
            try { if (-not $p.HasExited) { $p.Kill() } } catch {}
            try { $p.Dispose() } catch {}
            $script:ActiveProbe = $null
            Set-ActionsEnabled $true
            [System.Windows.Forms.MessageBox]::Show(
                "NPU verification timed out after 15 seconds while initializing SuperResExt.dll.`n`nMake sure your Intel NPU driver is up to date and try again.",
                "Verify NPU — Timed Out",
                "OK",
                "Warning"
            ) | Out-Null
        }.GetNewClosure())

        # Subscribe to Exited BEFORE starting the process to avoid missing fast exits
        $p.add_Exited({
            param($sender, $e)
            if ($probeState.Done) { return }
            $probeState.Done = $true
            $timer.Stop()
            $timer.Dispose()
            $script:ActiveProbeTimer = $null
            $script:ActiveProbe = $null
            $code = $sender.ExitCode
            $out = if ($probeState.OutTask -and $probeState.OutTask.Wait(2000)) { $probeState.OutTask.Result } else { "" }
            $err = if ($probeState.ErrTask -and $probeState.ErrTask.Wait(2000)) { $probeState.ErrTask.Result } else { "" }
            $sender.Dispose()
            Set-ActionsEnabled $true

            $tableOk = ($out -match 'DSRExGetVersionedFunctionTable\(v2\)\s+hr=0x00000000')
            $varOk   = ($out -match 'GetNumVariants\(\)\s*=\s*([1-9]\d*)')
            if ($code -eq 0 -and $tableOk -and $varOk) {
                [System.Windows.Forms.MessageBox]::Show(
                    "Intel Lunar Lake NPU 4000 verified and ready!`n`nSuperResExt.dll initialized cleanly on your NPU ($($Matches[1]) model variant(s) loaded).`n`nDetails:`n$($out.Trim())",
                    "Verify NPU — Success",
                    "OK",
                    "Information"
                ) | Out-Null
            } else {
                [System.Windows.Forms.MessageBox]::Show(
                    "NPU verification failed (exit code $code).`n`nMake sure AutoSRLNL is installed (SRExtConfig set) and your Intel NPU driver is up to date.`n`nOutput:`n$($out.Trim())`n$($err.Trim())",
                    "Verify NPU — Check Required",
                    "OK",
                    "Warning"
                ) | Out-Null
            }
        }.GetNewClosure())

        $script:ActiveProbe = $p
        $script:ActiveProbeTimer = $timer
        $timer.Start()
        [void]$p.Start()
        $probeState.OutTask = $p.StandardOutput.ReadToEndAsync()
        $probeState.ErrTask = $p.StandardError.ReadToEndAsync()
    } catch {
        Set-ActionsEnabled $true
        [System.Windows.Forms.MessageBox]::Show("Failed to run NPU probe: $($_.Exception.Message)", "Verify NPU", "OK", "Error") | Out-Null
    }
})

$btnApplyGames.Add_Click({
    $toAdd = @()
    $toRemove = @()
    foreach ($item in $lvGames.Items) {
        $g = $item.Tag
        if (-not $g -or $g.AntiCheatHit) { continue }
        if ($item.Checked -and -not $g.Enabled) { $toAdd += $g.Path }
        elseif (-not $item.Checked -and $g.Enabled) { $toRemove += $g.Path }
    }
    if ($toAdd.Count -eq 0 -and $toRemove.Count -eq 0) {
        [System.Windows.Forms.MessageBox]::Show("No game checkbox changes to apply.", "AutoSRLNL", "OK", "Information") | Out-Null
        return
    }
    $p = @{ ModelPreset = (Get-SelectedPreset); InstallDir = (Get-PersistedInstallDir) }
    if ($toAdd.Count -gt 0)    { $p.AddGame = $toAdd }
    if ($toRemove.Count -gt 0) { $p.RemoveGame = $toRemove }
    Start-ScriptCommandAsync "Apply Game Changes" $InstallPs1 $p @("NoAutoDetectGames", "SkipViVeTool")
})

$btnInstall.Add_Click({
    $p = @{ ModelPreset = (Get-SelectedPreset); InstallDir = (Get-PersistedInstallDir) }
    $sw = [System.Collections.Generic.List[string]]::new()
    if ($chkPrecompile.Checked) { [void]$sw.Add("PrecompileNPU") }
    if ($chkWinSettings.Checked) {
        [void]$sw.Add("EnableWindowsSettingsToggle")
    } else {
        [void]$sw.Add("DisableWindowsSettingsToggle")
    }
    Start-ScriptCommandAsync "Install / Apply" $InstallPs1 $p $sw.ToArray()
})

$btnUpdate.Add_Click({
    $p = @{ ModelPreset = (Get-SelectedPreset); InstallDir = (Get-PersistedInstallDir) }
    $sw = if ($chkPrecompile.Checked) { @("PrecompileNPU") } else { @() }
    Start-ScriptCommandAsync "Update Runtime" $UpdatePs1 $p $sw
})

$btnAddGame.Add_Click({
    $dlg = New-Object System.Windows.Forms.OpenFileDialog
    $dlg.Title = "Select a Game Executable (.exe)"
    $dlg.Filter = "Game Executables (*.exe)|*.exe"
    if ($dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
        $p = @{ ModelPreset = (Get-SelectedPreset); InstallDir = (Get-PersistedInstallDir); AddGame = @($dlg.FileName) }
        Start-ScriptCommandAsync "Add Game" $InstallPs1 $p @("NoAutoDetectGames", "SkipViVeTool")
    }
})

$btnRemoveGame.Add_Click({
    if ($lvGames.SelectedItems.Count -eq 0) {
        [System.Windows.Forms.MessageBox]::Show("Select a game row from the list first.", "AutoSRLNL", "OK", "Information") | Out-Null
        return
    }
    $g = $lvGames.SelectedItems[0].Tag
    $p = @{ InstallDir = (Get-PersistedInstallDir); RemoveGame = @($g.Path) }
    Start-ScriptCommandAsync "Remove Game" $InstallPs1 $p @("NoAutoDetectGames", "SkipViVeTool")
})

$btnDiag.Add_Click({
    $s = & $CheckPs1 -AsObject
    $lines = @(
        "=== AutoSRLNL Diagnostics ===",
        "Windows          : $($s.WindowsVersion)",
        "Lunar Lake NPU   : $($s.NpuLabel)",
        "Auto SR Store App: $(if ($s.StoreInstalled) { "Installed (v$($s.StoreVersion))" } else { 'Not installed' })",
        "SREXTPATH        : $($s.SrExtPath)",
        "Runtime DLL Sig  : $(if ($s.DllSignatureOk) { 'Valid (Microsoft Signed)' } else { 'Missing/Not Staged' })",
        "Active Mode      : $($s.ModeFriendly)",
        "Staged Models    : $($s.ModelCount) model(s) ($($s.NpuCacheFiles) cached NPU file(s))",
        "SRExtConfig      : $($s.SrExtConfig) (OK=$($s.SrExtConfigOk))",
        "Anti-Cheat Guard : $(if (-not $s.GlobalAutoSR) { 'Safe (Per-game only)' } else { 'WARNING: Global DXGIEffects set' })",
        "Feature 60066416 : $($s.Feature60066416)",
        "Enabled Games ($($s.EnabledGames.Count)):"
    )
    foreach ($g in $s.EnabledGames) { $lines += "  - $g" }
    [System.Windows.Forms.Clipboard]::SetText(($lines -join "`r`n"))
    [System.Windows.Forms.MessageBox]::Show("Diagnostics report copied to clipboard!`n`nYou can paste it directly into a GitHub Issue if you need help.", "AutoSRLNL Diagnostics", "OK", "Information") | Out-Null
})

$btnUninstall.Add_Click({
    $confirm = [System.Windows.Forms.MessageBox]::Show(
        "This will remove AutoSRLNL settings, per-game Auto SR entries, and staged runtime files (your other Direct3D settings will not be touched). Continue?",
        "Uninstall AutoSRLNL",
        "YesNo",
        "Warning"
    )
    if ($confirm -eq [System.Windows.Forms.DialogResult]::Yes) {
        Start-ScriptCommandAsync "Uninstall" $UninstallPs1 @{ InstallDir = (Get-PersistedInstallDir) }
    }
})

Refresh-Status
[void]$form.ShowDialog()

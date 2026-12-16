<#
.SYNOPSIS
    Zero-dependency Windows Forms GUI for AutoSRLNL (Windows 11 Auto SR on Intel Core Ultra Series 2 / Lunar Lake).
#>
[CmdletBinding()]
param()

$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

$ScriptDir = $PSScriptRoot
$RepoRoot  = Split-Path -Parent $ScriptDir
$CheckPs1  = Join-Path $ScriptDir "Check-AutoSRLNL.ps1"
$InstallPs1 = Join-Path $ScriptDir "Install-AutoSRLNL.ps1"
$UpdatePs1  = Join-Path $ScriptDir "Update-AutoSRLNL.ps1"
$UninstallPs1 = Join-Path $ScriptDir "Uninstall-AutoSRLNL.ps1"

function Invoke-ScriptInConsole([string]$ScriptPath, [string[]]$ExtraArgs) {
    $argList = @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "`"$ScriptPath`"") + $ExtraArgs
    $proc = Start-Process -FilePath "powershell.exe" -ArgumentList $argList -WorkingDirectory $RepoRoot -Wait -PassThru
    return $proc.ExitCode
}

# Main Form
$form = New-Object System.Windows.Forms.Form
$form.Text = "AutoSRLNL — Automatic Super Resolution for Lunar Lake"
$form.Size = New-Object System.Drawing.Size(660, 620)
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

$btnRefresh = New-Object System.Windows.Forms.Button
$btnRefresh.Text = "Refresh"
$btnRefresh.Size = New-Object System.Drawing.Size(80, 28)
$btnRefresh.Location = New-Object System.Drawing.Point(552, 20)
$btnRefresh.FlatStyle = "Flat"
$btnRefresh.ForeColor = [System.Drawing.Color]::White
$btnRefresh.BackColor = [System.Drawing.Color]::FromArgb(40, 56, 84)
$btnRefresh.FlatAppearance.BorderSize = 0
$header.Controls.Add($btnRefresh)

# 1. System Status Group
$grpStatus = New-Object System.Windows.Forms.GroupBox
$grpStatus.Text = "System Status"
$grpStatus.Font = New-Object System.Drawing.Font("Segoe UI Semibold", 9.5)
$grpStatus.Location = New-Object System.Drawing.Point(16, 80)
$grpStatus.Size = New-Object System.Drawing.Size(614, 128)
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
    $v.Size = New-Object System.Drawing.Size(350, 20)
    $grpStatus.Controls.Add($v)
    return $v
}

$valNpu     = New-StatusRow 24 "Lunar Lake NPU:"
$valStore   = New-StatusRow 48 "Microsoft Auto SR:"
$valFeature = New-StatusRow 72 "Windows Feature:"
$valMode    = New-StatusRow 96 "Active Mode:"

$lnkStore = New-Object System.Windows.Forms.LinkLabel
$lnkStore.Text = "Get from Store"
$lnkStore.Location = New-Object System.Drawing.Point(512, 48)
$lnkStore.Size = New-Object System.Drawing.Size(94, 20)
$lnkStore.Visible = $false
$lnkStore.Add_LinkClicked({
    Start-Process "https://apps.microsoft.com/detail/9pdjp3d6hqk2"
})
$grpStatus.Controls.Add($lnkStore)

# 2. Upscaling Mode Group
$grpMode = New-Object System.Windows.Forms.GroupBox
$grpMode.Text = "Upscaling Mode"
$grpMode.Font = New-Object System.Drawing.Font("Segoe UI Semibold", 9.5)
$grpMode.Location = New-Object System.Drawing.Point(16, 218)
$grpMode.Size = New-Object System.Drawing.Size(614, 128)
$form.Controls.Add($grpMode)

$rbBalanced = New-Object System.Windows.Forms.RadioButton
$rbBalanced.Text = "Balanced (Default) — Best mix of sharper AI visuals and smooth gameplay (~42 FPS)"
$rbBalanced.Font = New-Object System.Drawing.Font("Segoe UI", 9)
$rbBalanced.Location = New-Object System.Drawing.Point(14, 24)
$rbBalanced.Size = New-Object System.Drawing.Size(586, 22)
$rbBalanced.Checked = $true
$grpMode.Controls.Add($rbBalanced)

$rbQuality = New-Object System.Windows.Forms.RadioButton
$rbQuality.Text = "Quality — Sharpest AI detail for story or slower-paced games (~37 FPS)"
$rbQuality.Font = New-Object System.Drawing.Font("Segoe UI", 9)
$rbQuality.Location = New-Object System.Drawing.Point(14, 48)
$rbQuality.Size = New-Object System.Drawing.Size(586, 22)
$grpMode.Controls.Add($rbQuality)

$rbPerf = New-Object System.Windows.Forms.RadioButton
$rbPerf.Text = "Performance — Maximum framerate & fastest response for 60-120 FPS games (~105 FPS)"
$rbPerf.Font = New-Object System.Drawing.Font("Segoe UI", 9)
$rbPerf.Location = New-Object System.Drawing.Point(14, 72)
$rbPerf.Size = New-Object System.Drawing.Size(586, 22)
$grpMode.Controls.Add($rbPerf)

$chkPrecompile = New-Object System.Windows.Forms.CheckBox
$chkPrecompile.Text = "Precompile models onto Lunar Lake NPU during install (avoids first-launch wait)"
$chkPrecompile.Font = New-Object System.Drawing.Font("Segoe UI", 8.5)
$chkPrecompile.ForeColor = [System.Drawing.Color]::FromArgb(70, 80, 95)
$chkPrecompile.Location = New-Object System.Drawing.Point(14, 98)
$chkPrecompile.Size = New-Object System.Drawing.Size(580, 22)
$grpMode.Controls.Add($chkPrecompile)

# 3. Enabled Games Group
$grpGames = New-Object System.Windows.Forms.GroupBox
$grpGames.Text = "Enabled Auto SR Games (Per-Game Anti-Cheat Safe Mode)"
$grpGames.Font = New-Object System.Drawing.Font("Segoe UI Semibold", 9.5)
$grpGames.Location = New-Object System.Drawing.Point(16, 356)
$grpGames.Size = New-Object System.Drawing.Size(614, 152)
$form.Controls.Add($grpGames)

$lstGames = New-Object System.Windows.Forms.ListBox
$lstGames.Font = New-Object System.Drawing.Font("Segoe UI", 9)
$lstGames.Location = New-Object System.Drawing.Point(14, 24)
$lstGames.Size = New-Object System.Drawing.Size(454, 114)
$lstGames.HorizontalScrollbar = $true
$grpGames.Controls.Add($lstGames)

$btnAddGame = New-Object System.Windows.Forms.Button
$btnAddGame.Text = "Add Game (.exe)..."
$btnAddGame.Font = New-Object System.Drawing.Font("Segoe UI", 9)
$btnAddGame.Location = New-Object System.Drawing.Point(478, 24)
$btnAddGame.Size = New-Object System.Drawing.Size(124, 32)
$grpGames.Controls.Add($btnAddGame)

$btnRemoveGame = New-Object System.Windows.Forms.Button
$btnRemoveGame.Text = "Remove Selected"
$btnRemoveGame.Font = New-Object System.Drawing.Font("Segoe UI", 9)
$btnRemoveGame.Location = New-Object System.Drawing.Point(478, 64)
$btnRemoveGame.Size = New-Object System.Drawing.Size(124, 32)
$grpGames.Controls.Add($btnRemoveGame)

$btnDiag = New-Object System.Windows.Forms.Button
$btnDiag.Text = "Copy Diagnostics"
$btnDiag.Font = New-Object System.Drawing.Font("Segoe UI", 9)
$btnDiag.Location = New-Object System.Drawing.Point(478, 104)
$btnDiag.Size = New-Object System.Drawing.Size(124, 32)
$grpGames.Controls.Add($btnDiag)

# 4. Bottom Action Buttons
$btnInstall = New-Object System.Windows.Forms.Button
$btnInstall.Text = "Install / Apply & Auto-Detect Games"
$btnInstall.Font = New-Object System.Drawing.Font("Segoe UI Semibold", 9.5)
$btnInstall.BackColor = [System.Drawing.Color]::FromArgb(0, 120, 212)
$btnInstall.ForeColor = [System.Drawing.Color]::White
$btnInstall.FlatStyle = "Flat"
$btnInstall.FlatAppearance.BorderSize = 0
$btnInstall.Location = New-Object System.Drawing.Point(16, 522)
$btnInstall.Size = New-Object System.Drawing.Size(270, 38)
$form.Controls.Add($btnInstall)

$btnUpdate = New-Object System.Windows.Forms.Button
$btnUpdate.Text = "Update Runtime"
$btnUpdate.Font = New-Object System.Drawing.Font("Segoe UI", 9.5)
$btnUpdate.Location = New-Object System.Drawing.Point(298, 522)
$btnUpdate.Size = New-Object System.Drawing.Size(154, 38)
$form.Controls.Add($btnUpdate)

$btnUninstall = New-Object System.Windows.Forms.Button
$btnUninstall.Text = "Uninstall"
$btnUninstall.Font = New-Object System.Drawing.Font("Segoe UI", 9.5)
$btnUninstall.ForeColor = [System.Drawing.Color]::FromArgb(180, 35, 24)
$btnUninstall.Location = New-Object System.Drawing.Point(464, 522)
$btnUninstall.Size = New-Object System.Drawing.Size(166, 38)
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
        "XLSR"       { $rbQuality.Checked = $true }
        "Sharpen3x3" { $rbPerf.Checked = $true }
        "QuickSRNetSmall" { $rbBalanced.Checked = $true }
    }

    $lstGames.Items.Clear()
    foreach ($g in $s.EnabledGames) {
        [void]$lstGames.Items.Add($g)
    }
}

$btnRefresh.Add_Click({ Refresh-Status })

$btnInstall.Add_Click({
    $preset = Get-SelectedPreset
    $args = @("-ModelPreset", $preset)
    if ($chkPrecompile.Checked) { $args += "-PrecompileNPU" }
    $form.Cursor = [System.Windows.Forms.Cursors]::WaitCursor
    try {
        Invoke-ScriptInConsole $InstallPs1 $args | Out-Null
    } finally {
        $form.Cursor = [System.Windows.Forms.Cursors]::Default
        Refresh-Status
    }
})

$btnUpdate.Add_Click({
    $preset = Get-SelectedPreset
    $args = @("-ModelPreset", $preset)
    if ($chkPrecompile.Checked) { $args += "-PrecompileNPU" }
    $form.Cursor = [System.Windows.Forms.Cursors]::WaitCursor
    try {
        Invoke-ScriptInConsole $UpdatePs1 $args | Out-Null
    } finally {
        $form.Cursor = [System.Windows.Forms.Cursors]::Default
        Refresh-Status
    }
})

$btnAddGame.Add_Click({
    $dlg = New-Object System.Windows.Forms.OpenFileDialog
    $dlg.Title = "Select a Game Executable (.exe)"
    $dlg.Filter = "Game Executables (*.exe)|*.exe"
    if ($dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
        $exe = $dlg.FileName
        $preset = Get-SelectedPreset
        Invoke-ScriptInConsole $InstallPs1 @("-ModelPreset", $preset, "-NoAutoDetectGames", "-SkipViVeTool", "-AddGame", "`"$exe`"") | Out-Null
        Refresh-Status
    }
})

$btnRemoveGame.Add_Click({
    $sel = $lstGames.SelectedItem
    if (-not $sel) {
        [System.Windows.Forms.MessageBox]::Show("Select a game from the list first.", "AutoSRLNL", "OK", "Information") | Out-Null
        return
    }
    Invoke-ScriptInConsole $InstallPs1 @("-NoAutoDetectGames", "-SkipViVeTool", "-RemoveGame", "`"$sel`"") | Out-Null
    Refresh-Status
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
        "This will remove AutoSRLNL settings, per-game Auto SR entries, and staged runtime files. Continue?",
        "Uninstall AutoSRLNL",
        "YesNo",
        "Warning"
    )
    if ($confirm -eq [System.Windows.Forms.DialogResult]::Yes) {
        Invoke-ScriptInConsole $UninstallPs1 @("-ResetD3DConfig") | Out-Null
        Refresh-Status
    }
})

Refresh-Status
[void]$form.ShowDialog()

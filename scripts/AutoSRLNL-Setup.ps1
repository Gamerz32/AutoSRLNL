<#
.SYNOPSIS
    Guided 4-step GUI Setup Wizard for AutoSRLNL (Windows 11 Auto SR on Intel Core Ultra Series 2 / Lunar Lake).
#>
[CmdletBinding()]
param()

$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

$ScriptDir  = $PSScriptRoot
$RepoRoot   = Split-Path -Parent $ScriptDir
$CheckPs1   = Join-Path $ScriptDir "Check-AutoSRLNL.ps1"
$InstallPs1 = Join-Path $ScriptDir "Install-AutoSRLNL.ps1"
$UiPs1      = Join-Path $ScriptDir "AutoSRLNL-UI.ps1"

. (Join-Path $ScriptDir "Game-Discovery.ps1")

function Format-PsSingleQuote([string]$Value) {
    return "'" + ($Value -replace "'", "''") + "'"
}

# Wizard Window
$form = New-Object System.Windows.Forms.Form
$form.Text = "AutoSRLNL Setup Wizard"
$form.Size = New-Object System.Drawing.Size(640, 490)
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

# Header
$header = New-Object System.Windows.Forms.Panel
$header.Dock = "Top"
$header.Height = 68
$header.BackColor = [System.Drawing.Color]::FromArgb(16, 24, 40)
$form.Controls.Add($header)

$lblStepTitle = New-Object System.Windows.Forms.Label
$lblStepTitle.Text = "Welcome to AutoSRLNL Setup"
$lblStepTitle.ForeColor = [System.Drawing.Color]::White
$lblStepTitle.Font = New-Object System.Drawing.Font("Segoe UI Semibold", 13.5)
$lblStepTitle.Location = New-Object System.Drawing.Point(18, 10)
$lblStepTitle.AutoSize = $true
$header.Controls.Add($lblStepTitle)

$lblStepSub = New-Object System.Windows.Forms.Label
$lblStepSub.Text = "Step 1 of 4 — System Check"
$lblStepSub.ForeColor = [System.Drawing.Color]::FromArgb(180, 198, 224)
$lblStepSub.Font = New-Object System.Drawing.Font("Segoe UI", 9)
$lblStepSub.Location = New-Object System.Drawing.Point(20, 40)
$lblStepSub.AutoSize = $true
$header.Controls.Add($lblStepSub)

# Footer navigation bar
$footer = New-Object System.Windows.Forms.Panel
$footer.Dock = "Bottom"
$footer.Height = 56
$footer.BackColor = [System.Drawing.Color]::White
$form.Controls.Add($footer)

$btnBack = New-Object System.Windows.Forms.Button
$btnBack.Text = "< Back"
$btnBack.Size = New-Object System.Drawing.Size(96, 32)
$btnBack.Location = New-Object System.Drawing.Point(312, 12)
$footer.Controls.Add($btnBack)

$btnNext = New-Object System.Windows.Forms.Button
$btnNext.Text = "Next >"
$btnNext.Font = New-Object System.Drawing.Font("Segoe UI Semibold", 9.5)
$btnNext.BackColor = [System.Drawing.Color]::FromArgb(0, 120, 212)
$btnNext.ForeColor = [System.Drawing.Color]::White
$btnNext.FlatStyle = "Flat"
$btnNext.FlatAppearance.BorderSize = 0
$btnNext.Size = New-Object System.Drawing.Size(112, 32)
$btnNext.Location = New-Object System.Drawing.Point(416, 12)
$footer.Controls.Add($btnNext)

$btnCancel = New-Object System.Windows.Forms.Button
$btnCancel.Text = "Cancel"
$btnCancel.Size = New-Object System.Drawing.Size(84, 32)
$btnCancel.Location = New-Object System.Drawing.Point(534, 12)
$btnCancel.Add_Click({ $form.Close() })
$footer.Controls.Add($btnCancel)

# Step container
function New-StepPanel {
    $p = New-Object System.Windows.Forms.Panel
    $p.Location = New-Object System.Drawing.Point(0, 68)
    $p.Size = New-Object System.Drawing.Size(624, 328)
    $p.Visible = $false
    $form.Controls.Add($p)
    return $p
}

$p1 = New-StepPanel
$p2 = New-StepPanel
$p3 = New-StepPanel
$p4 = New-StepPanel

# --- STEP 1: System Check ---
$lblWelcome = New-Object System.Windows.Forms.Label
$lblWelcome.Text = "This wizard will set up Windows 11 Automatic Super Resolution (Auto SR) on your Intel Core Ultra Series 2 (Lunar Lake) laptop using Microsoft's official signed runtime."
$lblWelcome.Location = New-Object System.Drawing.Point(20, 16)
$lblWelcome.Size = New-Object System.Drawing.Size(584, 44)
$p1.Controls.Add($lblWelcome)

$grpCheck = New-Object System.Windows.Forms.GroupBox
$grpCheck.Text = "System Requirements"
$grpCheck.Font = New-Object System.Drawing.Font("Segoe UI Semibold", 9.5)
$grpCheck.Location = New-Object System.Drawing.Point(20, 68)
$grpCheck.Size = New-Object System.Drawing.Size(584, 164)
$p1.Controls.Add($grpCheck)

$chkNpuLbl   = New-Object System.Windows.Forms.Label; $chkNpuLbl.Location   = "16,28"; $chkNpuLbl.Size   = "550,24"; $grpCheck.Controls.Add($chkNpuLbl)
$chkStoreLbl = New-Object System.Windows.Forms.Label; $chkStoreLbl.Location = "16,60"; $chkStoreLbl.Size = "550,24"; $grpCheck.Controls.Add($chkStoreLbl)
$chkFeatLbl  = New-Object System.Windows.Forms.Label; $chkFeatLbl.Location  = "16,92"; $chkFeatLbl.Size  = "550,24"; $grpCheck.Controls.Add($chkFeatLbl)
$chkDispLbl  = New-Object System.Windows.Forms.Label; $chkDispLbl.Location  = "16,124"; $chkDispLbl.Size = "550,24"; $grpCheck.Controls.Add($chkDispLbl)

$btnGetStore = New-Object System.Windows.Forms.Button
$btnGetStore.Text = "Open Microsoft Store (Install Auto SR)"
$btnGetStore.BackColor = [System.Drawing.Color]::FromArgb(0, 120, 212)
$btnGetStore.ForeColor = [System.Drawing.Color]::White
$btnGetStore.FlatStyle = "Flat"
$btnGetStore.FlatAppearance.BorderSize = 0
$btnGetStore.Location = New-Object System.Drawing.Point(20, 246)
$btnGetStore.Size = New-Object System.Drawing.Size(264, 34)
$btnGetStore.Add_Click({ Start-Process "https://apps.microsoft.com/detail/9pdjp3d6hqk2" })
$p1.Controls.Add($btnGetStore)

$btnRecheck = New-Object System.Windows.Forms.Button
$btnRecheck.Text = "Re-Check System"
$btnRecheck.Location = New-Object System.Drawing.Point(296, 246)
$btnRecheck.Size = New-Object System.Drawing.Size(140, 34)
$p1.Controls.Add($btnRecheck)

# --- STEP 2: Choose Mode ---
$lblModeIntro = New-Object System.Windows.Forms.Label
$lblModeIntro.Text = "Choose your default upscaling mode (you can change this anytime later in AutoSRLNL-UI):"
$lblModeIntro.Location = New-Object System.Drawing.Point(20, 18)
$lblModeIntro.Size = New-Object System.Drawing.Size(584, 24)
$p2.Controls.Add($lblModeIntro)

$wRbBal = New-Object System.Windows.Forms.RadioButton
$wRbBal.Text = "Balanced (Recommended) — Best mix of sharper AI visuals and smooth gameplay (~42 FPS)"
$wRbBal.Location = New-Object System.Drawing.Point(24, 58)
$wRbBal.Size = New-Object System.Drawing.Size(576, 32)
$wRbBal.Checked = $true
$p2.Controls.Add($wRbBal)

$wRbQual = New-Object System.Windows.Forms.RadioButton
$wRbQual.Text = "Quality — Maximum sharpness and AI detail for story / slower-paced games (~37 FPS)"
$wRbQual.Location = New-Object System.Drawing.Point(24, 102)
$wRbQual.Size = New-Object System.Drawing.Size(576, 32)
$p2.Controls.Add($wRbQual)

$wRbPerf = New-Object System.Windows.Forms.RadioButton
$wRbPerf.Text = "Performance — Maximum framerate & fastest response for 60-120 FPS games (~105 FPS)"
$wRbPerf.Location = New-Object System.Drawing.Point(24, 146)
$wRbPerf.Size = New-Object System.Drawing.Size(576, 32)
$p2.Controls.Add($wRbPerf)

$wChkPrecompile = New-Object System.Windows.Forms.CheckBox
$wChkPrecompile.Text = "Precompile AI models onto my NPU right away (takes ~1 minute now, skips first-launch delay)"
$wChkPrecompile.Location = New-Object System.Drawing.Point(24, 200)
$wChkPrecompile.Size = New-Object System.Drawing.Size(576, 26)
$p2.Controls.Add($wChkPrecompile)

$wChkWinSettings = New-Object System.Windows.Forms.CheckBox
$wChkWinSettings.Text = "Enable Windows Settings Auto SR toggle (Not Recommended — global Auto SR, may affect anti-cheat)"
$wChkWinSettings.ForeColor = [System.Drawing.Color]::FromArgb(165, 42, 42)
$wChkWinSettings.Location = New-Object System.Drawing.Point(24, 234)
$wChkWinSettings.Size = New-Object System.Drawing.Size(576, 28)
$p2.Controls.Add($wChkWinSettings)

$script:WizSuppressWinSettings = $false
$wChkWinSettings.Add_CheckedChanged({
    if ($script:WizSuppressWinSettings) { return }
    if ($wChkWinSettings.Checked) {
        $warn = [System.Windows.Forms.MessageBox]::Show(
            "NOT RECOMMENDED:`n`nThis adds a SystemSettings.exe DirectX override and enables global Auto SR so the toggle can appear in Windows Settings.`n`nBecause Auto SR is then enabled globally, it may affect multiplayer / anti-cheat games. Continue?",
            "Experimental System Setting Warning",
            "YesNo",
            "Warning"
        )
        if ($warn -ne [System.Windows.Forms.DialogResult]::Yes) {
            $script:WizSuppressWinSettings = $true
            $wChkWinSettings.Checked = $false
            $script:WizSuppressWinSettings = $false
        }
    }
})

# --- STEP 3: Select Games ---
$lblGamesIntro = New-Object System.Windows.Forms.Label
$lblGamesIntro.Text = "Detected compatible games (Steam, Epic, Xbox Game Pass, Ubisoft, GOG). Anti-cheat games are automatically protected:"
$lblGamesIntro.Location = New-Object System.Drawing.Point(20, 12)
$lblGamesIntro.Size = New-Object System.Drawing.Size(584, 34)
$p3.Controls.Add($lblGamesIntro)

$wLvGames = New-Object System.Windows.Forms.ListView
$wLvGames.View = [System.Windows.Forms.View]::Details
$wLvGames.CheckBoxes = $true
$wLvGames.FullRowSelect = $true
$wLvGames.GridLines = $true
$wLvGames.Location = New-Object System.Drawing.Point(20, 52)
$wLvGames.Size = New-Object System.Drawing.Size(584, 214)
[void]$wLvGames.Columns.Add("Game", 200)
[void]$wLvGames.Columns.Add("Status", 130)
[void]$wLvGames.Columns.Add("Path", 248)
$p3.Controls.Add($wLvGames)

$wBtnBrowse = New-Object System.Windows.Forms.Button
$wBtnBrowse.Text = "Browse to Add Another Game (.exe)..."
$wBtnBrowse.Location = New-Object System.Drawing.Point(20, 276)
$wBtnBrowse.Size = New-Object System.Drawing.Size(260, 32)
$p3.Controls.Add($wBtnBrowse)

$script:WizSuppressCheck = $false
$wLvGames.Add_ItemCheck({
    param($sender, $e)
    if ($script:WizSuppressCheck) { return }
    $g = $wLvGames.Items[$e.Index].Tag
    if ($g -and $g.AntiCheatHit -and $e.NewValue -eq [System.Windows.Forms.CheckState]::Checked) {
        $e.NewValue = [System.Windows.Forms.CheckState]::Unchecked
        [System.Windows.Forms.MessageBox]::Show("'$($g.Name)' contains anti-cheat files ($($g.AntiCheatHit)) and is skipped for safety.", "Anti-Cheat Protection", "OK", "Warning") | Out-Null
    }
})

$wBtnBrowse.Add_Click({
    $dlg = New-Object System.Windows.Forms.OpenFileDialog
    $dlg.Title = "Select a Game Executable (.exe)"
    $dlg.Filter = "Game Executables (*.exe)|*.exe"
    if ($dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
        $exe = $dlg.FileName
        $ac = Test-GameHasAntiCheat $exe
        $name = [System.IO.Path]::GetFileNameWithoutExtension($exe)
        $obj = [pscustomobject]@{ Name = $name; Path = $exe; Enabled = $false; AntiCheatHit = $ac }
        $script:WizSuppressCheck = $true
        $lvi = New-Object System.Windows.Forms.ListViewItem($name)
        [void]$lvi.SubItems.Add($(if ($ac) { "Skipped (Anti-Cheat)" } else { "Custom" }))
        [void]$lvi.SubItems.Add($exe)
        $lvi.Checked = (-not [bool]$ac)
        $lvi.Tag = $obj
        if ($ac) { $lvi.ForeColor = [System.Drawing.Color]::DarkGray }
        [void]$wLvGames.Items.Add($lvi)
        $script:WizSuppressCheck = $false
    }
})

# --- STEP 4: Summary & Install ---
$lblSummary = New-Object System.Windows.Forms.Label
$lblSummary.Location = New-Object System.Drawing.Point(20, 20)
$lblSummary.Size = New-Object System.Drawing.Size(584, 220)
$lblSummary.Font = New-Object System.Drawing.Font("Segoe UI", 9.5)
$p4.Controls.Add($lblSummary)

$btnLaunchManager = New-Object System.Windows.Forms.Button
$btnLaunchManager.Text = "Open AutoSRLNL Manager"
$btnLaunchManager.Location = New-Object System.Drawing.Point(20, 256)
$btnLaunchManager.Size = New-Object System.Drawing.Size(210, 34)
$btnLaunchManager.Visible = $false
$btnLaunchManager.Add_Click({
    Start-Process -FilePath "powershell.exe" -ArgumentList "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$UiPs1`"" -WorkingDirectory $RepoRoot
    $form.Close()
})
$p4.Controls.Add($btnLaunchManager)

$script:Step = 1
$script:StoreReady = $false
$script:GamesScanned = $false
$script:InstallDone = $false

function Run-SystemCheck {
    $s = & $CheckPs1 -AsObject
    $script:StoreReady = $s.StoreInstalled

    $chkNpuLbl.Text = "Lunar Lake NPU: $($s.NpuLabel)"
    $chkNpuLbl.ForeColor = if ($s.NpuDetected) { [System.Drawing.Color]::ForestGreen } else { [System.Drawing.Color]::DarkOrange }

    if ($s.StoreInstalled) {
        $chkStoreLbl.Text = "Microsoft Auto SR Store App: Installed (v$($s.StoreVersion))"
        $chkStoreLbl.ForeColor = [System.Drawing.Color]::ForestGreen
        $btnGetStore.Visible = $false
    } else {
        $chkStoreLbl.Text = "Microsoft Auto SR Store App: NOT INSTALLED — Click below to install from Store"
        $chkStoreLbl.ForeColor = [System.Drawing.Color]::Firebrick
        $btnGetStore.Visible = $true
    }

    $chkFeatLbl.Text = "Windows Feature 60066416: $($s.Feature60066416)"
    $chkFeatLbl.ForeColor = if ($s.Feature60066416 -eq "Enabled") { [System.Drawing.Color]::ForestGreen } else { [System.Drawing.Color]::DarkOrange }

    $screens = ([System.Windows.Forms.Screen]::AllScreens | ForEach-Object { "$($_.Bounds.Width)x$($_.Bounds.Height)" }) -join ", "
    $chkDispLbl.Text = "Detected Display(s): $screens (matching NPU models will be generated)"
    $chkDispLbl.ForeColor = [System.Drawing.Color]::FromArgb(40, 60, 90)
}

function Populate-WizardGames {
    if ($script:GamesScanned) { return }
    $script:WizSuppressCheck = $true
    try {
        $wLvGames.BeginUpdate()
        $wLvGames.Items.Clear()
        foreach ($g in (Get-DetectedCompatibleGames $RepoRoot)) {
            $status = if ($g.AntiCheatHit) { "Skipped (Anti-Cheat)" } elseif ($g.Enabled) { "Enabled" } else { "Safe to Enable" }
            $lvi = New-Object System.Windows.Forms.ListViewItem($g.Name)
            [void]$lvi.SubItems.Add($status)
            [void]$lvi.SubItems.Add($g.Path)
            $lvi.Checked = (-not [bool]$g.AntiCheatHit)
            $lvi.Tag = $g
            if ($g.AntiCheatHit) { $lvi.ForeColor = [System.Drawing.Color]::DarkGray }
            [void]$wLvGames.Items.Add($lvi)
        }
        $wLvGames.EndUpdate()
        $script:GamesScanned = $true
    } finally {
        $script:WizSuppressCheck = $false
    }
}

function Get-WizardPreset {
    if ($wRbQual.Checked) { return "XLSR" }
    if ($wRbPerf.Checked) { return "Sharpen3x3" }
    return "QuickSRNetSmall"
}

function Get-WizardSelectedGames {
    $sel = @()
    foreach ($it in $wLvGames.Items) {
        $g = $it.Tag
        if ($it.Checked -and $g -and -not $g.AntiCheatHit) { $sel += $g.Path }
    }
    return $sel
}

function Show-Step([int]$Num) {
    $script:Step = $Num
    $p1.Visible = ($Num -eq 1)
    $p2.Visible = ($Num -eq 2)
    $p3.Visible = ($Num -eq 3)
    $p4.Visible = ($Num -eq 4)
    $btnBack.Enabled = ($Num -gt 1 -and -not $script:InstallDone)

    switch ($Num) {
        1 {
            $lblStepTitle.Text = "Welcome to AutoSRLNL Setup"
            $lblStepSub.Text   = "Step 1 of 4 — System Check"
            $btnNext.Text      = "Next >"
            Run-SystemCheck
        }
        2 {
            $lblStepTitle.Text = "Choose Upscaling Mode"
            $lblStepSub.Text   = "Step 2 of 4 — Balanced, Quality, or Performance"
            $btnNext.Text      = "Next >"
        }
        3 {
            $lblStepTitle.Text = "Select Compatible Games"
            $lblStepSub.Text   = "Step 3 of 4 — Anti-Cheat Safe Per-Game Selection"
            $btnNext.Text      = "Next >"
            Populate-WizardGames
        }
        4 {
            $lblStepTitle.Text = "Ready to Install"
            $lblStepSub.Text   = "Step 4 of 4 — Review & Install"
            $btnNext.Text      = if ($script:InstallDone) { "Finish" } else { "Install Now" }
            $preset = Get-WizardPreset
            $games  = Get-WizardSelectedGames
            $lblSummary.Text = @"
Ready to configure AutoSRLNL on your Lunar Lake PC:

  • Upscaling Mode : $preset
  • Precompile NPU : $(if ($wChkPrecompile.Checked) { 'Yes (skips first-launch wait)' } else { 'No (compiles on first game launch)' })
  • Selected Games : $($games.Count) safe game(s)
  • Anti-Cheat Mode: $(if ($wChkWinSettings.Checked) { 'WARNING: Global Windows Settings toggle enabled (Not Recommended)' } else { 'Strict per-game opt-in only (non-listed games stay untouched)' })
  • Display Models : 1080p, 1200p, 1440p, 1600p, 2.8K OLED + your connected monitor(s)

Click 'Install Now' to stage Microsoft's signed Auto SR runtime and apply your settings.
"@
        }
    }
}

$btnRecheck.Add_Click({ Run-SystemCheck })
$btnBack.Add_Click({ if ($script:Step -gt 1) { Show-Step ($script:Step - 1) } })

$btnNext.Add_Click({
    if ($script:Step -eq 1) {
        if (-not $script:StoreReady) {
            $res = [System.Windows.Forms.MessageBox]::Show(
                "Microsoft Automatic Super Resolution does not appear to be installed yet.`n`nInstall it from the Microsoft Store first for setup to succeed. Continue anyway?",
                "Microsoft Auto SR Not Detected",
                "YesNo",
                "Warning"
            )
            if ($res -ne [System.Windows.Forms.DialogResult]::Yes) { return }
        }
        Show-Step 2
        return
    }
    if ($script:Step -lt 4) {
        Show-Step ($script:Step + 1)
        return
    }
    if ($script:InstallDone) {
        $form.Close()
        return
    }

    # Execute installation asynchronously
    $preset = Get-WizardPreset
    $games  = Get-WizardSelectedGames
    $parts  = [System.Collections.Generic.List[string]]::new()
    [void]$parts.Add("& $(Format-PsSingleQuote $InstallPs1)")
    [void]$parts.Add("-ModelPreset $(Format-PsSingleQuote $preset)")
    [void]$parts.Add("-NoAutoDetectGames")
    if ($games.Count -gt 0) {
        $quoted = ($games | ForEach-Object { Format-PsSingleQuote $_ }) -join ","
        [void]$parts.Add("-AddGame @($quoted)")
    }
    if ($wChkPrecompile.Checked) { [void]$parts.Add("-PrecompileNPU") }
    if ($wChkWinSettings.Checked) { [void]$parts.Add("-EnableWindowsSettingsToggle") }
    $srExt = [Environment]::GetEnvironmentVariable("SREXTPATH", "User")
    if (-not [string]::IsNullOrWhiteSpace($srExt)) {
        [void]$parts.Add("-InstallDir $(Format-PsSingleQuote $srExt.TrimEnd('\'))")
    }
    $encoded = [Convert]::ToBase64String([System.Text.Encoding]::Unicode.GetBytes($parts -join " "))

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
        $btnNext.Enabled = $true
        $btnCancel.Enabled = $true
        $form.Cursor = [System.Windows.Forms.Cursors]::Default
        if ($code -eq 0) {
            $script:InstallDone = $true
            $lblStepTitle.Text = "Installation Complete!"
            $lblStepSub.Text   = "AutoSRLNL is ready on your Lunar Lake PC"
            $lblSummary.Text   = "AutoSRLNL has been installed and configured!`r`n`r`n• If you enabled Windows Feature 60066416 during setup, please reboot your PC once.`r`n• You can change modes, toggle games, or verify your NPU anytime using AutoSRLNL-UI.cmd."
            $btnNext.Text = "Finish"
            $btnBack.Enabled = $false
            $btnLaunchManager.Visible = $true
        } else {
            $btnBack.Enabled = $true
            [System.Windows.Forms.MessageBox]::Show(
                "Setup exited with code $code.`n`nMake sure Microsoft Automatic Super Resolution is installed from the Microsoft Store, or run Install.cmd to inspect the full log.",
                "Setup Failed",
                "OK",
                "Error"
            ) | Out-Null
        }
    })

    $btnNext.Enabled = $false
    $btnBack.Enabled = $false
    $btnCancel.Enabled = $false
    $form.Cursor = [System.Windows.Forms.Cursors]::AppStarting
    [void]$proc.Start()
})

Show-Step 1
[void]$form.ShowDialog()

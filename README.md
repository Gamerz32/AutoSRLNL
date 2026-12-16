<div align="center">
  <img src="assets/logo.png" alt="AutoSRLNL Logo" width="128" height="128" />
  <h1>AutoSRLNL</h1>
  <p><strong>Windows 11 Automatic Super Resolution (Auto SR) for Intel Core Ultra Series 2 ("Lunar Lake (LNL)")</strong></p>

  <p>
    <a href="https://github.com/Gamerz32/AutoSRLNL/releases/latest">
      <img src="https://img.shields.io/github/v/release/Gamerz32/AutoSRLNL?style=for-the-badge&logo=github&label=Latest%20Release&color=0078D4" alt="Latest Release" />
    </a>
    <a href="https://github.com/Gamerz32/AutoSRLNL/releases">
      <img src="https://img.shields.io/github/downloads/Gamerz32/AutoSRLNL/total?style=for-the-badge&color=2EA44F" alt="Total Downloads" />
    </a>
    <img src="https://img.shields.io/badge/Windows%2011-24H2%2B-0078D4?style=for-the-badge&logo=windows11&logoColor=white" alt="Windows 11" />
    <img src="https://img.shields.io/badge/Intel%20Core%20Ultra-Series%202%20(200V)-0071C5?style=for-the-badge&logo=intel&logoColor=white" alt="Intel Core Ultra Series 2" />
  </p>

  <p>
    <a href="#-installation"><strong>Installation</strong></a> •
    <a href="#-features"><strong>Features</strong></a> •
    <a href="#-choosing-a-mode"><strong>Modes</strong></a> •
    <a href="#-frequently-asked-questions"><strong>FAQ</strong></a> •
    <a href="#-updating--uninstalling"><strong>Uninstall</strong></a>
  </p>
</div>

---

## ✨ What is AutoSRLNL?

**Automatic Super Resolution (Auto SR)** is Windows 11's built-in AI upscaler that uses your laptop's **NPU** to make lower-resolution games look sharper and run smoother—without using extra GPU power.

Normally, Microsoft only unlocks Auto SR on Snapdragon X, AMD Ryzen AI, and Intel Core Ultra Series 3 PCs. **AutoSRLNL** unlocks Windows 11's official Auto SR feature on **Intel Core Ultra Series 2 (Lunar Lake / 200V)** laptops, running directly on your built-in **Intel AI Boost NPU**.

> [!NOTE]
> **Requirements:** A Windows 11 PC with an **Intel Core Ultra Series 2 (200V / Lunar Lake)** processor and up-to-date Intel NPU & Graphics drivers.

---

## 🚀 Features

- **🖱️ Guided GUI Setup & Manager:** Double-click **`Setup.cmd`** for a step-by-step installation wizard, **`AutoSRLNL-UI.cmd`** to manage games/modes & verify your NPU, or **`Install.cmd`** for instant 1-click setup.
- **🖥️ Auto-Adapts to Your Display:** Preconfigured for **1080p**, **1200p**, **1440p**, **1600p**, and **2.8K OLED (`2880×1800`)**, plus automatically generates models for your connected monitor resolution (ultrawide, 4K, 3:2, etc.).
- **🎮 Automatic Game Detection:** Automatically reads Microsoft's official Windows 11 Auto SR game list (which stays up to date via Windows Update) and finds your installed Steam, Epic Games, **Xbox Game Pass**, Ubisoft, and GOG games—with interactive checkboxes in the GUI.
- **🛡️ Anti-Cheat Safe by Default:** Only enables Auto SR on specific compatible games—never globally—and automatically skips games with Easy Anti-Cheat, BattlEye, Vanguard, EA Anti-Cheat, and other anti-cheat systems.
- **⚡ 3 Modes to Match Your Game:** Choose between **Balanced** (default), **Quality**, and **Performance**—or switch on the fly inside Xbox Game Bar (`Win + G`).
- **🔒 100% Official Microsoft Runtime:** Never patches or modifies Microsoft DLLs. Everything runs using Microsoft's own signed Auto SR files.
- **🔄 Easy Updates & Clean Uninstall:** Includes double-click `Update.cmd` and `Uninstall.cmd` scripts to keep things current or revert every change cleanly.

---

## 📥 Installation

<div align="center">
  <a href="https://apps.microsoft.com/detail/9pdjp3d6hqk2">
    <img src="https://img.shields.io/badge/1.%20Get%20Auto%20SR%20from%20Microsoft%20Store-0078D4?style=for-the-badge&logo=microsoftstore&logoColor=white" alt="Get Auto SR from Microsoft Store" />
  </a>
  &nbsp;
  <a href="https://github.com/Gamerz32/AutoSRLNL/releases/latest">
    <img src="https://img.shields.io/badge/2.%20Download%20AutoSRLNL%20from%20Releases-2EA44F?style=for-the-badge&logo=github&logoColor=white" alt="Download AutoSRLNL from GitHub Releases" />
  </a>
</div>

<br />

1. **Install Microsoft Auto SR:**
   Open the [**Microsoft Store — Automatic Super Resolution**](https://apps.microsoft.com/detail/9pdjp3d6hqk2) page and install it.

2. **Run AutoSRLNL:**
   Go to the [**Releases**](https://github.com/Gamerz32/AutoSRLNL/releases/latest) page, download and extract **`AutoSRLNL-v*-win64.zip`**, then double-click **`Setup.cmd`** (guided setup wizard), **`AutoSRLNL-UI.cmd`** (manager dashboard), or **`Install.cmd`** (1-click CLI).
   - Pick **Balanced** (default), **Quality**, or **Performance** mode.
   - Review and check/uncheck your detected games—anti-cheat titles are automatically protected.

3. **One-Time Windows Feature Check:**
   The installer automatically checks if Windows already allows Auto SR to load Lunar Lake models.
   - If it's **already enabled**, you're ready to play right away!
   - If it's **not enabled yet**, the installer will ask if you'd like it to download ViVeTool and enable it for you, followed by a quick PC restart.

> [!TIP]
> The very first time you launch a game with Auto SR, it may take ~10–20 seconds while your NPU compiles and caches the AI model. Every launch after that is instant!

---

## 🎛️ Choosing a Mode

When you run **`Install.cmd`**, it automatically sets up **Balanced** mode for you—you don't need to pick anything unless you want to try another mode.

| Mode | Speed on Lunar Lake NPU | Best For |
| :--- | :---: | :--- |
| **⚖️ Balanced** *(Default)* | ~42 FPS | Best mix of sharper AI visuals and smooth gameplay for most games |
| **💎 Quality** | ~37 FPS | Maximum image sharpness and fine detail (great for story or slower-paced games) |
| **⚡ Performance** | ~105 FPS | Highest framerate and fastest response (great for 60–120 FPS games) |

> [!TIP]
> **Switch modes in-game:** Press **`Win + G`** to open Xbox Game Bar and toggle Auto SR between **Quality** (your chosen AI upscaler) and **Performance** (ultra-fast mode) at any time.

To change your default mode later, open **`AutoSRLNL-UI.cmd`** and pick a mode—or run one of these in PowerShell:

```powershell
# Balanced (Default)
.\scripts\Install-AutoSRLNL.ps1 -ModelPreset QuickSRNetSmall

# Quality
.\scripts\Install-AutoSRLNL.ps1 -ModelPreset XLSR

# Performance
.\scripts\Install-AutoSRLNL.ps1 -ModelPreset Sharpen3x3
```

---

## ❓ Frequently Asked Questions

<details>
<summary><strong>🛡️ Will this get me banned in multiplayer / anti-cheat games?</strong></summary>

No. By default, AutoSRLNL **never** turns on Auto SR globally across all games (unless you explicitly opt into the experimental Windows Settings toggle). It only enables Auto SR for individual compatible games, and it automatically scans each game folder (including nested Unreal Engine folders) for common anti-cheat files (Easy Anti-Cheat, BattlEye, Vanguard, EA Anti-Cheat, ACE, etc.) and skips them. Untouched games run 100% normally as if AutoSRLNL wasn't installed.

</details>

<details>
<summary><strong>🎮 Do I need to manually add my games?</strong></summary>

No! During installation, AutoSRLNL reads Microsoft's official Auto SR compatibility list built right into Windows 11 (which Windows Update keeps fresh automatically) and detects matching games you already have installed from Steam, Epic Games, **Xbox Game Pass**, Ubisoft, or GOG.

</details>

<details>
<summary><strong>➕ How do I manually add or remove a specific game?</strong></summary>

Open **`AutoSRLNL-UI.cmd`** to check/uncheck detected games or click **Add Game (.exe)...**, or run these commands in PowerShell:

```powershell
# Add a game
.\scripts\Install-AutoSRLNL.ps1 -AddGame "D:\Games\MyGame\MyGame.exe"

# Remove a game
.\scripts\Install-AutoSRLNL.ps1 -RemoveGame "D:\Games\MyGame\MyGame.exe"
```

</details>

<details>
<summary><strong>🔄 What happens when Microsoft updates Auto SR?</strong></summary>

Just update **Automatic Super Resolution** from the [**Microsoft Store**](https://apps.microsoft.com/detail/9pdjp3d6hqk2) and double-click **`Update.cmd`**. If Microsoft ever adds official Lunar Lake models in a future update, `Update.cmd` will automatically use them!

</details>

<details>
<summary><strong>💻 What does the installer change on my PC?</strong></summary>

Only user-level settings—no system files are modified:
- Copies the official Auto SR runtime and Lunar Lake AI models into `%LOCALAPPDATA%\srext` (or `C:\srext` if your username path is very long).
- Sets the `SREXTPATH` user environment variable and per-game DirectX preferences in your user registry (`HKCU`).
- Optionally enables Windows feature ID `60066416` via ViVeTool if not already active on your Windows build.

Everything is cleanly reverted by running **`Uninstall.cmd`**.

</details>

---

## 🔄 Updating & Uninstalling

- **To Check Status / Troubleshoot:** Double-click **`Status.cmd`** (or click **Verify NPU** / **Copy Diagnostics** inside `AutoSRLNL-UI.cmd`) to verify your NPU, Auto SR version, active mode, feature `60066416` status, and enabled games.
- **To Update:** Double-click **`Update.cmd`** whenever Microsoft releases a new Auto SR package or you want to refresh your setup.
- **To Uninstall:** Double-click **`Uninstall.cmd`** (or click **Uninstall** in `AutoSRLNL-UI.cmd`) to cleanly remove all AutoSRLNL settings, environment variables, and staged files without touching your other Direct3D settings.

---

## 🛠️ For Advanced Users & Developers

<details>
<summary><strong>Show CLI options & build-from-source instructions</strong></summary>

### Extra Installer Flags
```powershell
# Precompile AI models onto the NPU right away (skips first-launch compile wait)
.\scripts\Install-AutoSRLNL.ps1 -PrecompileNPU

# Merge an additional remote compatible-games.json list on top of Windows' DirectXApps.sdb
.\scripts\Install-AutoSRLNL.ps1 -GamesListUrl "https://raw.githubusercontent.com/Gamerz32/AutoSRLNL/main/config/compatible-games.json"

# Skip automatic game library scanning
.\scripts\Install-AutoSRLNL.ps1 -NoAutoDetectGames

# Experimental (Not Recommended): enable the global Windows Settings Auto SR toggle
.\scripts\Install-AutoSRLNL.ps1 -EnableWindowsSettingsToggle

# Update from a local .msixbundle / .msix file
.\scripts\Update-AutoSRLNL.ps1 -MsixPath "C:\Path\To\Microsoft.AutoSuperResolution.msixbundle" -PrecompileNPU
```

### Building the Portable Package from Source
Requires Visual Studio with C++ Desktop Build Tools (`vcvars64.bat`). Microsoft's proprietary DLLs are never bundled in the ZIP—the installer pulls them from each target PC's installed Auto SR package.

```powershell
.\scripts\Build-Package.ps1 -Version 1.2.2
```

Outputs `dist\AutoSRLNL-v1.2.2-win64.zip`.

</details>

# AutoSRLNL

**Windows 11 Automatic Super Resolution (Auto SR) enabler, updater, and portable packager for Intel Core Ultra Series 2 ("Lunar Lake", NPU 4000 / `DEV_643E`).**

## Highlights
- **Zero binary patching:** Uses Microsoft's unmodified, Microsoft-signed `SuperResExt.dll` and OpenVINO NPU runtime via `SRExtConfig` (`bTreatUnknownAsLnlptl` + `.onnx` loading).
- **Anti-cheat safe by default:** Strict **per-game opt-in only** (never modifies global `DXGIEffects`), plus an automatic anti-cheat detector that skips games containing Easy Anti-Cheat, BattlEye, Vanguard, EA Anti-Cheat, etc.
- **Automatic compatible-game detection (powered by Windows Update):** Reads Microsoft's official Auto SR compatibility database directly from `C:\Windows\AppPatch\DirectXApps.sdb` (automatically updated by Windows Update), scans Steam, Epic Games, Ubisoft, GOG, and DirectX preferences, and enables safe compatible games—while still supporting manual `-AddGame` / `-RemoveGame`.
- **1-click install & update:** Automatically uses a bundled Microsoft Auto SR `.msixbundle`/`.msix` from `package\` (or falls back to an existing `WindowsApps` installation), stages cleanly into `%LOCALAPPDATA%\srext`, and includes double-click `Install.cmd`, `Update.cmd`, and `Uninstall.cmd` launchers.

---

## Quick Start (Any Lunar Lake PC)

1. From the **Releases** page, download and double-click **`Microsoft.AutoSuperResolution*.msix` / `.msixbundle`** to install it with Windows 11's built-in **App Installer**.
2. Download and extract **`AutoSRLNL-v1.0.0-win64.zip`**.
3. Double-click **`Install.cmd`** (or run `.\scripts\Install-AutoSRLNL.ps1`).
   - Syncs the installed Microsoft-signed Auto SR runtime + Lunar Lake `.onnx` models into `%LOCALAPPDATA%\srext`.
   - Scans your installed games against Microsoft's built-in `DirectXApps.sdb` Auto SR list (plus `config\compatible-games.json`) and enables only safe, non-anti-cheat titles.
3. On Windows 11 builds where `AutoSR.LoadFromPath` is gated by Velocity, enable feature ID `60066416` with ViVeTool (Administrator) and reboot:
   ```cmd
   vivetool /enable /id:60066416
   ```

### Useful Options
```powershell
# Switch between Balanced (default), Quality, and Performance modes
.\scripts\Install-AutoSRLNL.ps1 -ModelPreset QuickSRNetSmall   # Balanced
.\scripts\Install-AutoSRLNL.ps1 -ModelPreset XLSR              # Quality
.\scripts\Install-AutoSRLNL.ps1 -ModelPreset Sharpen3x3        # Performance

# Optional: merge an extra remote compatible-games.json URL on top of Windows' DirectXApps.sdb
.\scripts\Install-AutoSRLNL.ps1 -GamesListUrl "https://raw.githubusercontent.com/Gamerz32/AutoSRLNL/main/config/compatible-games.json"

# Manually add or remove a specific game
.\scripts\Install-AutoSRLNL.ps1 -AddGame "D:\Games\MyGame\game.exe"
.\scripts\Install-AutoSRLNL.ps1 -RemoveGame "D:\Games\MyGame\game.exe"

# Precompile models onto Lunar Lake NPU 4000 right away (avoids first-launch compile delay)
.\scripts\Install-AutoSRLNL.ps1 -PrecompileNPU
```

---

## Updating When Microsoft Releases a New Auto SR Package

Double-click **`Update.cmd`** or run:
```powershell
.\scripts\Update-AutoSRLNL.ps1 -PrecompileNPU
```
*(Or pass `-MsixPath <path-to-msixbundle>` to update from a downloaded bundle.)*

---

## Building a Portable Package for Another Lunar Lake PC

Requires Visual Studio with C++ Desktop Build Tools (`vcvars64.bat`). Microsoft's proprietary DLLs are **never** bundled in the ZIP—the installer pulls them from each target PC's Microsoft Store installation.

```powershell
.\scripts\Build-Package.ps1 -Version 1.0.0
```
Outputs `dist\AutoSRLNL-v1.0.0-win64.zip`.

---

## Choosing a Mode (Balanced, Quality, or Performance)

When you run **`Install.cmd`**, it automatically picks **Balanced** for you—you don't have to choose anything unless you want to.

| Mode | Preset Name | Speed on Lunar Lake NPU | Best For |
|---|---|---|---|
| **Balanced** *(Default)* | `QuickSRNetSmall` | ~42 FPS | Best mix of sharper AI visuals and smooth performance for most games |
| **Quality** | `XLSR` | ~37 FPS | Best image sharpness and detail (great for slower-paced or story games) |
| **Performance** | `Sharpen3x3` | ~105 FPS | Maximum framerate and fastest response (great for 60–120 FPS games) |

> **Tip:** In Xbox Game Bar (`Win + G`), switching Auto SR between **Quality** and **Performance** lets you swap on the fly between your chosen AI upscaler (`Balanced` or `Quality`) and the ultra-fast `Performance` mode.

To switch modes at any time:
```powershell
.\scripts\Install-AutoSRLNL.ps1 -ModelPreset QuickSRNetSmall   # Balanced (Default)
.\scripts\Install-AutoSRLNL.ps1 -ModelPreset XLSR              # Quality
.\scripts\Install-AutoSRLNL.ps1 -ModelPreset Sharpen3x3        # Performance
```

---

## Uninstall

Double-click **`Uninstall.cmd`** or run:
```powershell
.\scripts\Uninstall-AutoSRLNL.ps1 -ResetD3DConfig
```

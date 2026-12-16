# AutoSRLNL

**Windows 11 Automatic Super Resolution (Auto SR) enabler, updater, and portable packager for Intel Core Ultra Series 2 ("Lunar Lake", NPU 4000 / `DEV_643E`).**

## Highlights
- **Zero binary patching:** Uses Microsoft's unmodified, Microsoft-signed `SuperResExt.dll` and OpenVINO NPU runtime via `SRExtConfig` (`bTreatUnknownAsLnlptl` + `.onnx` loading).
- **Anti-cheat safe by default:** Strict **per-game opt-in only** (never modifies global `DXGIEffects`), plus an automatic anti-cheat detector that skips games containing Easy Anti-Cheat, BattlEye, Vanguard, EA Anti-Cheat, etc.
- **Automatic compatible-game detection:** Scans Steam, Epic Games, Ubisoft, GOG, and DirectX preferences against `config/compatible-games.json` (or a remote `-GamesListUrl`) to automatically enable verified Auto SR titles without manual setup—while still supporting manual `-AddGame` / `-RemoveGame`.
- **1-click install & update:** Automatically uses a bundled Microsoft Auto SR `.msixbundle`/`.msix` from `package\` (or falls back to an existing `WindowsApps` installation), stages cleanly into `%LOCALAPPDATA%\srext`, and includes double-click `Install.cmd`, `Update.cmd`, and `Uninstall.cmd` launchers.

---

## Quick Start (Any Lunar Lake PC)

1. From the **Releases** page, download and double-click **`Microsoft.AutoSuperResolution*.msix` / `.msixbundle`** to install it with Windows 11's built-in **App Installer**.
2. Download and extract **`AutoSRLNL-v1.0.0-win64.zip`**.
3. Double-click **`Install.cmd`** (or run `.\scripts\Install-AutoSRLNL.ps1`).
   - Syncs the installed Microsoft-signed Auto SR runtime + Lunar Lake `.onnx` models into `%LOCALAPPDATA%\srext`.
   - Scans your installed games against `config\compatible-games.json` and enables only safe, non-anti-cheat titles.
3. On Windows 11 builds where `AutoSR.LoadFromPath` is gated by Velocity, enable feature ID `60066416` with ViVeTool (Administrator) and reboot:
   ```cmd
   vivetool /enable /id:60066416
   ```

### Useful Options
```powershell
# Choose SR model preset (QuickSRNetSmall [default], XLSR, or Sharpen3x3)
# Quality mode uses the selected trained SR model; Performance mode (_p) uses 105 FPS Sharpen3x3
.\scripts\Install-AutoSRLNL.ps1 -ModelPreset QuickSRNetSmall
.\scripts\Install-AutoSRLNL.ps1 -ModelPreset XLSR
.\scripts\Install-AutoSRLNL.ps1 -ModelPreset Sharpen3x3

# Fetch the latest compatible-games.json from GitHub (default) or a custom URL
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

## Lunar Lake NPU 4000 Benchmarks (`1920x1200`, `UINT8` NHWC `[1, 1200, 1920, 4]`)

Measured on **Intel Core Ultra 7 268V (Lunar Lake, NPU 4000 / `DEV_643E`)** using Microsoft's bundled `onnxruntime.dll` + `OpenVINOExecutionProvider` (`NPU_QDQ_OPTIMIZATION: YES`, 30 timed frames after 5 warmup frames):

| Model | Type | Avg Latency | Throughput | Notes |
|---|---|---|---|---|
| **QuickSRNetSmall (`w8a8`)** | Trained DIV2K 4× SR CNN (INT8) | **23.59 ms** | **42.4 FPS** | Real trained neural SR, wrapped via `tools\wrap_sr_onnx.cpp` |
| **XLSR (`w8a8`)** | Trained DIV2K 4× SR CNN (INT8) | **27.06 ms** | **37.0 FPS** | Sharper multi-branch trained SR, wrapped via `tools\wrap_sr_onnx.cpp` |
| **Sharpen3x3 (FP16)** | Lightweight 3×3 Detail Filter | **9.44 ms** | **105.9 FPS** | Default offline preset, ideal for 60–120 FPS targets |

### Wrapping a Trained SR Model (`QuickSRNetSmall` or `XLSR`)
`tools\wrap_sr_onnx.cpp` wraps any Qualcomm AI Hub `w8a8` `UINT8` NCHW 3-channel SR `.onnx` + `.data` model into a single self-contained Auto SR `UINT8` NHWC `[1, H, W, 4]` `.onnx` file (preserving Alpha):
```powershell
.\bin\wrap_sr_onnx.exe <src_w8a8.onnx> <out_autosr.onnx> 1920 1200 4
```

---

## Uninstall

Double-click **`Uninstall.cmd`** or run:
```powershell
.\scripts\Uninstall-AutoSRLNL.ps1 -ResetD3DConfig
```

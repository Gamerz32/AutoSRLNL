# Security Policy

## Supported Versions

| Version | Supported |
| :--- | :---: |
| `1.x` (latest release) | ✅ |
| Older / unreleased commits | ❌ |

---

## Reporting a Vulnerability

If you discover a security vulnerability in **AutoSRLNL** (for example, in the installer scripts, native C++ tools, or GitHub Actions release workflow), **please do not open a public GitHub issue.**

Instead, please report it privately using one of the following methods:
1. **GitHub Private Vulnerability Reporting (Preferred):** Go to the [**Security** tab](https://github.com/Gamerz32/AutoSRLNL/security/advisories/new) of this repository and click **"Report a vulnerability"**.
2. Include a clear description of the issue, steps to reproduce, and any suggested fix if available.

We aim to acknowledge reports within **72 hours** and release a fix as quickly as possible.

---

## Security & Safety Design

AutoSRLNL is built with minimal privileges and transparency in mind:

- **No binary patching:** Microsoft's `SuperResExt.dll` and OpenVINO runtime binaries are never patched or modified; all Microsoft DLLs retain their original Authenticode signatures.
- **User-scope configuration:** Registry entries (`HKCU\Software\Microsoft\DirectX\UserGpuPreferences`), environment variables (`SREXTPATH`), and staged files (`%LOCALAPPDATA%\srext`) are all per-user and cleanly removed by `Uninstall.cmd`.
- **Minimal elevation:** Administrator privileges are never required during normal installation unless Windows feature `60066416` is not yet enabled and the user explicitly consents to running ViVeTool.
- **Anti-cheat protection:** Auto SR is strictly enabled per-game (never globally), and the installer automatically skips game directories containing common kernel/user-mode anti-cheat files.
- **Reproducible releases:** Official release ZIPs are built automatically from source via [`.github/workflows/release.yml`](.github/workflows/release.yml) on GitHub-hosted runners.

# Security Policy

## Reporting a vulnerability

Please report security issues using GitHub's private vulnerability reporting feature for this repository. If private reporting is unavailable, contact the repository maintainers through GitHub and request a private disclosure channel. Do not post exploit details in a public issue or pull request before a fix or mitigation is available.

Include the affected commit or version, relevant configuration, impact, and a minimal reproduction. Do not include live credentials or personal data in the report.

## Security review scope

This project configures Windows 11 Automatic Super Resolution (Auto SR) for Intel Core Ultra Series 2 (Lunar Lake) systems using PowerShell scripts, native C++ ONNX/DXCore utilities, and GitHub Actions release workflows. Security reports should identify a concrete security impact, such as:

- Arbitrary code execution, DLL hijacking, or unsafe binary loading involving `SREXTPATH`, `%LOCALAPPDATA%\srext`, or staged runtime files.
- Path traversal or unsafe archive extraction when unpacking `.msix`, `.msixbundle`, or optional ViVeTool archives.
- Command, PowerShell, registry, environment variable, or `d3dconfig` argument injection via game paths, manifest files, SDB entries, or `-GamesListUrl` data.
- Unauthorized privilege escalation or unsafe command execution during the optional elevated ViVeTool feature-enablement prompt.
- Memory corruption or unsafe parsing in the native C++ tools (`wrap_sr_onnx`, `make_onnx_sr`, `probe_srext`, `dbg_run`, `test_dx12_autosr`) when handling crafted `.onnx` models or inputs.
- Supply-chain, artifact tampering, or workflow permission issues in `.github/workflows/release.yml` or release asset downloads.
- Bypassing per-game opt-in scoping in a way that writes global DirectX overrides or silently modifies unintended applications.

## Trust boundaries

- Treat remote catalog URLs (`-GamesListUrl`), downloaded `.msix`/`.msixbundle` packages, ViVeTool archives, local game manifest files, and `.onnx` model inputs as untrusted input.
- Normal installation operates strictly within the current user's security boundary (`HKCU` registry, user environment variables, and `%LOCALAPPDATA%\srext`). Only the optional ViVeTool step crosses into an elevated administrator boundary when explicitly confirmed by the user.
- AutoSRLNL does not patch or redistribute Microsoft-signed Auto SR binaries; defects inside Microsoft's signed runtime, Windows `dxgi.dll`, or Intel NPU drivers should be reported to their respective vendors unless triggered by unsafe handling in this project.

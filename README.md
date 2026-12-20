# ESO Linux Visuals (`ReShade` + `OptiScaler`)

Zero-flag native **Fish** scripts for installing, verifying, updating, and uninstalling **ReShade** (with `kawlyn.ini`, `kawlyn_lite.ini`, and `Grey.ini` from `kawlyn/GreysESOReshadePreset`) and **OptiScaler** on **The Elder Scrolls Online** (Steam / Proton).

## Three Scripts (Pick What You Need)

1. **`setup_eso_reshade.fish`** — Standalone ReShade + presets manager. Automatically detects OptiScaler (`dxgi.dll` symlink or `OptiScaler.dll`) and targets `ReShade64.dll` (standard non-addon build) so it never overwrites `OptiScaler.dll`.
2. **`setup_eso_optiscaler.fish`** — Standalone OptiScaler manager with Linux hardware probing (`lspci` + sysfs VRAM + connected DRM display modes + handheld DMI detection) and 3 performance tiers. Keeps `OptiScaler.ini` safely outside the game folder in `~/.config/eso-mods/OptiScaler.ini`.
3. **`setup_eso_visuals.fish`** — Combined all-in-one orchestrator with hardware probe & tier picker. Installs OptiScaler first, then ReShade (or ReShade-only with `kawlyn_lite.ini` on Tier 1 handhelds).

## Dependencies

On CachyOS / Arch Linux:

```fish
sudo pacman -S curl git p7zip unzip pciutils
```

## Quick Start (Zero Flags)

```fish
# All-in-one (recommended):
fish setup_eso_visuals.fish

# Or run either tool standalone:
fish setup_eso_optiscaler.fish
fish setup_eso_reshade.fish
```

Every script defaults to an interactive menu (`Launch Options`, `Install`, `Verify`, `Update`, `Uninstall`, and `Hardware Probe` on the OptiScaler/combined scripts), or accepts a single word (`probe`, `launch`, `install`, `verify`, `update`, `uninstall`).

## Hardware Tiers

| Tier | Target Hardware | OptiScaler | ReShade Preset |
| :--- | :--- | :--- | :--- |
| **1 — Handheld / Lite** | Legion Go Z1, Steam Deck, iGPUs, 4–6 GB GPUs | Off by default (optional Quality upscaling, `1.0x`) | `kawlyn_lite.ini` (drops `qUINT_bloom`, `LocalLaplacian`, `EyeAdaption`) |
| **2 — Balanced (Mid)** | 8 GB discrete GPUs (e.g. RX 9060 XT on 3K ultrawide, RTX 4060) | `1.0x` output, FSR 4 on RDNA 4 (`fsr31_12` + `Fsr4Update=true`) / XeSS otherwise | `kawlyn.ini` via `ReShade64.dll` |
| **3 — Ultra (High-End)** | 12–16 GB+ GPUs (e.g. RX 9070 XT, RTX 4070+) | `1.25x` supersampling (`Multiplier=1.25`, `UpscaleRatioOverride=1.011`), XeSS or FSR 4 | `kawlyn.ini` via `ReShade64.dll` |

## Steam Launch Options

In Steam: **The Elder Scrolls Online → Properties → General → Launch Options**:

```text
# Standard (XeSS / FSR 3.1 / ReShade):
WINEDLLOVERRIDES="d3dcompiler_47=n;dxgi=n,b" %command%

# AMD RDNA 4 (RX 9060 / 9070) with FSR 4 enabled (Mesa 25.2+ & GE-Proton / Proton-CachyOS):
PROTON_FSR4_UPGRADE=1 WINEDLLOVERRIDES="d3dcompiler_47=n;dxgi=n,b" %command%
```

## In-Game Hotkeys

- **F12** (`ShortcutKey=0x7b` in `~/.config/eso-mods/OptiScaler.ini`) — OptiScaler overlay
- **F10** (`KeyOverlay=121,0,0,0` in `ReShade.ini`) — ReShade overlay (`PerformanceMode=1` enabled by default)

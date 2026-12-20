# ESO Linux ReShade Setup (`setup_eso_reshade.fish`)

Zero-flag native **Fish** installer for **ReShade** and **Grey's ESO ReShade Preset** (ReShade 6.x fork: `kawlyn/GreysESOReshadePreset`, originally by `IamGreyWolf`) on **The Elder Scrolls Online** (Steam / Proton).

## Dependencies

On CachyOS / Arch Linux:

```fish
sudo pacman -S curl git p7zip unzip
```

## Usage

Run directly with zero flags to open the interactive menu:

```fish
fish setup_eso_reshade.fish
```

The default menu offers:
1. **Launch Options** — prints the Steam launch options and setup instructions
2. **Install** — installs latest ReShade (`dxgi.dll`), `d3dcompiler_47.dll`, and Grey's preset/shaders
3. **Verify** — checks installed files, `.fx` shader count, and any backup folders
4. **Update** — updates ReShade and Grey's preset/shaders (with backup first)
5. **Uninstall** — removes ReShade and Grey's preset files (with optional backup)

You can also invoke an action directly (`launch`, `install`, `verify`, `update`, `uninstall`), or install it as a native Fish function:

```fish
ln -s /home/kawlyn/projects/ESO-Linux-Reshade/setup_eso_reshade.fish ~/.config/fish/functions/setup_eso_reshade.fish
setup_eso_reshade
```

## What It Does

1. Checks required tools (`curl`, `git`, `7z`, `unzip`).
2. Auto-detects `eso64.exe` across standard and Flatpak Steam libraries by parsing `libraryfolders.vdf` (falls back to a prompt if not found).
3. Uses an isolated `mktemp -d` staging directory (cleaned up automatically on exit/error).
4. Downloads the latest official non-addon ReShade installer from `https://reshade.me` and extracts `ReShade64.dll` (saved as `dxgi.dll`, or kept as `ReShade64.dll` if OptiScaler / a symlinked `dxgi.dll` is detected so `OptiScaler.dll` is never overwritten).
5. Ensures `d3dcompiler_47.dll` is present in the game client directory for Proton shader compilation.
6. Clones `IamGreyWolf/GreysESOReshadePreset` and verifies `Grey.ini`, `ReShade.ini`, and `reshade-shaders/`.
7. Prints the full installation plan and asks for `y/N` confirmation before modifying any game files.
8. Backs up any existing `dxgi.dll`, `ReShade.ini`, `Grey.ini`, and `reshade-shaders/` to a timestamped `reshade_backup_YYYYMMDD_HHMMSS/` folder inside the ESO client directory.
9. Installs the files and prints the required Steam Launch Options.

## Steam Launch Options

In Steam: **The Elder Scrolls Online → Properties → General → Launch Options**:

```text
WINEDLLOVERRIDES="d3dcompiler_47=n;dxgi=n,b" %command%
```

## In-Game Setup

1. Launch ESO and wait until you're in-game.
2. Press **F10** (`KeyOverlay=121,0,0,0` in `ReShade.ini`) to open the ReShade overlay.
3. `kawlyn.ini` (modernized: `CAS.fx` + `qUINT_bloom.fx`) is selected by default; `Grey.ini` (original) is also available in the preset dropdown.
4. `PerformanceMode=1` is enabled by default in `ReshadeVersion6.x/ReShade.ini`.

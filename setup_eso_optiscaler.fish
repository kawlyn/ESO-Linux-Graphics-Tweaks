#!/usr/bin/env fish
# ==============================================================================
# Elder Scrolls Online (Steam / Proton) — OptiScaler Standalone Manager
# ==============================================================================
# What is this file?
#   A zero-flag native Fish script that installs, checks, updates, and removes
#   OptiScaler for The Elder Scrolls Online on Linux (Steam / Proton).
#
# Why a dedicated ESO installer?
#   ESO nests its real executable deep inside `game/client/eso64.exe`, which
#   causes generic installers (Decky, Goverlay) to drop DLLs in the wrong folder.
#   This script auto-detects `eso64.exe`, probes your GPU/VRAM/display, suggests
#   a balanced profile, symlinks `dxgi.dll -> OptiScaler.dll`, and keeps your
#   `OptiScaler.ini` safely outside the game folder in `~/.config/eso-mods/`.
#
# How to use it:
#   fish setup_eso_optiscaler.fish            # Interactive menu (zero flags)
#   fish setup_eso_optiscaler.fish probe      # Read-only hardware probe
#   fish setup_eso_optiscaler.fish verify     # Check current install
#   fish setup_eso_optiscaler.fish install    # Install OptiScaler
#   fish setup_eso_optiscaler.fish update     # Update OptiScaler binaries
#   fish setup_eso_optiscaler.fish uninstall  # Remove OptiScaler cleanly
#
# ------------------------------------------------------------------------------
# STEAM LAUNCH OPTIONS & HOTKEYS
# ------------------------------------------------------------------------------
#   Standard (XeSS / FSR 3.1):
#     WINEDLLOVERRIDES="d3dcompiler_47=n;dxgi=n,b" %command%
#
#   AMD RDNA 4 (RX 9060 / 9070) with FSR 4 enabled (requires Mesa 25.2+ and
#   GE-Proton / Proton-CachyOS):
#     PROTON_FSR4_UPGRADE=1 WINEDLLOVERRIDES="d3dcompiler_47=n;dxgi=n,b" %command%
#
#   In-game hotkey:
#     F12 (ShortcutKey = 0x7b in OptiScaler.ini — avoids ESO's Insert key)
# ------------------------------------------------------------------------------

set -g __eso_opti_release_api "https://api.github.com/repos/optiscaler/OptiScaler/releases/latest"
set -g __eso_opti_config_dir "$HOME/.config/eso-mods"
set -g __eso_opti_config_file "$HOME/.config/eso-mods/OptiScaler.ini"

# Files/folders installed by OptiScaler. Notice `nvngx_dlss.dll` (stock ESO)
# and `ReShade64.dll` are intentionally NOT in this list!
set -g __eso_opti_managed_items \
    OptiScaler.dll \
    D3D12_Optiscaler \
    Licenses \
    amd_fidelityfx_dx12.dll \
    amd_fidelityfx_framegeneration_dx12.dll \
    amd_fidelityfx_framegeneration_vk.dll \
    amd_fidelityfx_upscaler_dx12.dll \
    amd_fidelityfx_upscaler_vk.dll \
    amd_fidelityfx_vk.dll \
    libxell.dll \
    libxess.dll \
    libxess_dx11.dll \
    libxess_fg.dll \
    fakenvapi.dll \
    fakenvapi.ini \
    dlssg_to_fsr3_amd_is_better.dll \
    nvngx_dlssd.dll \
    nvngx_dlssg.dll

# ==============================================================================
# Colored logging helpers (Fish `set_color` replaces raw ANSI codes in Bash)
# ==============================================================================
function __eso_opti_log --description "Print info message"
    set_color cyan
    printf "[INFO] "
    set_color normal
    echo $argv
end

function __eso_opti_ok --description "Print success message"
    set_color green
    printf "[ OK ] "
    set_color normal
    echo $argv
end

function __eso_opti_warn --description "Print warning message"
    set_color yellow
    printf "[WARN] "
    set_color normal
    echo $argv
end

function __eso_opti_err --description "Print error message"
    set_color red
    printf "[ERR ] "
    set_color normal
    echo $argv >&2
end

function __eso_opti_confirm --description "Prompt user for y/N confirmation"
    set -l prompt_msg $argv[1]
    read -l -P "$prompt_msg [y/N]: " reply
    switch (string lower -- (string trim -- "$reply"))
        case y yes
            return 0
        case '*'
            return 1
    end
end

function __eso_opti_cleanup --description "Remove temporary staging directory"
    set -l stage_dir $argv[1]
    if test -n "$stage_dir" -a -d "$stage_dir"
        rm -rf -- "$stage_dir"
    end
end

# ==============================================================================
# Pre-flight dependency check
# ==============================================================================
function __eso_opti_check_deps --description "Verify required CLI tools exist"
    set -l required curl 7z
    set -l missing
    for cmd in $required
        if not command -q $cmd
            set -a missing $cmd
        end
    end

    if test (count $missing) -gt 0
        __eso_opti_err "Missing required tools: "(string join ", " $missing)
        echo "On CachyOS / Arch Linux, install them with:"
        echo "  sudo pacman -S curl p7zip"
        return 1
    end
    return 0
end

# ==============================================================================
# Locate ESO client directory (`eso64.exe`) across Steam & Flatpak libraries
# ==============================================================================
function __eso_opti_find_libraries --description "Collect all Steam library paths"
    set -l candidates \
        "$HOME/.local/share/Steam" \
        "$HOME/.steam/steam" \
        "$HOME/.var/app/com.valvesoftware.Steam/.local/share/Steam"

    set -l libraries
    for dir in $candidates
        if test -d "$dir/steamapps"
            set -l real (realpath "$dir")
            if not contains -- "$real" $libraries
                set -a libraries "$real"
            end
            set -l vdf "$real/steamapps/libraryfolders.vdf"
            if test -f "$vdf"
                for line in (cat "$vdf")
                    set -l match (string match -r '^\s*"path"\s+"([^"]+)"' -- "$line")
                    if test (count $match) -ge 2
                        set -l lib_path (string replace -a '\\\\' '/' -- "$match[2]")
                        if test -d "$lib_path/steamapps"; and not contains -- "$lib_path" $libraries
                            set -a libraries "$lib_path"
                        end
                    end
                end
            end
        end
    end

    printf "%s\n" $libraries
end

function __eso_opti_locate_eso --description "Locate eso64.exe directory"
    set -l rel_path "steamapps/common/Zenimax Online/The Elder Scrolls Online/game/client"
    for lib in (__eso_opti_find_libraries)
        set -l candidate "$lib/$rel_path"
        if test -f "$candidate/eso64.exe"
            echo "$candidate"
            return 0
        end
    end

    __eso_opti_warn "Could not auto-detect eso64.exe in standard Steam libraries." >&2
    read -l -P "Enter the full path to the folder containing eso64.exe (or blank to abort): " eso_dir
    set eso_dir (string trim -- "$eso_dir")
    if test -z "$eso_dir" -o ! -f "$eso_dir/eso64.exe"
        __eso_opti_err "Valid eso64.exe folder not provided. Aborting."
        return 1
    end
    echo "$eso_dir"
    return 0
end

# ==============================================================================
# Linux Hardware Probe (zero root — reads sysfs + lspci / nvidia-smi if present)
# ==============================================================================
# Sets global probe variables so other functions (and setup_eso_visuals.fish)
# can inspect them cleanly without re-probing:
#   __eso_hw_gpu          Friendly GPU name
#   __eso_hw_vendor       amd | nvidia | intel | unknown
#   __eso_hw_vram_gb      Integer GB (0 if unknown)
#   __eso_hw_rdna4        0 or 1 (RX 9060 / 9070 / Navi 4x)
#   __eso_hw_handheld     0 or 1 (Legion Go, Steam Deck, ROG Ally, iGPU)
#   __eso_hw_res          Active resolution string (e.g. 3440x1440)
#   __eso_hw_rec_tier     1 (Handheld/Lite) | 2 (Balanced) | 3 (Ultra)
function __eso_opti_probe_hw --description "Probe GPU, VRAM, display resolution, and form factor"
    set -g __eso_hw_gpu "Unknown GPU"
    set -g __eso_hw_vendor "unknown"
    set -g __eso_hw_vram_gb 0
    set -g __eso_hw_rdna4 0
    set -g __eso_hw_handheld 0
    set -g __eso_hw_res "unknown"
    set -g __eso_hw_rec_tier 2

    # 1. Check DMI product name for known PC handhelds (no sudo required).
    if test -r /sys/devices/virtual/dmi/id/product_name
        set -l prod (string trim -- (cat /sys/devices/virtual/dmi/id/product_name 2>/dev/null))
        if string match -qi -r '(legion go|83e1|jupiter|galileo|steam deck|rog ally|claw)' -- "$prod"
            set -g __eso_hw_handheld 1
        end
    end

    # 2. Detect GPU model via `lspci` (prefer discrete GPU over iGPU if both exist).
    # Bash/sh note: Fish pipelines work like Bash, and `string match` replaces `grep`.
    if command -q lspci
        set -l gpu_lines (lspci -d ::03xx 2>/dev/null)
        set -l best_line ""
        for line in $gpu_lines
            # Prefer a line mentioning discrete Radeon RX / GeForce / RTX / Arc
            if string match -qi -r '(RX [0-9]|Navi 4|GeForce|RTX|GTX|Arc A|Arc B)' -- "$line"
                set best_line "$line"
                break
            end
            if test -z "$best_line"
                set best_line "$line"
            end
        end
        if test -n "$best_line"
            # Strip the PCI address prefix (`03:00.0 VGA compatible controller: `)
            set -g __eso_hw_gpu (string replace -r '^[^:]+:[^:]+:\s*' '' -- "$best_line")
        end
    end

    # 3. Determine vendor & RDNA 4 / iGPU flags.
    if string match -qi -r '(AMD|ATI|Radeon|Navi)' -- "$__eso_hw_gpu"
        set -g __eso_hw_vendor "amd"
        if string match -qi -r '(9060|9070|Navi 44|Navi 48)' -- "$__eso_hw_gpu"
            set -g __eso_hw_rdna4 1
        end
        if string match -qi -r '(780M|890M|Phoenix|Hawk Point|Van Gogh|Aerith|Renoir|Cezanne|Rembrandt|Raphael|Granite Ridge)' -- "$__eso_hw_gpu"
            set -g __eso_hw_handheld 1
        end
    else if string match -qi -r '(NVIDIA|GeForce|RTX|GTX)' -- "$__eso_hw_gpu"
        set -g __eso_hw_vendor "nvidia"
    else if string match -qi -r '(Intel|Iris|Arc|UHD)' -- "$__eso_hw_gpu"
        set -g __eso_hw_vendor "intel"
        if string match -qi -r '(Iris|UHD)' -- "$__eso_hw_gpu"
            set -g __eso_hw_handheld 1
        end
    end

    # 4. Read VRAM size in GB.
    # On AMD Linux drivers, sysfs exposes exact bytes in `mem_info_vram_total`.
    # Pick the largest VRAM card so an iGPU does not shadow a discrete card.
    set -l max_vram_bytes 0
    for vram_file in /sys/class/drm/card*/device/mem_info_vram_total
        if test -r "$vram_file"
            set -l bytes (string trim -- (cat "$vram_file" 2>/dev/null))
            if string match -qr '^[0-9]+$' -- "$bytes"; and test $bytes -gt $max_vram_bytes
                set max_vram_bytes $bytes
            end
        end
    end
    if test $max_vram_bytes -gt 0
        # Convert bytes -> GiB rounded to nearest integer using Fish `math`.
        set -g __eso_hw_vram_gb (math -s0 "round($max_vram_bytes / 1073741824)")
    else if test "$__eso_hw_vendor" = nvidia; and command -q nvidia-smi
        set -l mb (nvidia-smi --query-gpu=memory.total --format=csv,noheader,nounits 2>/dev/null | head -n 1 | string trim)
        if string match -qr '^[0-9]+$' -- "$mb"
            set -g __eso_hw_vram_gb (math -s0 "round($mb / 1024)")
        end
    end

    # 5. Read active display resolution from connected DRM outputs.
    for status_file in /sys/class/drm/card*-*/status
        if test -r "$status_file"; and test (string trim -- (cat "$status_file" 2>/dev/null)) = connected
            set -l modes_file (string replace '/status' '/modes' -- "$status_file")
            if test -r "$modes_file"
                set -l mode (head -n 1 "$modes_file" 2>/dev/null | string trim)
                if string match -qr '^[0-9]+x[0-9]+' -- "$mode"
                    set -g __eso_hw_res "$mode"
                    break
                end
            end
        end
    end

    # 6. Choose recommended tier based on probe results.
    #   Tier 1: Handheld / iGPU / <= 6 GB VRAM
    #   Tier 2: 8 GB discrete GPU (e.g. RX 9060 XT 8GB, RTX 4060)
    #   Tier 3: 12+ GB discrete GPU (e.g. RX 9070 XT 16GB, RTX 4070+)
    if test $__eso_hw_handheld -eq 1
        set -g __eso_hw_rec_tier 1
    else if test $__eso_hw_vram_gb -ge 12
        set -g __eso_hw_rec_tier 3
    else if test $__eso_hw_vram_gb -gt 0 -a $__eso_hw_vram_gb -le 6
        set -g __eso_hw_rec_tier 1
    else
        set -g __eso_hw_rec_tier 2
    end
end

function __eso_opti_print_hw --description "Display hardware probe results"
    echo ""
    set_color --bold
    echo "Detected Hardware:"
    set_color normal
    echo "  GPU     : $__eso_hw_gpu"
    if test $__eso_hw_vram_gb -gt 0
        echo "  VRAM    : $__eso_hw_vram_gb GB"
    else
        echo "  VRAM    : (not detected via sysfs)"
    end
    if test $__eso_hw_rdna4 -eq 1
        echo "  Arch    : AMD RDNA 4 (FSR 4 capable on Mesa 25.2+ & GE-Proton / Proton-CachyOS)"
    end
    if test $__eso_hw_handheld -eq 1
        echo "  Type    : Handheld / iGPU"
    else
        echo "  Type    : Desktop / Discrete GPU"
    end
    echo "  Display : $__eso_hw_res"
    echo ""
end

# ==============================================================================
# Generate OptiScaler.ini for the chosen tier
# ==============================================================================
function __eso_opti_write_config --description "Write tier-tuned OptiScaler.ini to ~/.config/eso-mods/"
    set -l tier $argv[1]        # 1 | 2 | 3
    set -l upscaler $argv[2]    # xess_12 | fsr31_12
    set -l fsr4_flag $argv[3]   # true | auto

    mkdir -p -- "$__eso_opti_config_dir"

    set -l out_scale_enabled "false"
    set -l out_scale_mult "1.000000"
    set -l ratio_override "false"
    set -l ratio_value "1.500000"

    switch "$tier"
        case 1
            # Handheld / Performance: no supersampling, let upscaler save GPU work
            set out_scale_enabled "false"
            set out_scale_mult "1.000000"
            set ratio_override "false"
        case 2
            # Balanced (8 GB / 3K ultrawide): 1.0x output, no heavy supersampling
            set out_scale_enabled "false"
            set out_scale_mult "1.000000"
            set ratio_override "false"
        case 3
            # Ultra (12-16 GB+): 1.25x supersampling + ~native input (1.011)
            set out_scale_enabled "true"
            set out_scale_mult "1.250000"
            set ratio_override "true"
            set ratio_value "1.011000"
    end

    # Back up any existing user config before writing a new one
    if test -f "$__eso_opti_config_file"
        set -l ts (date +"%Y%m%d_%H%M%S")
        cp -a -- "$__eso_opti_config_file" "$__eso_opti_config_file.bak_$ts"
        __eso_opti_ok "Backed up existing OptiScaler.ini to $__eso_opti_config_file.bak_$ts"
    end

    # Write clean, minimal ESO-tuned OptiScaler.ini
    printf "%s\n" \
        "; Generated by setup_eso_optiscaler.fish (Tier $tier | $upscaler)" \
        "" \
        "[Upscalers]" \
        "Dx11Upscaler = $upscaler" \
        "Dx12Upscaler = xess" \
        "VulkanUpscaler = xess" \
        "" \
        "[ReShade]" \
        "Enabled = true" \
        "" \
        "[Plugins]" \
        "LoadReShade = true" \
        "" \
        "[OutputScaling]" \
        "Enabled = $out_scale_enabled" \
        "Multiplier = $out_scale_mult" \
        "Downscaler = 1" \
        "" \
        "[UpscaleRatio]" \
        "UpscaleRatioOverrideEnabled = $ratio_override" \
        "UpscaleRatioOverrideValue = $ratio_value" \
        "" \
        "[FSR]" \
        "Fsr4Update = $fsr4_flag" \
        "" \
        "[Sharpness]" \
        "OverrideSharpness = true" \
        "Sharpness = 0.500000" \
        "" \
        "[CAS]" \
        "Enabled = true" \
        "" \
        "[Menu]" \
        "Scale = 1.300000" \
        "; 0x7b is F12 (avoids ESO Insert/Housing conflict)" \
        "ShortcutKey = 0x7b" \
        "" \
        "[InitFlags]" \
        "DisplayResolution = false" \
        "DisableReactiveMask = true" \
        "" \
        "[Dx11withDx12]" \
        "UseDelayedInit = true" \
        "DontUseNTShared = false" \
        > "$__eso_opti_config_file"

    __eso_opti_ok "Wrote Tier $tier config to $__eso_opti_config_file"
end

function __eso_opti_choose_profile --description "Interactive tier & upscaler picker"
    __eso_opti_probe_hw
    __eso_opti_print_hw

    set -l rec $__eso_hw_rec_tier
    set_color --bold
    echo "Recommended OptiScaler Profile: [$rec]"
    set_color normal
    echo "  1) Handheld / Lite   No supersampling, Quality upscaling (Legion Go / Steam Deck / iGPU)"
    echo "  2) Balanced (Mid)    1.0x output, FSR 4 on RDNA 4 / XeSS otherwise (8 GB GPUs / 3K ultrawide)"
    echo "  3) Ultra (High-End)  1.25x supersampling + native AA (12-16 GB+ GPUs like RX 9070 XT)"
    echo ""

    read -l -P "Select profile [1-3, Enter = $rec]: " choice
    set choice (string trim -- "$choice")
    if test -z "$choice"
        set choice $rec
    end
    if not contains -- "$choice" 1 2 3
        __eso_opti_err "Invalid profile selection: $choice"
        return 1
    end

    set -g __eso_opti_selected_tier $choice
    set -g __eso_opti_selected_upscaler "xess_12"
    set -g __eso_opti_selected_fsr4 "auto"

    # Offer FSR 4 on RDNA 4 (default yes for Tier 2, optional for Tier 3)
    if test $__eso_hw_rdna4 -eq 1
        if test "$choice" = 2
            set -g __eso_opti_selected_upscaler "fsr31_12"
            set -g __eso_opti_selected_fsr4 "true"
            __eso_opti_log "RDNA 4 detected: defaulting Tier 2 to FSR 4 (fsr31_12 + Fsr4Update=true)."
        else if test "$choice" = 3
            if __eso_opti_confirm "RDNA 4 detected: use FSR 4 instead of XeSS for Tier 3?"
                set -g __eso_opti_selected_upscaler "fsr31_12"
                set -g __eso_opti_selected_fsr4 "true"
            end
        end
    end

    return 0
end

# ==============================================================================
# Print Steam Launch Options
# ==============================================================================
function __eso_opti_print_launch_options --description "Display Steam launch options for OptiScaler"
    __eso_opti_probe_hw
    echo ""
    set_color --bold
    echo "=== Steam Launch Options (ESO + OptiScaler) ==="
    set_color normal
    echo ""
    echo "1. Open Steam -> Library -> Right-click 'The Elder Scrolls Online' -> Properties -> General."
    echo "2. Set Launch Options to:"
    echo ""
    set_color green
    if test $__eso_hw_rdna4 -eq 1
        echo '   # Standard (XeSS / FSR 3.1):'
        echo '   WINEDLLOVERRIDES="d3dcompiler_47=n;dxgi=n,b" %command%'
        echo ""
        echo '   # RDNA 4 with FSR 4 enabled (requires Mesa 25.2+ & GE-Proton / Proton-CachyOS):'
        echo '   PROTON_FSR4_UPGRADE=1 WINEDLLOVERRIDES="d3dcompiler_47=n;dxgi=n,b" %command%'
    else
        echo '   WINEDLLOVERRIDES="d3dcompiler_47=n;dxgi=n,b" %command%'
    end
    set_color normal
    echo ""
    echo "3. In-game hotkey: Press F12 (ShortcutKey=0x7b in ~/.config/eso-mods/OptiScaler.ini)."
    echo "4. If ReShade is also installed, ReShade loads via ReShade64.dll (F10 hotkey)."
    echo ""
end

# ==============================================================================
# Shared Install / Update workflow
# ==============================================================================
function __eso_opti_deploy --description "Install or update OptiScaler"
    set -l mode $argv[1] # install | update
    echo ""
    set_color --bold
    if test "$mode" = update
        echo "=== Update OptiScaler for ESO (Steam / Proton) ==="
    else
        echo "=== Install OptiScaler for ESO (Steam / Proton) ==="
    end
    set_color normal
    echo ""

    __eso_opti_check_deps; or return 1
    __eso_opti_ok "All required dependencies are installed."

    __eso_opti_log "Searching Steam libraries for The Elder Scrolls Online (eso64.exe)..."
    set -l eso_dir (__eso_opti_locate_eso); or return 1
    __eso_opti_ok "Found ESO client: $eso_dir"

    # Decide whether to generate/regenerate `~/.config/eso-mods/OptiScaler.ini`
    set -l write_ini 0
    if test "$mode" = install
        if test -f "$__eso_opti_config_file"
            __eso_opti_ok "Existing config found: $__eso_opti_config_file"
            if __eso_opti_confirm "Keep your existing OptiScaler.ini? (Choose N to pick a new hardware profile)"
                set write_ini 0
            else
                __eso_opti_choose_profile; or return 1
                set write_ini 1
            end
        else
            __eso_opti_choose_profile; or return 1
            set write_ini 1
        end
    else
        # On update, keep user's existing config unless missing
        if not test -f "$__eso_opti_config_file"
            __eso_opti_warn "No ~/.config/eso-mods/OptiScaler.ini found; running profile picker..."
            __eso_opti_choose_profile; or return 1
            set write_ini 1
        else
            __eso_opti_ok "Keeping existing config: $__eso_opti_config_file"
        end
    end

    # Stage download in isolated /tmp directory
    set -l stage_dir (mktemp -d -t eso-optiscaler-XXXXXX)
    if test $status -ne 0 -o -z "$stage_dir"
        __eso_opti_err "Failed to create temporary staging directory."
        return 1
    end
    __eso_opti_log "Using isolated staging directory: $stage_dir"

    # Query GitHub Releases API for latest OptiScaler `.7z` archive
    __eso_opti_log "Fetching latest OptiScaler release metadata from GitHub..."
    set -l release_json (curl -fsSL --max-time 30 "$__eso_opti_release_api" 2>/dev/null)
    set -l asset_url (string match -r 'https://github\.com/optiscaler/OptiScaler/releases/download/[^"]+\.7z' -- "$release_json" | head -n 1)

    if test -z "$asset_url"
        __eso_opti_err "Could not parse latest OptiScaler .7z download URL from GitHub API."
        __eso_opti_cleanup "$stage_dir"
        return 1
    end

    set -l archive "$stage_dir/OptiScaler.7z"
    __eso_opti_log "Downloading $asset_url ..."
    if not curl -fL --progress-bar -o "$archive" "$asset_url"
        __eso_opti_err "Failed to download OptiScaler archive."
        __eso_opti_cleanup "$stage_dir"
        return 1
    end

    mkdir -p "$stage_dir/extract"
    if not 7z x -y "$archive" -o"$stage_dir/extract" >/dev/null
        __eso_opti_err "Failed to extract OptiScaler archive."
        __eso_opti_cleanup "$stage_dir"
        return 1
    end

    if not test -s "$stage_dir/extract/OptiScaler.dll"
        __eso_opti_err "Extracted archive did not contain OptiScaler.dll. Aborting safely."
        __eso_opti_cleanup "$stage_dir"
        return 1
    end
    __eso_opti_ok "Extracted OptiScaler release successfully."

    # Check if a standalone ReShade dxgi.dll (non-symlink) is currently present
    set -l migrate_reshade_dxgi 0
    if test -f "$eso_dir/dxgi.dll" -a ! -L "$eso_dir/dxgi.dll"
        set migrate_reshade_dxgi 1
    end

    # Confirm before touching the ESO client directory
    echo ""
    set_color --bold
    echo "OptiScaler "(string upper -- (string sub -l 1 -- "$mode"))(string sub -s 2 -- "$mode")" Plan:"
    set_color normal
    echo "  Target directory : $eso_dir"
    echo "  Release archive  : "(basename "$asset_url")
    echo "  Config symlink   : $eso_dir/OptiScaler.ini -> $__eso_opti_config_file"
    echo "  Proxy symlink    : $eso_dir/dxgi.dll -> OptiScaler.dll"
    if test $write_ini -eq 1
        echo "  Config action    : Write Tier $__eso_opti_selected_tier ($__eso_opti_selected_upscaler, Fsr4Update=$__eso_opti_selected_fsr4)"
    else
        echo "  Config action    : Keep existing $__eso_opti_config_file"
    end
    if test $migrate_reshade_dxgi -eq 1
        echo "  ReShade migration: Existing regular dxgi.dll will be moved to ReShade64.dll (backed up first)"
    end
    echo "  Safety           : Stock nvngx_dlss.dll and existing ReShade64.dll will NOT be overwritten."
    echo ""

    if not __eso_opti_confirm "Proceed with OptiScaler $mode?"
        __eso_opti_warn "Cancelled. No game files were modified."
        __eso_opti_cleanup "$stage_dir"
        return 0
    end

    # Back up existing OptiScaler files before changing anything
    set -l ts (date +"%Y%m%d_%H%M%S")
    set -l backup_dir "$eso_dir/optiscaler_backup_$ts"
    set -l backed_up 0
    for item in $__eso_opti_managed_items dxgi.dll
        if test -e "$eso_dir/$item" -o -L "$eso_dir/$item"
            if test $backed_up -eq 0
                mkdir -p -- "$backup_dir"
                set backed_up 1
            end
            cp -a -- "$eso_dir/$item" "$backup_dir/"
        end
    end
    if test $backed_up -eq 1
        __eso_opti_ok "Backed up existing files to: $backup_dir"
    end

    # Write OptiScaler.ini if requested
    if test $write_ini -eq 1
        __eso_opti_write_config $__eso_opti_selected_tier "$__eso_opti_selected_upscaler" "$__eso_opti_selected_fsr4"
    end

    # Migrate standalone ReShade dxgi.dll -> ReShade64.dll so OptiScaler can chain it
    if test $migrate_reshade_dxgi -eq 1
        if not test -f "$eso_dir/ReShade64.dll"
            mv -- "$eso_dir/dxgi.dll" "$eso_dir/ReShade64.dll"
            __eso_opti_ok "Migrated standalone ReShade dxgi.dll -> ReShade64.dll"
        else
            rm -f -- "$eso_dir/dxgi.dll"
        end
    end

    # Deploy OptiScaler binaries and support folders (never touching nvngx_dlss.dll!)
    for item in $__eso_opti_managed_items
        if test -e "$stage_dir/extract/$item"
            if test -d "$stage_dir/extract/$item"
                rm -rf -- "$eso_dir/$item"
                cp -a -- "$stage_dir/extract/$item" "$eso_dir/$item"
            else
                cp -f -- "$stage_dir/extract/$item" "$eso_dir/$item"
            end
        end
    end

    # Create/refresh symlinks (`ln -sfn` replaces existing symlink safely)
    ln -sfn -- "$eso_dir/OptiScaler.dll" "$eso_dir/dxgi.dll"
    ln -sfn -- "$__eso_opti_config_file" "$eso_dir/OptiScaler.ini"

    __eso_opti_cleanup "$stage_dir"

    echo ""
    __eso_opti_ok "OptiScaler "(test "$mode" = update; and echo "updated"; or echo "installed")" successfully!"
    if test $backed_up -eq 1
        echo "  Rollback backup: $backup_dir"
    end
    __eso_opti_print_launch_options
    return 0
end

# ==============================================================================
# Verify OptiScaler installation
# ==============================================================================
function __eso_opti_verify --description "Verify OptiScaler installation and symlinks"
    echo ""
    set_color --bold
    echo "=== Verify ESO OptiScaler Installation ==="
    set_color normal
    echo ""

    set -l eso_dir (__eso_opti_locate_eso); or return 1
    __eso_opti_ok "ESO client found: $eso_dir"
    echo ""

    if test -s "$eso_dir/OptiScaler.dll"
        __eso_opti_ok "OptiScaler.dll present ("(stat -c '%s' "$eso_dir/OptiScaler.dll")" bytes)"
    else
        __eso_opti_err "OptiScaler.dll MISSING"
    end

    if test -L "$eso_dir/dxgi.dll"
        __eso_opti_ok "dxgi.dll symlink -> "(readlink "$eso_dir/dxgi.dll")
    else if test -f "$eso_dir/dxgi.dll"
        __eso_opti_warn "dxgi.dll is a regular file (not symlinked to OptiScaler.dll)"
    else
        __eso_opti_err "dxgi.dll MISSING"
    end

    if test -L "$eso_dir/OptiScaler.ini"
        __eso_opti_ok "OptiScaler.ini symlink -> "(readlink "$eso_dir/OptiScaler.ini")
    else if test -f "$eso_dir/OptiScaler.ini"
        __eso_opti_warn "OptiScaler.ini is a regular file (not symlinked to $__eso_opti_config_file)"
    else
        __eso_opti_err "OptiScaler.ini MISSING"
    end

    if test -s "$eso_dir/ReShade64.dll"
        __eso_opti_ok "ReShade64.dll present (ready for OptiScaler LoadReShade=true)"
    else
        __eso_opti_log "ReShade64.dll not present (OptiScaler standalone mode)"
    end

    if test -f "$eso_dir/OptiScaler.ini"
        echo ""
        __eso_opti_log "Active OptiScaler.ini key settings:"
        grep -E '^(Dx11Upscaler|Enabled|Multiplier|UpscaleRatioOverride|Fsr4Update|LoadReShade|ShortcutKey)\s*=' "$eso_dir/OptiScaler.ini" | sed 's/^/  /'
    end

    __eso_opti_print_launch_options
    return 0
end

# ==============================================================================
# Uninstall OptiScaler cleanly (preserves ~/.config/eso-mods/OptiScaler.ini & ReShade)
# ==============================================================================
function __eso_opti_uninstall --description "Remove OptiScaler from ESO client directory"
    echo ""
    set_color --bold
    echo "=== Uninstall OptiScaler from ESO ==="
    set_color normal
    echo ""

    set -l eso_dir (__eso_opti_locate_eso); or return 1
    __eso_opti_ok "ESO client found: $eso_dir"

    set -l to_remove
    for item in $__eso_opti_managed_items OptiScaler.ini OptiScaler.log
        if test -e "$eso_dir/$item" -o -L "$eso_dir/$item"
            set -a to_remove "$item"
        end
    end
    # Only remove dxgi.dll if it is a symlink pointing to OptiScaler.dll
    if test -L "$eso_dir/dxgi.dll"; and string match -q '*OptiScaler.dll' -- (readlink "$eso_dir/dxgi.dll")
        set -a to_remove dxgi.dll
    end

    if test (count $to_remove) -eq 0
        __eso_opti_ok "Nothing to remove — no OptiScaler files found."
        return 0
    end

    echo ""
    echo "Will remove from $eso_dir:"
    for item in $to_remove
        echo "  - $item"
    end
    echo "  (Your config at $__eso_opti_config_file, stock nvngx_dlss.dll, and ReShade are kept.)"
    echo ""

    if not __eso_opti_confirm "Proceed with OptiScaler uninstall?"
        __eso_opti_warn "Uninstall cancelled."
        return 0
    end

    for item in $to_remove
        rm -rf -- "$eso_dir/$item"
    end

    # If ReShade64.dll is still present, remind user how to restore standalone ReShade
    if test -f "$eso_dir/ReShade64.dll" -a ! -e "$eso_dir/dxgi.dll"
        if __eso_opti_confirm "ReShade64.dll found: rename it back to dxgi.dll so ReShade works standalone?"
            mv -- "$eso_dir/ReShade64.dll" "$eso_dir/dxgi.dll"
            __eso_opti_ok "Renamed ReShade64.dll -> dxgi.dll for standalone ReShade."
        end
    end

    __eso_opti_ok "OptiScaler uninstalled cleanly."
    return 0
end

# ==============================================================================
# Main entry point
# ==============================================================================
function setup_eso_optiscaler --description "Manage OptiScaler for ESO (Steam / Proton)"
    if test (count $argv) -ge 1
        switch (string lower -- $argv[1])
            case launch options launch-options
                __eso_opti_print_launch_options
                return $status
            case probe hw hardware
                __eso_opti_probe_hw
                __eso_opti_print_hw
                echo "Recommended tier: $__eso_hw_rec_tier"
                return 0
            case install
                __eso_opti_deploy install
                return $status
            case verify check status
                __eso_opti_verify
                return $status
            case update upgrade
                __eso_opti_deploy update
                return $status
            case uninstall remove
                __eso_opti_uninstall
                return $status
            case '*'
                __eso_opti_err "Unknown action: $argv[1]"
                echo "Valid actions: launch | probe | install | verify | update | uninstall"
                return 1
        end
    end

    # Default zero-flag menu
    echo ""
    set_color --bold
    echo "=== Elder Scrolls Online (Steam / Proton) OptiScaler Manager ==="
    set_color normal
    echo ""
    echo "  1) Launch Options   Show Steam launch options & hotkeys"
    echo "  2) Install          Probe hardware, pick profile, and install OptiScaler"
    echo "  3) Verify           Check OptiScaler DLLs, symlinks, and active INI"
    echo "  4) Update           Update OptiScaler binaries (keeps your INI)"
    echo "  5) Uninstall        Remove OptiScaler cleanly"
    echo "  6) Hardware Probe   Show detected GPU / VRAM / recommended tier"
    echo "  q) Quit"
    echo ""
    read -l -P "Select an action [1-6, q]: " choice
    switch (string lower -- (string trim -- "$choice"))
        case 1 launch options
            __eso_opti_print_launch_options
        case 2 install
            __eso_opti_deploy install
        case 3 verify check
            __eso_opti_verify
        case 4 update
            __eso_opti_deploy update
        case 5 uninstall remove
            __eso_opti_uninstall
        case 6 probe hw
            __eso_opti_probe_hw
            __eso_opti_print_hw
            echo "Recommended tier: $__eso_hw_rec_tier"
        case q quit ''
            __eso_opti_log "Exited without changes."
            return 0
        case '*'
            __eso_opti_err "Invalid selection: $choice"
            return 1
    end
end

if not status is-interactive
    setup_eso_optiscaler $argv
end

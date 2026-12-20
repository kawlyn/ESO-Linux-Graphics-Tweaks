#!/usr/bin/env fish
# ==============================================================================
# Elder Scrolls Online (Steam / Proton) — Combined OptiScaler + ReShade Stack
# ==============================================================================
# What is this file?
#   The all-in-one zero-flag Fish orchestrator that combines:
#     1. `setup_eso_optiscaler.fish` (OptiScaler + hardware probe & profiles)
#     2. `setup_eso_reshade.fish`    (ReShade 6.x + kawlyn / kawlyn_lite / Grey)
#
# Why run them through this combined script?
#   Order matters! Installing OptiScaler FIRST creates `dxgi.dll -> OptiScaler.dll`,
#   so when ReShade runs SECOND it automatically detects OptiScaler and installs
#   `ReShade64.dll` instead of overwriting `dxgi.dll`.
#
#   On Tier 1 (Handheld / Legion Go / Steam Deck), it defaults to ReShade-only
#   using `kawlyn_lite.ini` (skipping OptiScaler's DX11->DX12 interop overhead).
#
# How to use it:
#   fish setup_eso_visuals.fish            # Interactive menu (zero flags)
#   fish setup_eso_visuals.fish install    # Probe hardware + install full stack
#   fish setup_eso_visuals.fish verify     # Verify both OptiScaler and ReShade
#   fish setup_eso_visuals.fish update     # Update both OptiScaler and ReShade
#   fish setup_eso_visuals.fish uninstall  # Uninstall both cleanly
#   fish setup_eso_visuals.fish launch     # Print Steam launch options
# ==============================================================================

function __eso_vis_log --description "Print info message"
    set_color cyan
    printf "[INFO] "
    set_color normal
    echo $argv
end

function __eso_vis_ok --description "Print success message"
    set_color green
    printf "[ OK ] "
    set_color normal
    echo $argv
end

function __eso_vis_warn --description "Print warning message"
    set_color yellow
    printf "[WARN] "
    set_color normal
    echo $argv
end

function __eso_vis_err --description "Print error message"
    set_color red
    printf "[ERR ] "
    set_color normal
    echo $argv >&2
end

function __eso_vis_confirm --description "Prompt user for y/N confirmation"
    set -l prompt_msg $argv[1]
    read -l -P "$prompt_msg [y/N]: " reply
    switch (string lower -- (string trim -- "$reply"))
        case y yes
            return 0
        case '*'
            return 1
    end
end

function __eso_vis_script_dir --description "Resolve directory containing this script"
    # `status filename` returns the path to the current Fish script file.
    # Bash/sh note: Replaces `dirname "$(readlink -f "${BASH_SOURCE[0]}")"`.
    dirname (realpath (status filename))
end

function __eso_vis_check_siblings --description "Verify sibling scripts exist next to this file"
    set -l dir (__eso_vis_script_dir)
    if not test -f "$dir/setup_eso_optiscaler.fish"
        __eso_vis_err "Missing sibling script: $dir/setup_eso_optiscaler.fish"
        return 1
    end
    if not test -f "$dir/setup_eso_reshade.fish"
        __eso_vis_err "Missing sibling script: $dir/setup_eso_reshade.fish"
        return 1
    end
    return 0
end

function __eso_vis_find_eso --description "Quick read-only ESO client locator for post-install preset selection"
    set -l rel "steamapps/common/Zenimax Online/The Elder Scrolls Online/game/client"
    for root in "$HOME/.local/share/Steam" "$HOME/.steam/steam" "$HOME/.var/app/com.valvesoftware.Steam/.local/share/Steam"
        if test -f "$root/$rel/eso64.exe"
            echo "$root/$rel"
            return 0
        end
        set -l vdf "$root/steamapps/libraryfolders.vdf"
        if test -f "$vdf"
            for line in (cat "$vdf")
                set -l match (string match -r '^\s*"path"\s+"([^"]+)"' -- "$line")
                if test (count $match) -ge 2
                    set -l lib_path (string replace -a '\\\\' '/' -- "$match[2]")
                    if test -f "$lib_path/$rel/eso64.exe"
                        echo "$lib_path/$rel"
                        return 0
                    end
                end
            end
        end
    end
    return 1
end

function __eso_vis_install --description "Guided combined stack installer"
    set -l dir (__eso_vis_script_dir)
    set -l opti_script "$dir/setup_eso_optiscaler.fish"
    set -l reshade_script "$dir/setup_eso_reshade.fish"

    echo ""
    set_color --bold
    echo "=== Combined ESO Visuals Stack Installer (OptiScaler + ReShade) ==="
    set_color normal

    # Run the read-only hardware probe from setup_eso_optiscaler.fish
    set -l probe_out (fish "$opti_script" probe)
    printf "%s\n" $probe_out
    set -l rec (string match -r 'Recommended tier:\s*([1-3])' -- (string join \n $probe_out))[2]
    if test -z "$rec"
        set rec 2
    end

    echo ""
    set_color --bold
    echo "Choose your Combined Stack Profile (recommended: [$rec]):"
    set_color normal
    echo "  1) Handheld / Lite   ReShade (kawlyn_lite.ini) ONLY — no OptiScaler by default (Legion Go / Steam Deck)"
    echo "  2) Balanced (Mid)    OptiScaler (1.0x, FSR 4 on RDNA 4 / XeSS) + ReShade (kawlyn.ini) (8 GB / 3K ultrawide)"
    echo "  3) Ultra (High-End)  OptiScaler (1.25x supersampling) + ReShade (kawlyn.ini) (12-16 GB+ GPUs)"
    echo ""

    read -l -P "Select stack profile [1-3, Enter = $rec]: " tier
    set tier (string trim -- "$tier")
    if test -z "$tier"
        set tier $rec
    end
    if not contains -- "$tier" 1 2 3
        __eso_vis_err "Invalid selection: $tier"
        return 1
    end

    # Decide whether OptiScaler should be installed
    set -l run_opti 1
    if test "$tier" = 1
        set run_opti 0
        __eso_vis_log "Tier 1 selected: skipping OptiScaler by default to avoid DX11->DX12 overhead on handheld/iGPU."
        if __eso_vis_confirm "Do you still want to install OptiScaler in Performance mode?"
            set run_opti 1
        end
    end

    # Step 1: Install OptiScaler FIRST (so ReShade auto-detects it and targets ReShade64.dll)
    if test $run_opti -eq 1
        __eso_vis_log "Step 1/2: Installing OptiScaler..."
        fish "$opti_script" install; or begin
            __eso_vis_err "OptiScaler installation did not complete. Stopping before ReShade."
            return 1
        end
    end

    # Step 2: Install ReShade SECOND
    __eso_vis_log "Step 2/2: Installing ReShade + presets..."
    fish "$reshade_script" install; or return 1

    # On Tier 1, switch default ReShade PresetPath to kawlyn_lite.ini
    if test "$tier" = 1
        set -l eso_dir (__eso_vis_find_eso)
        if test -n "$eso_dir" -a -f "$eso_dir/ReShade.ini" -a -f "$eso_dir/kawlyn_lite.ini"
            sed -i 's|^PresetPath=.*|PresetPath=.\\kawlyn_lite.ini|' "$eso_dir/ReShade.ini"
            __eso_vis_ok "Set Tier 1 default ReShade preset to kawlyn_lite.ini in ReShade.ini."
        end
    end

    echo ""
    __eso_vis_ok "Combined ESO Visuals stack setup complete!"
    echo "  Hotkeys: F12 = OptiScaler (if installed) | F10 = ReShade"
    echo ""
    return 0
end

function setup_eso_visuals --description "Combined OptiScaler + ReShade manager for ESO (Steam / Proton)"
    __eso_vis_check_siblings; or return 1
    set -l dir (__eso_vis_script_dir)
    set -l opti_script "$dir/setup_eso_optiscaler.fish"
    set -l reshade_script "$dir/setup_eso_reshade.fish"

    if test (count $argv) -ge 1
        switch (string lower -- $argv[1])
            case launch options launch-options
                fish "$opti_script" launch
                return $status
            case probe hw hardware
                fish "$opti_script" probe
                return $status
            case install
                __eso_vis_install
                return $status
            case verify check status
                fish "$opti_script" verify
                fish "$reshade_script" verify
                return 0
            case update upgrade
                __eso_vis_log "Updating OptiScaler (if installed)..."
                fish "$opti_script" update
                __eso_vis_log "Updating ReShade + presets..."
                fish "$reshade_script" update
                return 0
            case uninstall remove
                # Remove ReShade first, then OptiScaler
                fish "$reshade_script" uninstall
                fish "$opti_script" uninstall
                return 0
            case '*'
                __eso_vis_err "Unknown action: $argv[1]"
                echo "Valid actions: launch | probe | install | verify | update | uninstall"
                return 1
        end
    end

    # Default zero-flag menu
    echo ""
    set_color --bold
    echo "=== Elder Scrolls Online (Steam / Proton) Visuals Stack Manager ==="
    set_color normal
    echo "    (Combines OptiScaler + ReShade with Hardware Probe & Profiles)"
    echo ""
    echo "  1) Launch Options   Show Steam launch options & hotkeys (F12 / F10)"
    echo "  2) Install          Probe hardware, pick tier, install OptiScaler + ReShade"
    echo "  3) Verify           Check both OptiScaler and ReShade installations"
    echo "  4) Update           Update both OptiScaler and ReShade"
    echo "  5) Uninstall        Remove both ReShade and OptiScaler cleanly"
    echo "  6) Hardware Probe   Show detected GPU / VRAM / recommended tier"
    echo "  q) Quit"
    echo ""
    read -l -P "Select an action [1-6, q]: " choice
    switch (string lower -- (string trim -- "$choice"))
        case 1 launch options
            fish "$opti_script" launch
        case 2 install
            __eso_vis_install
        case 3 verify check
            fish "$opti_script" verify
            fish "$reshade_script" verify
        case 4 update
            fish "$opti_script" update
            fish "$reshade_script" update
        case 5 uninstall remove
            fish "$reshade_script" uninstall
            fish "$opti_script" uninstall
        case 6 probe hw
            fish "$opti_script" probe
        case q quit ''
            __eso_vis_log "Exited without changes."
            return 0
        case '*'
            __eso_vis_err "Invalid selection: $choice"
            return 1
    end
end

if not status is-interactive
    setup_eso_visuals $argv
end

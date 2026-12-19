#!/usr/bin/env fish
# ==============================================================================
# Elder Scrolls Online (Steam / Proton) — ReShade + Grey's Preset Manager
# ==============================================================================
# Zero-flag native Fish function/script. Running it with no arguments opens a
# menu for: Launch Options, Install, Verify, Update, and Uninstall.
#
# ------------------------------------------------------------------------------
# STEAM LAUNCH OPTIONS & INSTRUCTIONS
# ------------------------------------------------------------------------------
# 1. Open Steam and go to your Library.
# 2. Right-click "The Elder Scrolls Online" -> Properties -> General.
# 3. Paste the following line into "Launch Options":
#
#    WINEDLLOVERRIDES="d3dcompiler_47=n;dxgi=n,b" %command%
#
#    What this does:
#      - d3dcompiler_47=n   Forces Proton to use native 64-bit d3dcompiler_47.dll
#                           so ReShade can compile .fx shaders properly.
#      - dxgi=n,b           Loads ReShade's dxgi.dll first (native), then falls
#                           back to Wine's builtin DXGI if needed.
#
# 4. Launch ESO, wait until loaded in-game, and press Home (or F2 / Pos1) to
#    open the ReShade overlay.
# 5. Select "Grey.ini" from the preset dropdown and enable Performance Mode.
# ------------------------------------------------------------------------------

set -g __eso_reshade_launch_opts 'WINEDLLOVERRIDES="d3dcompiler_47=n;dxgi=n,b" %command%'
set -g __eso_reshade_grey_repo "https://github.com/IamGreyWolf/GreysESOReshadePreset.git"
set -g __eso_reshade_d3d_url "https://lutris.net/files/tools/dll/d3dcompiler_47.dll"
set -g __eso_reshade_managed_items dxgi.dll ReShade.ini Grey.ini reshade-shaders

function __eso_reshade_log --description "Print an info message"
    set_color cyan
    printf "[INFO] "
    set_color normal
    echo $argv
end

function __eso_reshade_ok --description "Print a success message"
    set_color green
    printf "[ OK ] "
    set_color normal
    echo $argv
end

function __eso_reshade_warn --description "Print a warning message"
    set_color yellow
    printf "[WARN] "
    set_color normal
    echo $argv
end

function __eso_reshade_err --description "Print an error message"
    set_color red
    printf "[ERR ] "
    set_color normal
    echo $argv >&2
end

function __eso_reshade_check_deps --description "Verify required CLI tools exist"
    set -l required curl git 7z unzip
    set -l missing
    for cmd in $required
        if not command -q $cmd
            set -a missing $cmd
        end
    end

    if test (count $missing) -gt 0
        __eso_reshade_err "Missing required tools: "(string join ", " $missing)
        echo "On CachyOS / Arch Linux, install them with:"
        echo "  sudo pacman -S curl git p7zip unzip"
        return 1
    end
    return 0
end

function __eso_reshade_find_steam_roots --description "Discover Steam root directories"
    set -l candidates \
        "$HOME/.local/share/Steam" \
        "$HOME/.steam/steam" \
        "$HOME/.var/app/com.valvesoftware.Steam/.local/share/Steam"

    set -l found
    for dir in $candidates
        if test -d "$dir/steamapps"
            set -l real (realpath "$dir")
            if not contains -- "$real" $found
                set -a found "$real"
            end
        end
    end

    printf "%s\n" $found
end

function __eso_reshade_find_libraries --description "Collect all Steam library paths from libraryfolders.vdf"
    set -l roots (__eso_reshade_find_steam_roots)
    set -l libraries

    for root in $roots
        if not contains -- "$root" $libraries
            set -a libraries "$root"
        end
        set -l vdf "$root/steamapps/libraryfolders.vdf"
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

    printf "%s\n" $libraries
end

function __eso_reshade_locate_eso --description "Locate eso64.exe directory (auto-detect or prompt)"
    set -l rel_path "steamapps/common/Zenimax Online/The Elder Scrolls Online/game/client"
    set -l libraries (__eso_reshade_find_libraries)

    for lib in $libraries
        set -l candidate "$lib/$rel_path"
        if test -f "$candidate/eso64.exe"
            echo "$candidate"
            return 0
        end
    end

    __eso_reshade_warn "Could not auto-detect eso64.exe in standard Steam library locations." >&2
    read -l -P "Enter the full path to the folder containing eso64.exe (or leave blank to abort): " eso_dir
    set eso_dir (string trim -- "$eso_dir")
    if test -z "$eso_dir"
        __eso_reshade_err "Aborted by user."
        return 1
    end
    if not test -f "$eso_dir/eso64.exe"
        __eso_reshade_err "eso64.exe not found in: $eso_dir"
        return 1
    end
    echo "$eso_dir"
    return 0
end

function __eso_reshade_confirm --description "Prompt user for y/N confirmation"
    set -l prompt_msg $argv[1]
    read -l -P "$prompt_msg [y/N]: " reply
    switch (string lower -- (string trim -- "$reply"))
        case y yes
            return 0
        case '*'
            return 1
    end
end

function __eso_reshade_cleanup --description "Remove temporary staging directory"
    set -l stage_dir $argv[1]
    if test -n "$stage_dir" -a -d "$stage_dir"
        rm -rf -- "$stage_dir"
    end
end

function __eso_reshade_backup --description "Back up existing managed ReShade/Grey files"
    set -l eso_dir $argv[1]
    set -l timestamp (date +"%Y%m%d_%H%M%S")
    set -l backup_dir "$eso_dir/reshade_backup_$timestamp"
    set -l backed_up 0

    for item in $__eso_reshade_managed_items
        if test -e "$eso_dir/$item"
            if test $backed_up -eq 0
                mkdir -p -- "$backup_dir"
                set backed_up 1
            end
            cp -a -- "$eso_dir/$item" "$backup_dir/"
        end
    end

    if test $backed_up -eq 1
        echo "$backup_dir"
        return 0
    end
    return 1
end

function __eso_reshade_print_launch_options --description "Display Steam launch options and setup instructions"
    echo ""
    set_color --bold
    echo "=== Steam Launch Options ==="
    set_color normal
    echo ""
    echo "1. Open Steam -> Library."
    echo "2. Right-click 'The Elder Scrolls Online' -> Properties -> General."
    echo "3. Set Launch Options to:"
    echo ""
    set_color green
    echo "   $__eso_reshade_launch_opts"
    set_color normal
    echo ""
    echo "4. Launch ESO, wait until loaded in-game, then press Home (or F2 / Pos1)."
    echo "5. Select Grey.ini from the preset dropdown and enable Performance Mode."
    echo ""
    echo "If shaders fail to compile under Proton, run:"
    echo "   protontricks 306130 d3dcompiler_47"
    echo ""
end

function __eso_reshade_deploy --description "Shared install/update workflow"
    set -l mode $argv[1] # install | update
    echo ""
    set_color --bold
    if test "$mode" = update
        echo "=== Update ReShade + Grey's ESO Preset ==="
    else
        echo "=== Install ReShade + Grey's ESO Preset ==="
    end
    set_color normal
    echo ""

    # 1. Pre-flight dependency checks
    __eso_reshade_check_deps; or return 1
    __eso_reshade_ok "All required dependencies are installed."

    # 2. Locate ESO Steam install
    __eso_reshade_log "Searching Steam libraries for The Elder Scrolls Online (eso64.exe)..."
    set -l eso_dir (__eso_reshade_locate_eso); or return 1
    __eso_reshade_ok "Found ESO client: $eso_dir"

    # 3. Create isolated staging directory
    set -l stage_dir (mktemp -d -t eso-reshade-XXXXXX)
    if test $status -ne 0 -o -z "$stage_dir"
        __eso_reshade_err "Failed to create temporary staging directory."
        return 1
    end
    __eso_reshade_log "Using isolated staging directory: $stage_dir"

    # 4. Fetch latest ReShade (non-addon) and extract ReShade64.dll -> dxgi.dll
    __eso_reshade_log "Fetching latest ReShade release URL from https://reshade.me ..."
    set -l reshade_html (curl -fsSL --max-time 30 "https://reshade.me" 2>/dev/null)
    set -l reshade_rel (string match -r '/downloads/ReShade_Setup_[0-9.]+\.exe' -- "$reshade_html" | head -n 1)

    if test -z "$reshade_rel"
        __eso_reshade_err "Could not parse the latest ReShade download URL from https://reshade.me."
        __eso_reshade_cleanup "$stage_dir"
        return 1
    end

    set -l reshade_url "https://reshade.me$reshade_rel"
    set -l reshade_exe "$stage_dir/ReShade_Setup.exe"
    __eso_reshade_log "Downloading $reshade_url ..."
    if not curl -fL --progress-bar -o "$reshade_exe" "$reshade_url"
        __eso_reshade_err "Failed to download ReShade installer."
        __eso_reshade_cleanup "$stage_dir"
        return 1
    end

    mkdir -p "$stage_dir/reshade_extract"
    if not 7z x -y "$reshade_exe" -o"$stage_dir/reshade_extract" ReShade64.dll >/dev/null
        __eso_reshade_err "Failed to extract ReShade64.dll from $reshade_exe."
        __eso_reshade_cleanup "$stage_dir"
        return 1
    end

    if not test -s "$stage_dir/reshade_extract/ReShade64.dll"
        __eso_reshade_err "Extracted ReShade64.dll is missing or empty."
        __eso_reshade_cleanup "$stage_dir"
        return 1
    end
    cp -- "$stage_dir/reshade_extract/ReShade64.dll" "$stage_dir/dxgi.dll"
    __eso_reshade_ok "Prepared latest ReShade DLL (dxgi.dll): $reshade_rel"

    # 5. Ensure d3dcompiler_47.dll (required by Proton/Wine to compile ReShade shaders)
    set -l d3d_source ""
    set -l d3d_target "$stage_dir/d3dcompiler_47.dll"

    if test -s "$eso_dir/d3dcompiler_47.dll" -a "$mode" != update
        set d3d_source "existing"
        __eso_reshade_ok "Existing d3dcompiler_47.dll found in ESO client folder (will keep)."
    else
        __eso_reshade_log "Downloading 64-bit d3dcompiler_47.dll for Proton shader compilation..."
        if curl -fL --progress-bar -o "$d3d_target" "$__eso_reshade_d3d_url"; and test -s "$d3d_target"
            set d3d_source "downloaded"
            __eso_reshade_ok "Downloaded d3dcompiler_47.dll."
        else
            if test -s "$eso_dir/d3dcompiler_47.dll"
                __eso_reshade_warn "Could not download updated d3dcompiler_47.dll; keeping existing copy."
                set d3d_source "existing"
            else
                __eso_reshade_warn "Could not download d3dcompiler_47.dll from $__eso_reshade_d3d_url."
                __eso_reshade_warn "You can install it later via protontricks (protontricks 306130 d3dcompiler_47)."
            end
            rm -f -- "$d3d_target"
        end
    end

    # 6. Fetch Grey's ESO ReShade Preset & shader pack
    set -l grey_dir "$stage_dir/GreysESOReshadePreset"
    __eso_reshade_log "Cloning Grey's ESO ReShade Preset from GitHub..."
    if not git clone --depth 1 "$__eso_reshade_grey_repo" "$grey_dir"
        __eso_reshade_err "Failed to clone $__eso_reshade_grey_repo."
        __eso_reshade_cleanup "$stage_dir"
        return 1
    end

    # Locate the active preset directory (repo nests files under e.g. ReshadeVersion5.9.2/)
    set -l grey_payload_dir ""
    if test -e "$grey_dir/Grey.ini" -a -e "$grey_dir/ReShade.ini" -a -d "$grey_dir/reshade-shaders"
        set grey_payload_dir "$grey_dir"
    else
        set -l candidates
        for subdir in (find "$grey_dir" -mindepth 1 -maxdepth 2 -type d ! -name '*OLD*' ! -path '*/.git*' | sort -V)
            if test -e "$subdir/Grey.ini" -a -e "$subdir/ReShade.ini" -a -d "$subdir/reshade-shaders"
                set -a candidates "$subdir"
            end
        end
        if test (count $candidates) -gt 0
            set grey_payload_dir "$candidates[-1]"
        end
    end

    if test -z "$grey_payload_dir"
        __eso_reshade_err "Could not find Grey.ini, ReShade.ini, and reshade-shaders/ in the cloned repo. Aborting safely."
        __eso_reshade_cleanup "$stage_dir"
        return 1
    end

    set -l grey_label (string replace "$grey_dir/" "" -- "$grey_payload_dir")
    if test "$grey_label" = "$grey_dir"
        set grey_label "root"
    end
    __eso_reshade_ok "Cloned Grey's ESO ReShade Preset successfully (using: $grey_label)."

    # 7. Confirm before touching the game directory
    echo ""
    set_color --bold
    echo (string upper -- (string sub -l 1 -- "$mode"))(string sub -s 2 -- "$mode")" Plan:"
    set_color normal
    echo "  Target directory : $eso_dir"
    echo "  Files to deploy  :"
    echo "    - dxgi.dll ($reshade_rel)"
    if test "$d3d_source" = downloaded
        echo "    - d3dcompiler_47.dll"
    end
    echo "    - Grey.ini ($grey_label)"
    echo "    - ReShade.ini ($grey_label)"
    echo "    - reshade-shaders/ ($grey_label)"
    echo "  Note: Any existing copies of these files will be backed up first."
    echo ""

    if not __eso_reshade_confirm "Proceed with $mode into your ESO client folder?"
        __eso_reshade_warn (string upper -- (string sub -l 1 -- "$mode"))(string sub -s 2 -- "$mode")" cancelled. No game files were modified."
        __eso_reshade_cleanup "$stage_dir"
        return 0
    end

    # 8. Back up any existing ReShade / Grey files before overwriting
    set -l backup_dir (__eso_reshade_backup "$eso_dir")
    if test $status -eq 0 -a -n "$backup_dir"
        __eso_reshade_ok "Backed up existing files to: $backup_dir"
    end

    # 9. Deploy files into ESO client directory
    __eso_reshade_log "Deploying ReShade and Grey shader pack..."
    cp -f -- "$stage_dir/dxgi.dll" "$eso_dir/dxgi.dll"; or begin
        __eso_reshade_err "Failed to copy dxgi.dll"
        __eso_reshade_cleanup "$stage_dir"
        return 1
    end

    if test "$d3d_source" = downloaded
        cp -f -- "$d3d_target" "$eso_dir/d3dcompiler_47.dll"; or begin
            __eso_reshade_err "Failed to copy d3dcompiler_47.dll"
            __eso_reshade_cleanup "$stage_dir"
            return 1
        end
    end

    for item in Grey.ini ReShade.ini
        cp -f -- "$grey_payload_dir/$item" "$eso_dir/$item"; or begin
            __eso_reshade_err "Failed to copy $item"
            __eso_reshade_cleanup "$stage_dir"
            return 1
        end
    end

    if test -d "$eso_dir/reshade-shaders"
        rm -rf -- "$eso_dir/reshade-shaders"
    end
    cp -a -- "$grey_payload_dir/reshade-shaders" "$eso_dir/reshade-shaders"; or begin
        __eso_reshade_err "Failed to copy reshade-shaders/"
        __eso_reshade_cleanup "$stage_dir"
        return 1
    end

    # 10. Clean up staging directory
    __eso_reshade_cleanup "$stage_dir"

    echo ""
    if test "$mode" = update
        __eso_reshade_ok "ReShade + Grey's ESO ReShade Preset updated successfully!"
    else
        __eso_reshade_ok "ReShade + Grey's ESO ReShade Preset installed successfully!"
    end
    if test -n "$backup_dir"
        echo "  Rollback backup: $backup_dir"
    end
    __eso_reshade_print_launch_options
    return 0
end

function __eso_reshade_verify --description "Verify ReShade + Grey preset installation status"
    echo ""
    set_color --bold
    echo "=== Verify ESO ReShade + Grey Preset ==="
    set_color normal
    echo ""

    set -l eso_dir (__eso_reshade_locate_eso); or return 1
    __eso_reshade_ok "ESO client found: $eso_dir"
    echo ""

    set -l ok_count 0
    set -l checks dxgi.dll d3dcompiler_47.dll Grey.ini ReShade.ini reshade-shaders
    set -l total (count $checks)

    for item in $checks
        set -l path "$eso_dir/$item"
        if test -d "$path"
            set -l fx_count (find "$path" -type f -name '*.fx' 2>/dev/null | count)
            if test $fx_count -gt 0
                __eso_reshade_ok "$item/ present ($fx_count .fx shader files)"
                set ok_count (math $ok_count + 1)
            else
                __eso_reshade_warn "$item/ exists, but contains no .fx shader files"
            end
        else if test -s "$path"
            set -l size (stat -c '%s' "$path" 2>/dev/null)
            __eso_reshade_ok "$item present ($size bytes)"
            set ok_count (math $ok_count + 1)
        else if test -e "$path"
            __eso_reshade_warn "$item exists but is empty"
        else
            __eso_reshade_err "$item MISSING"
        end
    end

    # Check for any leftover backups
    set -l backups (find "$eso_dir" -maxdepth 1 -type d -name 'reshade_backup_*' 2>/dev/null | sort)
    if test (count $backups) -gt 0
        echo ""
        __eso_reshade_log "Found "(count $backups)" backup folder(s):"
        for b in $backups
            echo "  - $b"
        end
    end

    echo ""
    if test $ok_count -eq $total
        __eso_reshade_ok "Verification passed ($ok_count/$total checks OK)."
    else
        __eso_reshade_warn "Verification incomplete ($ok_count/$total checks OK)."
    end
    echo ""
    __eso_reshade_print_launch_options
    return 0
end

function __eso_reshade_uninstall --description "Remove ReShade + Grey preset from ESO client folder"
    echo ""
    set_color --bold
    echo "=== Uninstall ReShade + Grey's ESO Preset ==="
    set_color normal
    echo ""

    set -l eso_dir (__eso_reshade_locate_eso); or return 1
    __eso_reshade_ok "ESO client found: $eso_dir"

    set -l to_remove
    for item in $__eso_reshade_managed_items d3dcompiler_47.dll ReShade.log ReShadePreset.ini
        if test -e "$eso_dir/$item"
            set -a to_remove "$item"
        end
    end

    if test (count $to_remove) -eq 0
        __eso_reshade_ok "Nothing to remove — no ReShade or Grey preset files found."
        echo ""
        return 0
    end

    echo ""
    echo "The following items will be removed from:"
    echo "  $eso_dir"
    for item in $to_remove
        echo "  - $item"
    end
    echo ""

    set -l do_backup 0
    if __eso_reshade_confirm "Back up these files before uninstalling?"
        set do_backup 1
    end

    if not __eso_reshade_confirm "Proceed with uninstall?"
        __eso_reshade_warn "Uninstall cancelled. No files were removed."
        return 0
    end

    if test "$do_backup" = 1
        set -l timestamp (date +"%Y%m%d_%H%M%S")
        set -l backup_dir "$eso_dir/reshade_backup_uninstall_$timestamp"
        mkdir -p -- "$backup_dir"
        for item in $to_remove
            cp -a -- "$eso_dir/$item" "$backup_dir/"
        end
        __eso_reshade_ok "Saved backup to: $backup_dir"
    end

    for item in $to_remove
        rm -rf -- "$eso_dir/$item"
    end

    echo ""
    __eso_reshade_ok "Uninstalled ReShade + Grey preset files from ESO client folder."
    echo "Remember to clear your Steam Launch Options if you no longer need them:"
    echo "  Steam -> The Elder Scrolls Online -> Properties -> General -> Launch Options"
    echo ""
    return 0
end

function setup_eso_reshade --description "Manage ReShade + Grey's ESO Preset for Steam/Proton"
    # Optional direct action argument (launch | install | verify | update | uninstall)
    if test (count $argv) -ge 1
        switch (string lower -- $argv[1])
            case launch options launch-options
                __eso_reshade_print_launch_options
                return $status
            case install
                __eso_reshade_deploy install
                return $status
            case verify check status
                __eso_reshade_verify
                return $status
            case update upgrade
                __eso_reshade_deploy update
                return $status
            case uninstall remove
                __eso_reshade_uninstall
                return $status
            case '*'
                __eso_reshade_err "Unknown action: $argv[1]"
                echo "Valid actions: launch | install | verify | update | uninstall"
                return 1
        end
    end

    # Default zero-flag behavior: show menu with all actions
    echo ""
    set_color --bold
    echo "=== Elder Scrolls Online (Steam / Proton) ReShade + Grey Preset ==="
    set_color normal
    echo ""
    echo "  1) Launch Options   Show Steam launch options & instructions"
    echo "  2) Install          Install ReShade + Grey shader pack"
    echo "  3) Verify           Check installed files & shader count"
    echo "  4) Update           Update ReShade + Grey shader pack"
    echo "  5) Uninstall        Remove ReShade + Grey shader pack"
    echo "  q) Quit"
    echo ""
    read -l -P "Select an action [1-5, q]: " choice
    switch (string lower -- (string trim -- "$choice"))
        case 1 launch options
            __eso_reshade_print_launch_options
        case 2 install
            __eso_reshade_deploy install
        case 3 verify check
            __eso_reshade_verify
        case 4 update
            __eso_reshade_deploy update
        case 5 uninstall remove
            __eso_reshade_uninstall
        case q quit ''
            __eso_reshade_log "Exited without changes."
            return 0
        case '*'
            __eso_reshade_err "Invalid selection: $choice"
            return 1
    end
end

# Auto-run when executed directly (non-interactive), but not when autoloaded as a Fish function
if not status is-interactive
    setup_eso_reshade $argv
end

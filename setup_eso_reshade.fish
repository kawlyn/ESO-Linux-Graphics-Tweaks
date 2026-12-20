#!/usr/bin/env fish
# ==============================================================================
# Elder Scrolls Online (Steam / Proton) — ReShade + Grey's Preset Manager
# ==============================================================================
# What is this file?
#   This is a Fish shell script. It installs, checks, updates, and removes
#   ReShade and Grey's ESO ReShade Preset for The Elder Scrolls Online on Linux
#   (running through Steam and Proton).
#
# How to use it:
#   Run it with NO flags (zero-flag design). It shows a simple menu:
#     fish setup_eso_reshade.fish
#
#   The menu has 5 options:
#     1) Launch Options   2) Install   3) Verify   4) Update   5) Uninstall
#
#   You can also pass one word to skip the menu:
#     fish setup_eso_reshade.fish verify
#
# ------------------------------------------------------------------------------
# Reading tip for Fish beginners (coming from Bash or sh)
# ------------------------------------------------------------------------------
#   Fish is NOT compatible with Bash or POSIX sh. Here are the biggest changes:
#     - Variables:   Fish uses `set -l name value` (local) or `set -g name value`
#                    (global). Bash uses `local name=value` or `name=value`.
#     - Blocks:      Fish ends every block (`if`, `for`, `switch`, `function`,
#                    `begin`) with the word `end`. Bash uses `fi`, `done`,
#                    `esac`, and `}`.
#     - Subshells:   Fish uses `(command)` for command output.
#                    Bash uses `$(command)` or backticks `` `command` ``.
#     - Arguments:   Fish uses `$argv[1]`, `$argv[2]`, ... (starts at 1!).
#                    Bash uses `$1`, `$2`, ... and arrays start at 0.
#     - Exit code:   Fish uses `$status`. Bash uses `$?`.
#     - Strings:     Fish has a built-in `string` tool (no need for `sed`/`tr`).
#     - No quoting   In Fish, `$var` does NOT split on spaces automatically.
#       surprises:   A list is a real list, not one big string.
#
# ------------------------------------------------------------------------------
# STEAM LAUNCH OPTIONS & SETUP INSTRUCTIONS
# ------------------------------------------------------------------------------
# 1. Open Steam and go to your Library.
# 2. Right-click "The Elder Scrolls Online" -> Properties -> General.
# 3. Paste this exact line into "Launch Options":
#
#    WINEDLLOVERRIDES="d3dcompiler_47=n;dxgi=n,b" %command%
#
#    What this line means:
#      - d3dcompiler_47=n   Tells Proton to use the native Windows file
#                           `d3dcompiler_47.dll`. ReShade needs this to compile
#                           shader files (.fx) without errors.
#      - dxgi=n,b           Tells Proton to load ReShade's `dxgi.dll` first
#                           (n = native). If missing, use Wine's built-in
#                           version (b = builtin).
#      - %command%          Steam replaces this with the real game command.
#
# 4. Start ESO and wait until your character is loaded in the game.
# 5. Press F10 (KeyOverlay=121 in ReShade.ini) to open the ReShade menu.
# 6. Default preset is "kawlyn.ini" (you can switch to "Grey.ini" in the dropdown).
# ------------------------------------------------------------------------------

# ------------------------------------------------------------------------------
# Global settings (shared by all functions in this file)
# ------------------------------------------------------------------------------
# Bash/sh note:
#   In Bash you would write:  LAUNCH_OPTS='...'
#   In Fish you write:        set -g name value
#   `-g` means "global" (visible inside every function in this script).
#   Single quotes '...' keep text literal. Nothing inside is expanded.
set -g __eso_reshade_launch_opts 'WINEDLLOVERRIDES="d3dcompiler_47=n;dxgi=n,b" %command%'
set -g __eso_reshade_grey_repo "https://github.com/kawlyn/GreysESOReshadePreset.git"
set -g __eso_reshade_d3d_url "https://lutris.net/files/tools/dll/d3dcompiler_47.dll"

# A list of the core config/shader items that this script installs, backs up, and removes.
# The ReShade DLL name (`dxgi.dll` or `ReShade64.dll`) is added dynamically at runtime
# so we never overwrite a symlinked `dxgi.dll -> OptiScaler.dll` setup.
# Bash/sh note:
#   In Bash, lists need parentheses:  MANAGED=(ReShade.ini Grey.ini ...)
#   In Fish, every variable is ALREADY a list. Just separate items with spaces.
set -g __eso_reshade_managed_items ReShade.ini Grey.ini kawlyn.ini kawlyn_lite.ini reshade-shaders

function __eso_reshade_is_optiscaler --description "Return 0 if OptiScaler is detected in the ESO client dir"
    set -l eso_dir $argv[1]
    # `test -L` checks if a file is a symlink (symbolic link).
    # Bash/sh note: Same as `[ -L "$eso_dir/dxgi.dll" ] || [ -f "$eso_dir/OptiScaler.dll" ]`.
    if test -L "$eso_dir/dxgi.dll"; or test -f "$eso_dir/OptiScaler.dll"
        return 0
    end
    return 1
end

function __eso_reshade_dll_name --description "Return target ReShade DLL name (ReShade64.dll for OptiScaler, else dxgi.dll)"
    set -l eso_dir $argv[1]
    if __eso_reshade_is_optiscaler "$eso_dir"
        echo "ReShade64.dll"
    else
        echo "dxgi.dll"
    end
end

# ==============================================================================
# Helper functions for colored messages
# ==============================================================================
# Bash/sh note:
#   In Bash you write:  log() { echo "$@"; }
#   In Fish you write:  function log ... end
#   `--description` adds a short help text that Fish shows in autocomplete.
#   Inside a function, `$argv` holds all arguments passed to it (like `$@`).
#   Names starting with `__` are a common convention for "private helper".

function __eso_reshade_log --description "Print an info message"
    # `set_color` is built into Fish. It replaces raw ANSI escape codes.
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
    # `>&2` sends the text to stderr (the error stream), same as in Bash/sh.
    echo $argv >&2
end

# ==============================================================================
# Check required programs before we start
# ==============================================================================
function __eso_reshade_check_deps --description "Verify required CLI tools exist"
    # `-l` means "local" (only exists inside this function).
    # Bash/sh note: `local required="curl git 7z unzip"`
    set -l required curl git 7z unzip
    # An empty list to collect any missing program names.
    set -l missing

    # Loop over every word in `$required`.
    # Bash/sh note: Bash uses `for cmd in "${required[@]}"; do ... done`.
    # Fish uses `for cmd in $required ... end`.
    for cmd in $required
        # `command -q` checks if a program exists quietly (no output).
        # Bash/sh note: In Bash/sh, you write `if ! command -v "$cmd" >/dev/null; then`.
        # Fish uses the word `not` instead of `!`.
        if not command -q $cmd
            # `set -a` appends one item to the end of a list.
            # Bash/sh note: Bash uses `missing+=("$cmd")`.
            set -a missing $cmd
        end
    end

    # `count $missing` returns how many items are in the list.
    # Bash/sh note: Bash uses `${#missing[@]}`.
    # `test` checks a condition. `-gt` means "greater than".
    # Bash/sh note: Fish does NOT have `[[ ... ]]`. Use `test` (or `[ ... ]`).
    if test (count $missing) -gt 0
        # `string join ", " $missing` turns the list into "a, b, c".
        # Notice how Fish puts the command output `(string ...)` directly next
        # to the quoted text with no space.
        __eso_reshade_err "Missing required tools: "(string join ", " $missing)
        echo "On CachyOS / Arch Linux, install them with:"
        echo "  sudo pacman -S curl git p7zip unzip"
        return 1
    end
    return 0
end

# ==============================================================================
# Find Steam folders on this computer
# ==============================================================================
function __eso_reshade_find_steam_roots --description "Discover Steam root directories"
    # A backslash `\` at the end of a line continues the command onto the next line.
    # This list checks:
    #   1. Normal Steam install
    #   2. Symlinked Steam folder
    #   3. Flatpak Steam install
    set -l candidates \
        "$HOME/.local/share/Steam" \
        "$HOME/.steam/steam" \
        "$HOME/.var/app/com.valvesoftware.Steam/.local/share/Steam"

    set -l found
    for dir in $candidates
        # `test -d` checks if a directory (folder) exists.
        if test -d "$dir/steamapps"
            # `realpath` resolves symlinks (shortcuts) to the real folder path.
            # Bash/sh note: `real=$(realpath "$dir")`
            set -l real (realpath "$dir")
            # `contains -- item $list` returns 0 (true) if the item is in the list.
            # `--` tells Fish: "options are finished; the next word is data."
            # This protects us if a folder name ever starts with `-`.
            # Bash/sh note: Bash has no simple built-in `contains` command.
            if not contains -- "$real" $found
                set -a found "$real"
            end
        end
    end

    # Print each item on its own line so the caller receives a clean list.
    printf "%s\n" $found
end

# ==============================================================================
# Read libraryfolders.vdf to find extra Steam game drives
# ==============================================================================
function __eso_reshade_find_libraries --description "Collect all Steam library paths from libraryfolders.vdf"
    # Call our helper function above and capture its output as a list.
    # In Fish, each output line becomes one item in `$roots`.
    set -l roots (__eso_reshade_find_steam_roots)
    set -l libraries

    for root in $roots
        if not contains -- "$root" $libraries
            set -a libraries "$root"
        end
        set -l vdf "$root/steamapps/libraryfolders.vdf"
        # `test -f` checks if a regular file exists.
        if test -f "$vdf"
            # Read the file line by line.
            for line in (cat "$vdf")
                # `string match -r` checks a regular expression (regex).
                # It matches lines like:   "path"    "/mnt/games/SteamLibrary"
                # If it matches, `$match` becomes a list:
                #   $match[1] = the whole matched text
                #   $match[2] = the text inside the parentheses (...)
                # Bash/sh note: In Bash, `BASH_REMATCH[1]` is the capture group
                # because Bash arrays start at 0. Fish arrays start at 1!
                set -l match (string match -r '^\s*"path"\s+"([^"]+)"' -- "$line")
                if test (count $match) -ge 2
                    # Replace escaped backslashes `\\` with forward slash `/`.
                    # `-a` means "replace ALL matches".
                    # Bash/sh note: Replaces `sed 's|\\\\|/|g'`.
                    set -l lib_path (string replace -a '\\\\' '/' -- "$match[2]")
                    # `; and` runs the second command ONLY if the first succeeded.
                    # Bash/sh note: Same as `&&` in Bash (Fish also supports `&&`,
                    # but `; and` is the classic Fish style).
                    if test -d "$lib_path/steamapps"; and not contains -- "$lib_path" $libraries
                        set -a libraries "$lib_path"
                    end
                end
            end
        end
    end

    printf "%s\n" $libraries
end

# ==============================================================================
# Locate the ESO game client folder (the folder with eso64.exe)
# ==============================================================================
function __eso_reshade_locate_eso --description "Locate eso64.exe directory (auto-detect or prompt)"
    set -l rel_path "steamapps/common/Zenimax Online/The Elder Scrolls Online/game/client"
    set -l libraries (__eso_reshade_find_libraries)

    for lib in $libraries
        set -l candidate "$lib/$rel_path"
        if test -f "$candidate/eso64.exe"
            # Print the path to stdout (so the caller can save it) and return 0 (OK).
            echo "$candidate"
            return 0
        end
    end

    # If auto-detect failed, print a warning to stderr (`>&2`).
    # Why stderr? Because stdout is used to return the folder path!
    __eso_reshade_warn "Could not auto-detect eso64.exe in standard Steam library locations." >&2
    # `read -l -P "prompt" var` asks the user to type something and saves it in `$var`.
    # `-l` makes it local. `-P` sets the prompt text.
    # Bash/sh note: Bash uses `read -r -p "prompt" var` (lowercase `-p`).
    read -l -P "Enter the full path to the folder containing eso64.exe (or leave blank to abort): " eso_dir
    # `string trim` removes spaces and newlines from the start and end.
    set eso_dir (string trim -- "$eso_dir")
    # `test -z` is true when a string is empty (length zero).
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

# ==============================================================================
# Ask a yes/no question (default is No for safety)
# ==============================================================================
function __eso_reshade_confirm --description "Prompt user for y/N confirmation"
    set -l prompt_msg $argv[1]
    read -l -P "$prompt_msg [y/N]: " reply
    # `switch` is Fish's version of Bash's `case`.
    # `string lower` turns "YES" or "Y" into "yes" or "y".
    # Bash/sh note:
    #   - Bash needs `;;` at the end of every branch and `esac` at the end.
    #   - Fish has NO `;;` and uses `end`.
    #   - Always quote `'*'` so Fish does not expand `*` into filenames!
    switch (string lower -- (string trim -- "$reply"))
        case y yes
            return 0
        case '*'
            return 1
    end
end

# ==============================================================================
# Delete our temporary download folder when we are done
# ==============================================================================
function __eso_reshade_cleanup --description "Remove temporary staging directory"
    set -l stage_dir $argv[1]
    # `test -n` means "not empty". `-a` means "AND".
    # Safety check: make sure `$stage_dir` is not empty AND really is a folder
    # before running `rm -rf`.
    if test -n "$stage_dir" -a -d "$stage_dir"
        rm -rf -- "$stage_dir"
    end
end

# ==============================================================================
# Back up existing ReShade / Grey files before changing anything
# ==============================================================================
function __eso_reshade_backup --description "Back up existing managed ReShade/Grey files"
    set -l eso_dir $argv[1]
    set -l dll_name (__eso_reshade_dll_name "$eso_dir")
    # Creates a sortable timestamp like: 20261219_165102
    set -l timestamp (date +"%Y%m%d_%H%M%S")
    set -l backup_dir "$eso_dir/reshade_backup_$timestamp"
    set -l backed_up 0

    for item in $dll_name $__eso_reshade_managed_items
        # `test -e` checks if a file OR folder exists.
        if test -e "$eso_dir/$item"
            # Only create the backup folder if there is at least one file to save.
            if test $backed_up -eq 0
                mkdir -p -- "$backup_dir"
                set backed_up 1
            end
            # `cp -a` copies a file or folder while keeping permissions and structure.
            cp -a -- "$eso_dir/$item" "$backup_dir/"
        end
    end

    # `-eq` checks if two numbers are equal. (Use `=` for text strings!)
    if test $backed_up -eq 1
        echo "$backup_dir"
        return 0
    end
    return 1
end

# ==============================================================================
# Print the Steam Launch Options and in-game steps
# ==============================================================================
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
    echo "4. Launch ESO, wait until loaded in-game, then press F10 (KeyOverlay=121 in ReShade.ini)."
    echo "5. kawlyn.ini is selected by default (Grey.ini is also in the dropdown)."
    echo ""
    echo "If shaders fail to compile under Proton, run:"
    echo "   protontricks 306130 d3dcompiler_47"
    echo ""
end

# ==============================================================================
# Shared Install and Update workflow
# ==============================================================================
function __eso_reshade_deploy --description "Shared install/update workflow"
    # First argument tells us whether this is "install" or "update".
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

    # Step 1: Check that curl, git, 7z, and unzip are installed.
    # `; or return 1` means: if the check failed, stop this function right away.
    # Bash/sh note: Same as `check_deps || return 1`.
    __eso_reshade_check_deps; or return 1
    __eso_reshade_ok "All required dependencies are installed."

    # Step 2: Find the folder that holds eso64.exe.
    __eso_reshade_log "Searching Steam libraries for The Elder Scrolls Online (eso64.exe)..."
    set -l eso_dir (__eso_reshade_locate_eso); or return 1
    __eso_reshade_ok "Found ESO client: $eso_dir"

    # Step 2b: Detect OptiScaler so we target `ReShade64.dll` instead of `dxgi.dll`.
    set -l dll_name (__eso_reshade_dll_name "$eso_dir")
    if test "$dll_name" = ReShade64.dll
        __eso_reshade_ok "OptiScaler detected: targeting ReShade64.dll (leaving dxgi.dll -> OptiScaler.dll untouched)."
    end

    # Step 3: Create a clean, temporary folder in /tmp for downloads.
    # `mktemp -d -t prefix-XXXXXX` makes a unique folder name automatically.
    set -l stage_dir (mktemp -d -t eso-reshade-XXXXXX)
    # `$status` is the exit code of the previous command (0 = success).
    # `-ne` means "not equal". `-o` means "OR".
    # Bash/sh note: Bash uses `$?` instead of `$status`.
    if test $status -ne 0 -o -z "$stage_dir"
        __eso_reshade_err "Failed to create temporary staging directory."
        return 1
    end
    __eso_reshade_log "Using isolated staging directory: $stage_dir"

    # Step 4: Download the newest official ReShade (non-addon) installer and
    # pull out only `ReShade64.dll`, then rename it to `dxgi.dll`.
    __eso_reshade_log "Fetching latest ReShade release URL from https://reshade.me ..."
    # `curl` flags: -f (fail on HTTP error), -s (silent), -S (show errors), -L (follow redirects).
    set -l reshade_html (curl -fsSL --max-time 30 "https://reshade.me" 2>/dev/null)
    # Find the first download link that looks like `/downloads/ReShade_Setup_6.9.1.exe`.
    # The pipe `|` works the same as in Bash: send output to `head -n 1`.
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

    # The ReShade .exe installer is actually an archive that 7z can open!
    mkdir -p "$stage_dir/reshade_extract"
    if not 7z x -y "$reshade_exe" -o"$stage_dir/reshade_extract" ReShade64.dll >/dev/null
        __eso_reshade_err "Failed to extract ReShade64.dll from $reshade_exe."
        __eso_reshade_cleanup "$stage_dir"
        return 1
    end

    # `test -s` checks that the file exists AND is larger than 0 bytes.
    if not test -s "$stage_dir/reshade_extract/ReShade64.dll"
        __eso_reshade_err "Extracted ReShade64.dll is missing or empty."
        __eso_reshade_cleanup "$stage_dir"
        return 1
    end
    cp -- "$stage_dir/reshade_extract/ReShade64.dll" "$stage_dir/$dll_name"
    __eso_reshade_ok "Prepared latest standard ReShade DLL ($dll_name): $reshade_rel"

    # Step 5: Ensure d3dcompiler_47.dll is available for Proton shader compiling.
    set -l d3d_source ""
    set -l d3d_target "$stage_dir/d3dcompiler_47.dll"

    # When installing (not updating), keep an existing copy if it is already there.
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

    # Step 6: Clone Grey's ESO ReShade Preset from GitHub.
    # `--depth 1` only downloads the latest commit (faster, smaller).
    set -l grey_dir "$stage_dir/GreysESOReshadePreset"
    __eso_reshade_log "Cloning Grey's ESO ReShade Preset from GitHub..."
    if not git clone --depth 1 "$__eso_reshade_grey_repo" "$grey_dir"
        __eso_reshade_err "Failed to clone $__eso_reshade_grey_repo."
        __eso_reshade_cleanup "$stage_dir"
        return 1
    end

    # Step 6b: Find the active preset folder inside the cloned repository.
    # The repo puts its files inside a versioned subfolder like `ReshadeVersion5.9.2/`
    # (and keeps an older `ReshadeVersion4_OLD/` folder).
    set -l grey_payload_dir ""
    # First, check if the files are directly at the repo root.
    if test -e "$grey_dir/Grey.ini" -a -e "$grey_dir/ReShade.ini" -a -d "$grey_dir/reshade-shaders"
        set grey_payload_dir "$grey_dir"
    else
        # Otherwise, search subfolders (skip `.git` and anything with `OLD` in the name).
        # `sort -V` sorts version numbers correctly (so 5.10 comes after 5.9).
        set -l candidates
        for subdir in (find "$grey_dir" -mindepth 1 -maxdepth 2 -type d ! -name '*OLD*' ! -path '*/.git*' | sort -V)
            if test -e "$subdir/Grey.ini" -a -e "$subdir/ReShade.ini" -a -d "$subdir/reshade-shaders"
                set -a candidates "$subdir"
            end
        end
        if test (count $candidates) -gt 0
            # Negative index `[-1]` means "the last item in the list" (newest version).
            # Bash/sh note: Bash 4.3+ also supports `${candidates[-1]}`.
            set grey_payload_dir "$candidates[-1]"
        end
    end

    if test -z "$grey_payload_dir"
        __eso_reshade_err "Could not find Grey.ini, ReShade.ini, and reshade-shaders/ in the cloned repo. Aborting safely."
        __eso_reshade_cleanup "$stage_dir"
        return 1
    end

    # Create a short, friendly folder label (for example: "ReshadeVersion5.9.2").
    set -l grey_label (string replace "$grey_dir/" "" -- "$grey_payload_dir")
    if test "$grey_label" = "$grey_dir"
        set grey_label "root"
    end
    __eso_reshade_ok "Cloned Grey's ESO ReShade Preset successfully (using: $grey_label)."

    # Step 7: Show the user exactly what will happen, then ask to continue.
    echo ""
    set_color --bold
    # Capitalize the first letter: "install" -> "Install", "update" -> "Update".
    # `string sub -l 1` takes the first 1 letter.
    # `string sub -s 2` takes everything starting from letter 2.
    echo (string upper -- (string sub -l 1 -- "$mode"))(string sub -s 2 -- "$mode")" Plan:"
    set_color normal
    echo "  Target directory : $eso_dir"
    echo "  Files to deploy  :"
    echo "    - $dll_name ($reshade_rel, standard non-addon)"
    if test "$dll_name" = ReShade64.dll
        echo "      (OptiScaler mode: dxgi.dll and OptiScaler.dll will NOT be modified)"
    end
    if test "$d3d_source" = downloaded
        echo "    - d3dcompiler_47.dll"
    end
    echo "    - Grey.ini ($grey_label)"
    if test -e "$grey_payload_dir/kawlyn.ini"
        echo "    - kawlyn.ini ($grey_label)"
    end
    if test -e "$grey_payload_dir/kawlyn_lite.ini"
        echo "    - kawlyn_lite.ini ($grey_label)"
    end
    echo "    - ReShade.ini ($grey_label)"
    echo "    - reshade-shaders/ ($grey_label)"
    echo "  Note: Any existing copies of these files will be backed up first."
    echo ""

    if not __eso_reshade_confirm "Proceed with $mode into your ESO client folder?"
        __eso_reshade_warn (string upper -- (string sub -l 1 -- "$mode"))(string sub -s 2 -- "$mode")" cancelled. No game files were modified."
        __eso_reshade_cleanup "$stage_dir"
        return 0
    end

    # Step 8: Back up any existing ReShade / Grey files before overwriting them.
    set -l backup_dir (__eso_reshade_backup "$eso_dir")
    if test $status -eq 0 -a -n "$backup_dir"
        __eso_reshade_ok "Backed up existing files to: $backup_dir"
    end

    # Step 9: Copy the new files into the ESO client folder.
    # `begin ... end` groups multiple commands together, like `{ ...; }` in Bash.
    # Here it runs error handling + cleanup if `cp` fails.
    __eso_reshade_log "Deploying ReShade and Grey shader pack..."
    cp -f -- "$stage_dir/$dll_name" "$eso_dir/$dll_name"; or begin
        __eso_reshade_err "Failed to copy $dll_name"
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

    for item in Grey.ini ReShade.ini kawlyn.ini kawlyn_lite.ini
        if contains -- "$item" kawlyn.ini kawlyn_lite.ini; and not test -e "$grey_payload_dir/$item"
            continue
        end
        cp -f -- "$grey_payload_dir/$item" "$eso_dir/$item"; or begin
            __eso_reshade_err "Failed to copy $item"
            __eso_reshade_cleanup "$stage_dir"
            return 1
        end
    end

    # Remove the old shader folder first so leftover old shaders do not mix in.
    if test -d "$eso_dir/reshade-shaders"
        rm -rf -- "$eso_dir/reshade-shaders"
    end
    cp -a -- "$grey_payload_dir/reshade-shaders" "$eso_dir/reshade-shaders"; or begin
        __eso_reshade_err "Failed to copy reshade-shaders/"
        __eso_reshade_cleanup "$stage_dir"
        return 1
    end

    # Step 10: Remove our temporary download folder.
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

# ==============================================================================
# Verify that all expected files and shaders are installed
# ==============================================================================
function __eso_reshade_verify --description "Verify ReShade + Grey preset installation status"
    echo ""
    set_color --bold
    echo "=== Verify ESO ReShade + Grey Preset ==="
    set_color normal
    echo ""

    set -l eso_dir (__eso_reshade_locate_eso); or return 1
    __eso_reshade_ok "ESO client found: $eso_dir"
    set -l dll_name (__eso_reshade_dll_name "$eso_dir")
    if test "$dll_name" = ReShade64.dll
        __eso_reshade_ok "OptiScaler detected: checking ReShade64.dll (dxgi.dll left untouched)."
    end
    echo ""

    set -l ok_count 0
    set -l checks $dll_name d3dcompiler_47.dll Grey.ini ReShade.ini reshade-shaders
    set -l total (count $checks)

    for item in $checks
        set -l path "$eso_dir/$item"
        if test -d "$path"
            # Count how many `.fx` shader files are inside reshade-shaders/.
            # `count` can also read lines from a pipe (`| count`), like `wc -l`.
            set -l fx_count (find "$path" -type f -name '*.fx' 2>/dev/null | count)
            if test $fx_count -gt 0
                __eso_reshade_ok "$item/ present ($fx_count .fx shader files)"
                # `math` does arithmetic in Fish.
                # Bash/sh note: Bash uses `ok_count=$((ok_count + 1))`.
                set ok_count (math $ok_count + 1)
            else
                __eso_reshade_warn "$item/ exists, but contains no .fx shader files"
            end
        # Fish uses `else if` (two words). Bash/sh uses `elif`.
        else if test -s "$path"
            # `stat -c '%s'` prints the file size in bytes (Linux/GNU stat).
            set -l size (stat -c '%s' "$path" 2>/dev/null)
            __eso_reshade_ok "$item present ($size bytes)"
            set ok_count (math $ok_count + 1)
        else if test -e "$path"
            __eso_reshade_warn "$item exists but is empty"
        else
            __eso_reshade_err "$item MISSING"
        end
    end

    # Look for any backup folders we created earlier (`maxdepth 1` = top level only).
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

# ==============================================================================
# Uninstall ReShade and Grey preset files from the ESO folder
# ==============================================================================
function __eso_reshade_uninstall --description "Remove ReShade + Grey preset from ESO client folder"
    echo ""
    set_color --bold
    echo "=== Uninstall ReShade + Grey's ESO Preset ==="
    set_color normal
    echo ""

    set -l eso_dir (__eso_reshade_locate_eso); or return 1
    __eso_reshade_ok "ESO client found: $eso_dir"
    set -l dll_name (__eso_reshade_dll_name "$eso_dir")
    if test "$dll_name" = ReShade64.dll
        __eso_reshade_ok "OptiScaler detected: will remove ReShade64.dll only (leaving dxgi.dll / OptiScaler.dll untouched)."
    end

    # Build a list of files that actually exist and should be removed.
    set -l to_remove
    for item in $dll_name $__eso_reshade_managed_items d3dcompiler_47.dll ReShade.log ReShadePreset.ini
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

    # Important Fish scope note!
    #   Declare `set -l do_backup 0` BEFORE the `if` block.
    #   If you wrote `set -l do_backup 1` INSIDE the `if`, that variable would
    #   disappear as soon as the `if ... end` block finished!
    #   Bash/sh note: Bash `local` is scoped to the function, not the `if` block.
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

# ==============================================================================
# Main entry point (the function the user runs)
# ==============================================================================
function setup_eso_reshade --description "Manage ReShade + Grey's ESO Preset for Steam/Proton"
    # If the user passed a word (like `verify` or `update`), run it directly.
    if test (count $argv) -ge 1
        switch (string lower -- $argv[1])
            # Multiple words on one `case` line act like "OR" (a|b|c in Bash).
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

    # Default behavior (zero flags): show an interactive menu.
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

# ==============================================================================
# Run automatically when executed as a script, NOT when loaded as a function
# ==============================================================================
# When you run `fish setup_eso_reshade.fish`, the shell is NON-interactive, so
# this runs `setup_eso_reshade` automatically.
# When you put this file in `~/.config/fish/functions/`, Fish loads it inside
# your INTERACTIVE shell, so it waits until you type `setup_eso_reshade`.
# Bash/sh note: There is no exact built-in equivalent to `status is-interactive`
# (Bash scripts usually check `[[ $- == *i* ]]` or `BASH_SOURCE[0]`).
if not status is-interactive
    setup_eso_reshade $argv
end

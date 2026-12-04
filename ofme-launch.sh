#!/usr/bin/env bash
#
# ofme-launch.sh: run a Windows game through Proton, with OnlineFix and FreeTP support.
#
# Put this script in the same folder as the game's .exe and run it.
# Run it with --help to see the options.
#
# Settings are in the CONFIGURATION section below. To keep your changes when you
# replace this script, put them in "ofme-launch.conf" next to it instead. That
# file is read as bash, so it uses the same syntax as this section. For example:
#
#     GAME_EXE="Binaries/Win64/MyGame.exe"
#     WRAPPER=(gamemoderun mangohud)
#     PROTON_VERSION="experimental"
#
# Proton is chosen in this order:
#   1. PROTON_DIR, if you set it
#   2. PROTON_VERSION (or --proton), e.g. "experimental" or "Proton 10.0"
#   3. proton-cachyos, if it is installed
#   4. The latest Proton-GE: an installed copy if there is one, otherwise it is
#      downloaded to DATA_DIR (<game folder>/.ofme by default)

set -euo pipefail

# This script, following symlinks, and the game folder it sits in.
SCRIPT_PATH="$(readlink -f "${BASH_SOURCE[0]}")"
GAME_DIR="${SCRIPT_PATH%/*}"

# Version of this script. Each release on GitHub is tagged v<this version>.
OFME_VERSION="1.0.2"


# ════════════════════════════════════════════════════════════════════════════
#  CONFIGURATION
# ════════════════════════════════════════════════════════════════════════════

# ── Game ────────────────────────────────────────────────────────────────────
GAME_EXE=""              # .exe to run, relative to the game folder. Empty = auto-detect.
GAME_ARGS=()             # Arguments for the game, e.g. (-windowed -skipintro)
WRAPPER=()               # Commands to launch through, e.g. (gamemoderun mangohud)

# ── Name, icon and artwork (for --add-to-menu and --add-to-steam) ───────────
GAME_NAME=""             # Display name. Empty = the name on the Steam store, or the folder name.
GAME_APP_ID=""           # The game's real Steam app ID, used to look up its name and artwork.
                         # Empty = read it from the fix's config or steam_appid.txt.
GAME_ICON=""             # Image, or .exe to take the icon from. Empty = the game's .exe.

# ── Where things are stored ─────────────────────────────────────────────────
DATA_DIR="$GAME_DIR/.ofme"        # Downloaded Proton builds, icon and logs go here
COMPAT_DATA_DIR=""                # Proton's data folder; the Wine prefix is its "pfx" subfolder.
                                  # Empty = "$DATA_DIR/compat", so the prefix is "$DATA_DIR/compat/pfx"
STEAM_DIR="$HOME/.steam/steam"    # Steam client install
APPLICATIONS_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/applications"   # Menu entries

# ── Proton ──────────────────────────────────────────────────────────────────
PROTON_DIR=""            # Use this Proton build (the folder containing `proton`). Empty = auto.
PROTON_VERSION=""        # Use the installed build with this name, e.g. "experimental",
                         # "hotfix", "Proton 10.0" or "GE-Proton11-7-x86_64".
                         # Run with --list-proton to see the names. Empty = auto.
PREFER_CACHYOS=1         # 1 = use proton-cachyos when it is installed
KEEP_OLD_PROTON_GE=0     # 1 = keep older Proton-GE downloads in DATA_DIR after updating
STEAM_RUNTIME="auto"     # auto = use the Steam Linux Runtime the Proton build asks for
                         # off  = run Proton directly

# Folders searched for installed Proton builds, besides the Steam libraries
# (where Steam installs Proton Experimental, Proton 10.0, ...) and DATA_DIR.
COMPAT_TOOL_DIRS=(
    "/usr/share/steam/compatibilitytools.d"
    "/usr/local/share/steam/compatibilitytools.d"
    "$STEAM_DIR/compatibilitytools.d"
    "$HOME/.local/share/Steam/compatibilitytools.d"
    "$HOME/.steam/root/compatibilitytools.d"
)

PROTON_GE_REPO="https://github.com/GloriousEggroll/proton-ge-custom"

# ── Graphics and display ────────────────────────────────────────────────────
USE_WINED3D=0            # 1 = use WineD3D (OpenGL) instead of DXVK/VKD3D
USE_WAYLAND=0            # 1 = use Proton's native Wayland driver

# ── Steam ───────────────────────────────────────────────────────────────────
START_STEAM=1            # 1 = start Steam if it isn't running (OnlineFix needs it)
STEAM_START_TIMEOUT=60   # Seconds to wait for Steam to start
STEAM_OVERLAY=0          # 1 = load the Steam overlay into the game
STEAM_APP_ID=""          # App ID for the overlay. Empty = the fix's FakeAppId, or 480 (Spacewar)

# ── OnlineFix / FreeTP ──────────────────────────────────────────────────────
APPLY_FIX_PATCHES=1      # 1 = patch OnlineFix.ini / SteamFix.ini and the Photon launcher
FIX_SCAN_DEPTH=4         # How many folders deep to look for fix files
EXTRA_DLL_OVERRIDES=""   # Added to WINEDLLOVERRIDES, e.g. "dinput8=n,b;xinput1_3=n"

# ── Redistributables (Visual C++, .NET, DirectX, ...) ───────────────────────
INSTALL_REDISTS=1        # 1 = install the components the game comes with before it first runs
REDIST_SCAN_DEPTH=5      # How many folders deep to look for installscript.vdf and installers

# Installers to run when a game includes them without an installscript.vdf,
# as "file name|arguments". The file name may use * and ?.
REDIST_INSTALLERS=(
    "vc_redist.x64.exe|/q /norestart"
    "vc_redist.x86.exe|/q /norestart"
    "vcredist_x64.exe|/q /norestart"
    "vcredist_x86.exe|/q /norestart"
    "UE4PrereqSetup_x64.exe|/quiet /norestart"
    "UEPrereqSetup_x64.exe|/quiet /norestart"
    "oalinst.exe|/silent"
    "DXSETUP.exe|/silent"
)

# ── Extra environment ───────────────────────────────────────────────────────
EXTRA_ENV=()             # e.g. (DXVK_HUD=fps PROTON_ENABLE_HDR=1)

# ── Updates ─────────────────────────────────────────────────────────────────
AUTO_UPDATE=1            # 1 = update this script automatically when a new release is out
UPDATE_CHECK_HOURS=24    # Hours between update checks
UPDATE_REPO="https://github.com/ASOwnerYT/ofme-launcher"

# ── Debugging ───────────────────────────────────────────────────────────────
DEBUG=0                  # 1 = keep Wine's output and save it to $DATA_DIR/last-run.log
DRY_RUN=0                # 1 = print what would happen instead of doing it


# ════════════════════════════════════════════════════════════════════════════
#  Messages
# ════════════════════════════════════════════════════════════════════════════

info() { printf '\e[1;34m[ofme]\e[0m %s\n' "$*" >&2; }
warn() { printf '\e[1;33m[ofme] warning:\e[0m %s\n' "$*" >&2; }
die()  { printf '\e[1;31m[ofme] error:\e[0m %s\n' "$*" >&2; exit 1; }


# ════════════════════════════════════════════════════════════════════════════
#  Settings and arguments
# ════════════════════════════════════════════════════════════════════════════

# What to do instead of launching, set by the command-line options.
ADD_TO_MENU=0
ADD_TO_STEAM=0
LIST_PROTON=0
UPDATE_NOW=0
SHOW_VERSION=0

load_user_config() {
    local config_file="$GAME_DIR/ofme-launch.conf"
    if [[ -f "$config_file" ]]; then
        info "Loading settings from ${config_file##*/}"
        # shellcheck source=/dev/null
        source "$config_file"
    fi

    COMPAT_DATA_DIR="${COMPAT_DATA_DIR:-$DATA_DIR/compat}"
    # Proton always puts the Wine prefix in a "pfx" folder inside its data folder.
    PREFIX_DIR="$COMPAT_DATA_DIR/pfx"
}

print_usage() {
    cat <<EOF
Usage: ${SCRIPT_PATH##*/} [options] [game arguments]

  (no options)       Launch the game
  --proton NAME      Use the installed Proton build NAME, e.g. "experimental"
  --list-proton      List the installed Proton builds
  --add-to-menu      Add the game to the application menu
  --add-to-steam     Add the game to Steam as a non-Steam game, with artwork
  --update           Update this script to the latest release
  --version          Show the version of this script
  --debug            Keep Wine's output and save a log to .ofme/last-run.log
  --dry-run          Show what would happen, without doing it
  --help             Show this help

Anything else is passed on to the game. Use -- to pass options that look like
the ones above, e.g. "${SCRIPT_PATH##*/} -- --debug".
EOF
}

parse_arguments() {
    while (( $# > 0 )); do
        case "$1" in
            --proton)
                (( $# >= 2 )) || die "--proton needs a name. Run with --list-proton to see them."
                PROTON_VERSION="$2"
                shift ;;
            --list-proton)  LIST_PROTON=1 ;;
            --add-to-menu)  ADD_TO_MENU=1 ;;
            --add-to-steam) ADD_TO_STEAM=1 ;;
            --update)       UPDATE_NOW=1 ;;
            --version)      SHOW_VERSION=1 ;;
            --debug)        DEBUG=1 ;;
            --dry-run)      DRY_RUN=1 ;;
            --help)         print_usage; exit 0 ;;
            --)             shift; GAME_ARGS+=("$@"); break ;;
            *)              GAME_ARGS+=("$1") ;;
        esac
        shift
    done
}


# ════════════════════════════════════════════════════════════════════════════
#  Self-update
# ════════════════════════════════════════════════════════════════════════════
#
# New versions are published as GitHub releases tagged v<version>. Now and
# then the script asks GitHub for the latest release, and if it's newer it
# replaces itself with that version and restarts. Settings in
# ofme-launch.conf are kept. Edits made inside this file are not, so the old
# copy is saved in DATA_DIR.

# Prints the version of the latest release, e.g. "1.2.0". GitHub redirects
# /releases/latest to the latest release's tag, which saves using its API.
latest_release_version() {
    local release_url
    release_url="$(curl -fsIL --max-time 5 -o /dev/null -w '%{url_effective}' \
        "$UPDATE_REPO/releases/latest")" || return 1

    local tag="${release_url##*/}"
    local version="${tag#v}"
    [[ "$version" =~ ^[0-9]+(\.[0-9]+)*$ ]] && echo "$version"
}

# Prints the OFME_VERSION written in a copy of this script.
version_of_script() {
    sed -n 's/^OFME_VERSION="\(.*\)"$/\1/p' "$1" | head -n 1
}

version_is_newer() {
    local candidate="$1" current="$2"
    [[ "$candidate" != "$current" ]] || return 1
    [[ "$(printf '%s\n' "$current" "$candidate" | sort -V | tail -n 1)" == "$candidate" ]]
}

update_check_is_due() {
    local stamp="$DATA_DIR/last-update-check"
    [[ -f "$stamp" ]] || return 0

    local age=$(( $(date +%s) - $(stat -c %Y "$stamp") ))
    (( age >= UPDATE_CHECK_HOURS * 3600 ))
}

# Downloads a release and puts it in place of this script.
install_update() {
    local version="$1"
    local url="$UPDATE_REPO/raw/v$version/ofme-launch.sh"
    local script_dir="${SCRIPT_PATH%/*}"
    local new_script="$SCRIPT_PATH.new"   # same folder, so the final move is atomic

    if [[ ! -w "$script_dir" ]]; then
        warn "Can't update: $script_dir isn't writable."
        return 1
    fi

    if ! curl -fsSL --max-time 30 -o "$new_script" "$url"; then
        rm -f "$new_script"
        warn "Couldn't download version $version."
        return 1
    fi

    # Only use a download that is complete, valid bash, and the version we asked for.
    if ! bash -n "$new_script" 2>/dev/null || [[ "$(version_of_script "$new_script")" != "$version" ]]; then
        rm -f "$new_script"
        warn "The download of version $version looks broken. Not updating."
        return 1
    fi

    mkdir -p "$DATA_DIR"
    cp "$SCRIPT_PATH" "$DATA_DIR/ofme-launch.sh.bak"
    chmod --reference="$SCRIPT_PATH" "$new_script"

    # Rename rather than overwrite: bash reads a script while running it, and
    # renaming leaves this running copy reading the old file.
    mv "$new_script" "$SCRIPT_PATH"
    info "Updated from $OFME_VERSION to $version. The old copy is in ${DATA_DIR#"$GAME_DIR"/}/ofme-launch.sh.bak"
}

# Checks for a newer release and installs it. Returns 0 only if it updated.
# With "verbose", also says when there's nothing to do.
update_if_available() {
    local verbose="${1:-}"

    if (( ! DRY_RUN )); then
        mkdir -p "$DATA_DIR"
        touch "$DATA_DIR/last-update-check"
    fi

    local latest
    if ! latest="$(latest_release_version)"; then
        [[ -n "$verbose" ]] && warn "Couldn't check for updates."
        return 1
    fi

    if ! version_is_newer "$latest" "$OFME_VERSION"; then
        [[ -n "$verbose" ]] && info "Already up to date ($OFME_VERSION)."
        return 1
    fi

    if (( DRY_RUN )); then
        info "Version $latest is available; it would be installed."
        return 1
    fi

    info "Updating to version $latest..."
    install_update "$latest"
}

# --update
update_now() {
    update_if_available verbose || true
}

# The regular check before launching. After updating, the new version is
# started with the same arguments. OFME_JUST_UPDATED stops it from checking
# again straight away.
auto_update() {
    (( AUTO_UPDATE )) || return 0
    [[ -z "${OFME_JUST_UPDATED:-}" ]] || return 0
    update_check_is_due || return 0

    if update_if_available; then
        OFME_JUST_UPDATED=1 exec bash "$SCRIPT_PATH" "$@"
    fi
}


# ════════════════════════════════════════════════════════════════════════════
#  Steam client
# ════════════════════════════════════════════════════════════════════════════

# Prints the value of a "key" "value" line in a text VDF file.
vdf_value() {
    local file="$1" key="$2"
    sed -n "s/^[[:space:]]*\"$key\"[[:space:]]*\"\(.*\)\"[[:space:]]*\$/\1/p" "$file" | head -n 1
}

# Prints the folder of every Steam library, one per line.
steam_library_paths() {
    local vdf="$STEAM_DIR/steamapps/libraryfolders.vdf"
    [[ -f "$vdf" ]] || return 0
    sed -n 's/^[[:space:]]*"path"[[:space:]]*"\(.*\)"[[:space:]]*$/\1/p' "$vdf"
}

steam_is_running() {
    pgrep -x steam >/dev/null
}

ensure_steam_running() {
    (( START_STEAM )) || return 0
    steam_is_running && return 0

    if ! command -v steam >/dev/null; then
        warn "Steam isn't installed. Online features will probably not work."
        return 0
    fi

    if (( DRY_RUN )); then
        info "Steam isn't running; it would be started."
        return 0
    fi
    info "Starting Steam..."
    steam -silent >/dev/null 2>&1 &
    disown

    # steamwebhelper appears once the client has finished starting.
    local waited=0
    until pgrep -x steamwebhelper >/dev/null; do
        if (( waited >= STEAM_START_TIMEOUT )); then
            warn "Steam didn't start within ${STEAM_START_TIMEOUT}s, launching anyway."
            return 0
        fi
        sleep 1
        (( waited += 1 ))
    done
}


# ════════════════════════════════════════════════════════════════════════════
#  Game executable
# ════════════════════════════════════════════════════════════════════════════

# Executables that are never the game itself.
is_helper_exe() {
    local name="${1,,}"
    case "$name" in
        unins*|*setup*|*install*|*redist*|dxweb*|dotnet*|*crash*|*report*|*uploader*|*helper*)
            return 0 ;;
    esac
    return 1
}

# OnlineFix's Photon builds are started through their own Launcher.exe.
has_photon_launcher() {
    [[ -f "$GAME_DIR/Launcher.exe" ]] || return 1
    compgen -G "$GAME_DIR/launch_data.of*" >/dev/null || [[ -f "$GAME_DIR/onlinefix.json" ]]
}

find_game_exe() {
    if [[ -n "$GAME_EXE" ]]; then
        GAME_EXE="$(readlink -f "$GAME_DIR/$GAME_EXE")"
        [[ -f "$GAME_EXE" ]] || die "GAME_EXE not found: $GAME_EXE"
        return
    fi

    if has_photon_launcher; then
        GAME_EXE="$GAME_DIR/Launcher.exe"
        info "Found OnlineFix Photon launcher, using Launcher.exe"
        return
    fi

    # Otherwise pick the biggest .exe in the game folder that isn't a helper.
    local exe biggest="" biggest_size=0 size
    for exe in "$GAME_DIR"/*.[eE][xX][eE]; do
        [[ -f "$exe" ]] || continue
        is_helper_exe "${exe##*/}" && continue

        size="$(stat -c %s "$exe")"
        if (( size > biggest_size )); then
            biggest="$exe"
            biggest_size="$size"
        fi
    done

    [[ -n "$biggest" ]] || die "No game .exe found in $GAME_DIR. Set GAME_EXE in the config."
    GAME_EXE="$biggest"
    info "Using ${GAME_EXE##*/} (set GAME_EXE to choose a different one)"
}


# ════════════════════════════════════════════════════════════════════════════
#  Proton
# ════════════════════════════════════════════════════════════════════════════

# Prints every installed Proton build, one folder per line: compatibility
# tools, the Proton versions Steam installed itself, and our own downloads.
installed_proton_builds() {
    local search_dirs=("${COMPAT_TOOL_DIRS[@]}" "$DATA_DIR")
    local library dir candidate

    while read -r library; do
        search_dirs+=("$library/steamapps/common")
    done < <(steam_library_paths)

    for dir in "${search_dirs[@]}"; do
        for candidate in "$dir"/*/; do
            candidate="${candidate%/}"
            [[ -x "$candidate/proton" ]] && readlink -f "$candidate"
        done
    done | awk '!seen[$0]++'   # the same folder can be reachable through symlinks
}

# Proton's `version` file starts with its build time, which lets us compare
# builds no matter how their folders are named.
proton_build_time() {
    local version_file="$1/version"
    local timestamp
    if [[ -f "$version_file" ]]; then
        read -r timestamp _ < "$version_file"
        [[ "$timestamp" =~ ^[0-9]+$ ]] && { echo "$timestamp"; return; }
    fi
    echo 0
}

# Prints the newest installed Proton build whose folder name matches the
# given glob (case-insensitive), e.g. 'GE-Proton*'.
find_installed_proton() {
    local pattern="${1,,}"
    local candidate name newest="" newest_time=-1 build_time

    while read -r candidate; do
        name="${candidate##*/}"
        # $pattern is unquoted on purpose, so it works as a glob.
        [[ "${name,,}" == $pattern ]] || continue

        build_time="$(proton_build_time "$candidate")"
        if (( build_time > newest_time )); then
            newest="$candidate"
            newest_time="$build_time"
        fi
    done < <(installed_proton_builds)

    [[ -n "$newest" ]] && echo "$newest"
}

# Prints the installed Proton build with exactly this folder name.
# "experimental" and "hotfix" are short for Steam's own builds.
find_proton_by_name() {
    local wanted="${1,,}"
    case "$wanted" in
        experimental) wanted="proton - experimental" ;;
        hotfix)       wanted="proton hotfix" ;;
    esac

    local candidate name
    while read -r candidate; do
        name="${candidate##*/}"
        if [[ "${name,,}" == "$wanted" ]]; then
            echo "$candidate"
            return 0
        fi
    done < <(installed_proton_builds)
    return 1
}

list_installed_proton() {
    local candidate
    echo "Installed Proton builds (use the name with --proton or PROTON_VERSION):"
    while read -r candidate; do
        printf '  %-45s %s\n' "${candidate##*/}" "${candidate%/*}"
    done < <(installed_proton_builds)
    echo "Steam's own builds can also be chosen with \"experimental\" and \"hotfix\"."
}

# Prints the tag of the latest Proton-GE release, e.g. "GE-Proton11-16".
latest_proton_ge_tag() {
    local release_url
    release_url="$(curl -fsIL --max-time 10 -o /dev/null -w '%{url_effective}' \
        "$PROTON_GE_REPO/releases/latest")" || return 1

    local tag="${release_url##*/}"
    [[ "$tag" == GE-Proton* ]] && echo "$tag"
}

download_proton_ge() {
    local tag="$1"
    local archive="$tag-$(uname -m).tar.gz"
    local checksum="$tag-$(uname -m).sha512sum"
    local base_url="$PROTON_GE_REPO/releases/download/$tag"

    info "Downloading $tag to $DATA_DIR..."
    mkdir -p "$DATA_DIR"

    curl -fL --progress-bar -o "$DATA_DIR/$archive" "$base_url/$archive" \
        || die "Download failed: $base_url/$archive"
    curl -fsSL -o "$DATA_DIR/$checksum" "$base_url/$checksum" \
        || die "Download failed: $base_url/$checksum"

    info "Verifying download..."
    ( cd "$DATA_DIR" && sha512sum --check --quiet "$checksum" ) \
        || { rm -f "$DATA_DIR/$archive" "$DATA_DIR/$checksum"; die "Checksum mismatch, download removed."; }

    info "Extracting..."
    tar -xzf "$DATA_DIR/$archive" -C "$DATA_DIR"
    rm -f "$DATA_DIR/$archive" "$DATA_DIR/$checksum"

    if (( ! KEEP_OLD_PROTON_GE )); then
        local old
        for old in "$DATA_DIR"/GE-Proton*/; do
            old="${old%/}"
            [[ -d "$old" ]] || continue
            [[ "${old##*/}" == "$tag" || "${old##*/}" == "$tag"-* ]] && continue
            info "Removing old ${old##*/}"
            rm -rf "$old"
        done
    fi
}

find_or_download_proton_ge() {
    local tag installed
    tag="$(latest_proton_ge_tag)" || tag=""

    if [[ -z "$tag" ]]; then
        warn "Couldn't check for the latest Proton-GE (offline?), using the newest installed one."
        installed="$(find_installed_proton 'GE-Proton*')" \
            || die "No Proton-GE is installed and it can't be downloaded."
        echo "$installed"
        return
    fi

    # Release folders are named "$tag" or, in newer releases, "$tag-<arch>".
    if installed="$(find_installed_proton "$tag")" \
        || installed="$(find_installed_proton "$tag-*")"; then
        echo "$installed"
        return
    fi

    if (( DRY_RUN )); then
        info "$tag isn't installed; it would be downloaded to $DATA_DIR"
        echo "$DATA_DIR/$tag-$(uname -m)"
        return
    fi

    download_proton_ge "$tag"
    find_installed_proton "$tag-*" || find_installed_proton "$tag" \
        || die "Extracted $tag but couldn't find it in $DATA_DIR."
}

select_proton() {
    if [[ -n "$PROTON_DIR" ]]; then
        [[ -x "$PROTON_DIR/proton" ]] || die "PROTON_DIR has no proton script: $PROTON_DIR"
    elif [[ -n "$PROTON_VERSION" ]]; then
        PROTON_DIR="$(find_proton_by_name "$PROTON_VERSION")" \
            || die "Proton \"$PROTON_VERSION\" isn't installed. Run with --list-proton to see what is."
    elif (( PREFER_CACHYOS )) && PROTON_DIR="$(find_installed_proton 'proton-cachyos*')"; then
        :
    else
        PROTON_DIR="$(find_or_download_proton_ge)"
    fi

    info "Using Proton: ${PROTON_DIR##*/}"
}


# ════════════════════════════════════════════════════════════════════════════
#  Steam Linux Runtime
# ════════════════════════════════════════════════════════════════════════════

# Each Proton build names the runtime it was built for in toolmanifest.vdf,
# as a Steam app ID. We look that app up in the Steam libraries.
RUNTIME_RUN=""

select_steam_runtime() {
    [[ "$STEAM_RUNTIME" == "off" ]] && return 0

    local manifest="$PROTON_DIR/toolmanifest.vdf"
    [[ -f "$manifest" ]] || return 0

    local app_id
    app_id="$(vdf_value "$manifest" require_tool_appid)"
    [[ -n "$app_id" ]] || return 0

    local library app_manifest install_dir
    while read -r library; do
        app_manifest="$library/steamapps/appmanifest_$app_id.acf"
        [[ -f "$app_manifest" ]] || continue

        install_dir="$(vdf_value "$app_manifest" installdir)"
        if [[ -x "$library/steamapps/common/$install_dir/run" ]]; then
            RUNTIME_RUN="$library/steamapps/common/$install_dir/run"
            info "Using Steam runtime: $install_dir"
            return 0
        fi
    done < <(steam_library_paths)

    warn "This Proton build wants Steam runtime app $app_id, which isn't installed. Running without it."
}


# ════════════════════════════════════════════════════════════════════════════
#  INI files (OnlineFix.ini / SteamFix.ini)
# ════════════════════════════════════════════════════════════════════════════
#
# Fix configs are Windows files, so these cope with CRLF line endings and
# write them back the same way.

# Prints the value of KEY in [SECTION]. Fails if it isn't there.
ini_get() {
    local file="$1" section="$2" key="$3"
    awk -v section="$section" -v key="$key" '
        { sub(/\r$/, "") }
        /^[ \t]*\[/ {
            name = $0; gsub(/^[ \t]*\[|\][ \t]*$/, "", name)
            in_section = (name == section)
            next
        }
        in_section && index($0, "=") {
            k = substr($0, 1, index($0, "=") - 1); gsub(/^[ \t]+|[ \t]+$/, "", k)
            if (k == key) {
                v = substr($0, index($0, "=") + 1); gsub(/^[ \t]+|[ \t]+$/, "", v)
                print v; found = 1; exit
            }
        }
        END { exit !found }
    ' "$file"
}

ini_has_section() {
    local file="$1" section="$2"
    tr -d '\r' < "$file" | grep -qF "[$section]"
}

# Sets KEY in [SECTION] to VALUE, adding the key or section if needed.
ini_set() {
    local file="$1" section="$2" key="$3" value="$4"
    local updated
    updated="$(awk -v section="$section" -v key="$key" -v value="$value" '
        {
            line = $0
            if (sub(/\r$/, "", line)) eol = "\r"
        }
        line ~ /^[ \t]*\[/ {
            if (in_section && !done) { print key "=" value eol; done = 1 }
            name = line; gsub(/^[ \t]*\[|\][ \t]*$/, "", name)
            in_section = (name == section)
        }
        in_section && !done && index(line, "=") {
            k = substr(line, 1, index(line, "=") - 1); gsub(/^[ \t]+|[ \t]+$/, "", k)
            if (k == key) { print key "=" value eol; done = 1; next }
        }
        { print $0 }
        END {
            if (done) exit
            if (!in_section) { print eol; print "[" section "]" eol }
            print key "=" value eol
        }
    ' "$file")"
    printf '%s\n' "$updated" > "$file"
}


# ════════════════════════════════════════════════════════════════════════════
#  OnlineFix / FreeTP
# ════════════════════════════════════════════════════════════════════════════

FIX_DLL_OVERRIDES=()   # "name=mode" entries, filled by scan_fix_dlls
FIX_REAL_APP_ID=""     # The game's real app ID, from the fix config
FIX_FAKE_APP_ID=""     # The app ID the fix pretends to be (usually 480)

# Prints (NUL-separated) every file under the game folder, up to DEPTH
# folders deep, whose name matches one of the given globs, case-insensitively.
# Our own data folders are skipped because the prefix is full of Windows files.
find_game_files() {
    local depth="$1"
    shift

    local name_tests=()
    local pattern
    for pattern in "$@"; do
        (( ${#name_tests[@]} )) && name_tests+=(-o)
        name_tests+=(-iname "$pattern")
    done

    find "$GAME_DIR" -maxdepth "$depth" \
        \( -path "$DATA_DIR" -o -path "$COMPAT_DATA_DIR" \) -prune \
        -o -type f \( "${name_tests[@]}" \) -print0
}

find_fix_files() {
    find_game_files "$FIX_SCAN_DEPTH" "$@"
}

add_dll_override() {
    local dll="${1,,}" mode="$2"
    local existing
    for existing in "${FIX_DLL_OVERRIDES[@]}"; do
        [[ "${existing%%=*}" == "$dll" ]] && return 0
    done
    FIX_DLL_OVERRIDES+=("$dll=$mode")
}

# winmm.txt / dlllist.txt list extra DLLs the fix loads, one per line.
add_overrides_from_list() {
    local list_file="$1" line dll
    while IFS= read -r line || [[ -n "$line" ]]; do
        line="${line%$'\r'}"
        line="${line//\\//}"
        [[ "${line,,}" == *.dll ]] || continue
        dll="${line##*/}"
        add_dll_override "${dll%.*}" n
    done < "$list_file"
}

# Make Wine load the fix's DLLs from the game folder instead of its own.
scan_fix_dlls() {
    local file name
    while IFS= read -r -d '' file; do
        name="${file##*/}"
        case "${name,,}" in
            winmm.txt|dlllist.txt) add_overrides_from_list "$file" ;;
            win*.dll)              add_dll_override "${name%.*}" n,b ;;   # proxy DLLs: native, then builtin
            *.dll)                 add_dll_override "${name%.*}" n ;;
        esac
    done < <(find_fix_files 'emp.dll' 'custom.dll' 'win*.dll' 'online*.dll' 'steam*.dll' \
                            'eos*.dll' 'epicfix*.dll' 'winmm.txt' 'dlllist.txt')

    if (( ${#FIX_DLL_OVERRIDES[@]} )); then
        info "Fix DLLs: ${FIX_DLL_OVERRIDES[*]}"
    fi
}

# Reads the real and fake app IDs from the first fix config that has them.
# After the FreeTP patch below, the real ID lives in [OnlineFix Linux].
read_fix_app_ids() {
    local ini
    while IFS= read -r -d '' ini; do
        FIX_REAL_APP_ID="$(ini_get "$ini" "OnlineFix Linux" RealAppId || ini_get "$ini" Main RealAppId || true)"
        FIX_FAKE_APP_ID="$(ini_get "$ini" Main FakeAppId || true)"
        [[ -n "$FIX_REAL_APP_ID$FIX_FAKE_APP_ID" ]] && break
    done < <(find_fix_files 'OnlineFix.ini' 'SteamFix.ini')
}

# FreeTP's SteamFix.ini stores the app IDs the other way round from what
# SteamFix expects, so swap them once. The added [OnlineFix Linux] section
# records the original real ID and marks the file as already patched.
# ExtraProtection is turned off because it breaks under Wine.
patch_fix_config() {
    local ini="$1"
    local name="${ini##*/}"

    if [[ "${name,,}" == "steamfix.ini" ]] && ! ini_has_section "$ini" "OnlineFix Linux"; then
        local real_id fake_id
        real_id="$(ini_get "$ini" Main RealAppId || true)"
        fake_id="$(ini_get "$ini" Main FakeAppId || true)"
        ini_set "$ini" Main RealAppId "$fake_id"
        ini_set "$ini" "OnlineFix Linux" RealAppId "$real_id"
        info "FreeTP patch applied to $name"
    fi

    if ini_get "$ini" Misc ExtraProtection >/dev/null; then
        ini_set "$ini" Misc ExtraProtection false
    fi
}

# The Photon launcher needs Newtonsoft.Json.dll beside it. If the game has a
# copy elsewhere, link it in.
patch_photon_launcher() {
    local marker="$1"
    local dir="${marker%/*}"

    [[ -f "$dir/Launcher.exe" ]] || return 0
    [[ -e "$dir/Newtonsoft.Json.dll" ]] && return 0

    local library
    while IFS= read -r -d '' library; do
        [[ -L "$library" ]] && continue
        ln -s "$library" "$dir/Newtonsoft.Json.dll"
        info "Photon launcher patch applied (linked Newtonsoft.Json.dll)"
        return 0
    done < <(find_fix_files 'Newtonsoft.Json.dll')

    warn "Photon launcher needs Newtonsoft.Json.dll in ${dir#"$GAME_DIR"/}, but the game doesn't include one."
}

apply_fix_patches() {
    (( APPLY_FIX_PATCHES )) || return 0
    (( DRY_RUN )) && return 0

    local file
    while IFS= read -r -d '' file; do
        patch_fix_config "$file"
    done < <(find_fix_files 'OnlineFix.ini' 'SteamFix.ini')

    while IFS= read -r -d '' file; do
        patch_photon_launcher "$file"
    done < <(find_fix_files 'launch_data.of*' 'onlinefix.json')
}


# ════════════════════════════════════════════════════════════════════════════
#  Game name, icon and artwork
# ════════════════════════════════════════════════════════════════════════════

STEAM_STORE_API="https://api.steampowered.com/IStoreBrowseService/GetItems/v1"

# Turns the store's JSON reply into "key<TAB>value" lines.
STORE_JSON_PARSER='
import json, sys

item = json.load(sys.stdin)["response"]["store_items"][0]
assets = item.get("assets") or {}
url_format = "https://shared.steamstatic.com/store_item_assets/" + assets.get("asset_url_format", "")

def asset(*names):
    for name in names:
        if assets.get(name):
            return url_format.replace("${FILENAME}", assets[name])
    return ""

name = (item.get("name") or "").replace("™", "").replace("®", "").strip()
print("name", name, sep="\t")
print("wide", asset("header_2x", "header"), sep="\t")
print("portrait", asset("library_capsule_2x", "library_capsule"), sep="\t")
print("hero", asset("library_hero"), sep="\t")
if assets:
    print("logo", url_format.replace("${FILENAME}", "logo.png"), sep="\t")
if assets.get("community_icon"):
    icon_url = "https://shared.steamstatic.com/community_assets/images/apps/%s/%s.jpg"
    print("icon", icon_url % (item["appid"], assets["community_icon"]), sep="\t")
'

declare -A STORE=()    # name and artwork URLs from the Steam store
STORE_LOADED=0
ICON_FILE=""           # icon for the menu entry and Steam shortcut

# Works out the game's real Steam app ID, if it can be found.
resolve_game_app_id() {
    [[ -n "$GAME_APP_ID" ]] && return 0

    read_fix_app_ids
    if [[ -n "$FIX_REAL_APP_ID" && "$FIX_REAL_APP_ID" != 480 ]]; then
        GAME_APP_ID="$FIX_REAL_APP_ID"
        return 0
    fi

    local appid_file app_id
    for appid_file in "${GAME_EXE%/*}/steam_appid.txt" "$GAME_DIR/steam_appid.txt"; do
        [[ -f "$appid_file" ]] || continue
        read -r app_id < "$appid_file" || true
        app_id="${app_id%$'\r'}"
        if [[ "$app_id" =~ ^[0-9]+$ && "$app_id" != 480 ]]; then
            GAME_APP_ID="$app_id"
            return 0
        fi
    done
}

# Looks the game up on the Steam store and fills STORE with its name and
# artwork URLs (keys: name, icon, wide, portrait, hero, logo).
load_steam_store_info() {
    (( STORE_LOADED )) && return 0
    STORE_LOADED=1

    resolve_game_app_id
    if [[ -z "$GAME_APP_ID" ]]; then
        warn "The game's Steam app ID is unknown. Set GAME_APP_ID to get its name and artwork."
        return 0
    fi

    local request key value
    request="{\"ids\":[{\"appid\":$GAME_APP_ID}],\"context\":{\"language\":\"english\",\"country_code\":\"US\"},\"data_request\":{\"include_assets\":true}}"

    while IFS=$'\t' read -r key value; do
        STORE["$key"]="$value"
    done < <(curl -fsSG --max-time 15 "$STEAM_STORE_API" --data-urlencode "input_json=$request" 2>/dev/null \
             | python3 -c "$STORE_JSON_PARSER" 2>/dev/null)

    if [[ -n "${STORE[name]:-}" ]]; then
        info "Found on the Steam store: ${STORE[name]} (app $GAME_APP_ID)"
    else
        warn "Couldn't look up app $GAME_APP_ID on the Steam store."
    fi
}

resolve_game_name() {
    [[ -n "$GAME_NAME" ]] && return 0
    load_steam_store_info
    GAME_NAME="${STORE[name]:-${GAME_DIR##*/}}"
}

# Pulls the main icon out of a Windows executable into $DATA_DIR/icon.png,
# or icon.ico if ImageMagick isn't installed to convert it.
extract_exe_icon() {
    local exe="$1"
    local ico="$DATA_DIR/icon.ico"

    if command -v icoextract >/dev/null; then
        icoextract "$exe" "$ico" >/dev/null 2>&1 || return 1
    elif command -v wrestool >/dev/null; then
        # wrestool writes every icon group; the biggest file is the main icon.
        local extracted="$DATA_DIR/icons"
        rm -rf "$extracted"
        mkdir -p "$extracted"
        wrestool --extract --type=14 --output="$extracted" "$exe" 2>/dev/null
        local biggest_ico
        biggest_ico="$(ls -S "$extracted" | head -n 1)"
        [[ -n "$biggest_ico" ]] || { rm -rf "$extracted"; return 1; }
        mv "$extracted/$biggest_ico" "$ico"
        rm -rf "$extracted"
    else
        return 1
    fi

    local identify convert
    if command -v magick >/dev/null; then
        identify=(magick identify)
        convert=(magick)
    elif command -v convert >/dev/null && command -v identify >/dev/null; then
        identify=(identify)
        convert=(convert)
    else
        ICON_FILE="$ico"
        return 0
    fi

    # An .ico holds the same picture at several sizes; keep the biggest.
    local biggest_frame
    biggest_frame="$("${identify[@]}" -format '%p %w\n' "$ico" | sort -k2 -n | tail -n 1 | cut -d' ' -f1)"
    "${convert[@]}" "$ico[$biggest_frame]" "$DATA_DIR/icon.png" || { ICON_FILE="$ico"; return 0; }
    rm -f "$ico"
    ICON_FILE="$DATA_DIR/icon.png"
}

# Finds an icon for the game and sets ICON_FILE.
prepare_icon() {
    local source="${GAME_ICON:-$GAME_EXE}"
    [[ "$source" == /* ]] || source="$GAME_DIR/$source"
    mkdir -p "$DATA_DIR"

    case "${source,,}" in
        *.exe|*.dll)
            extract_exe_icon "$source" && return 0
            if command -v icoextract >/dev/null || command -v wrestool >/dev/null; then
                warn "${source##*/} has no icon."
            else
                warn "Install icoextract (or icoutils) to use the game's own icon."
            fi
            ;;
        *)
            if [[ -f "$source" ]]; then
                ICON_FILE="$source"
                return 0
            fi
            warn "GAME_ICON not found: $source"
            ;;
    esac

    # Fall back to the small icon from the Steam store, then a generic one.
    load_steam_store_info
    if [[ -n "${STORE[icon]:-}" ]] && curl -fsSL --max-time 15 -o "$DATA_DIR/icon.jpg" "${STORE[icon]}"; then
        ICON_FILE="$DATA_DIR/icon.jpg"
    else
        ICON_FILE="applications-games"
    fi
}

# Lowercase letters, digits and dashes, for file names.
slugify() {
    printf '%s' "$1" | tr '[:upper:]' '[:lower:]' | sed 's/[^a-z0-9]\{1,\}/-/g; s/^-//; s/-$//'
}


# ════════════════════════════════════════════════════════════════════════════
#  Application menu
# ════════════════════════════════════════════════════════════════════════════

# Quotes a path for the Exec= line of a .desktop file.
desktop_exec_quote() {
    local value="$1"
    # Inside quotes, \ " ` and $ must be escaped with a backslash...
    value="${value//\\/\\\\}"
    value="${value//\"/\\\"}"
    value="${value//\`/\\\`}"
    value="${value//\$/\\\$}"
    # ...then the line is read as a desktop string, which escapes \ again...
    value="${value//\\/\\\\}"
    # ...and % starts a field code.
    value="${value//%/%%}"
    printf '"%s"' "$value"
}

add_to_menu() {
    resolve_game_name
    prepare_icon

    local slug
    slug="$(slugify "$GAME_NAME")"
    [[ -n "$slug" ]] || slug="$(slugify "${GAME_DIR##*/}")"
    local desktop_file="$APPLICATIONS_DIR/ofme-${slug:-game}.desktop"

    # Wine names windows after the .exe, which lets the menu entry and the
    # running game share one taskbar icon.
    local window_class="${GAME_EXE##*/}"

    local entry
    entry="[Desktop Entry]
Type=Application
Name=$GAME_NAME
Comment=Play $GAME_NAME with Proton
Exec=$(desktop_exec_quote "$SCRIPT_PATH")
Path=$GAME_DIR
Icon=$ICON_FILE
Terminal=false
Categories=Game;
StartupWMClass=${window_class,,}"

    if (( DRY_RUN )); then
        info "Would write $desktop_file:"
        echo "$entry"
        return 0
    fi

    mkdir -p "$APPLICATIONS_DIR"
    echo "$entry" > "$desktop_file"
    if command -v update-desktop-database >/dev/null; then
        update-desktop-database "$APPLICATIONS_DIR" 2>/dev/null || true
    fi
    info "Added \"$GAME_NAME\" to the application menu ($desktop_file)"
}


# ════════════════════════════════════════════════════════════════════════════
#  Steam library
# ════════════════════════════════════════════════════════════════════════════

# The Steam account that logged in most recently (Steam rewrites its
# localconfig.vdf at every login).
steam_user_dir() {
    local config newest=""
    for config in "$STEAM_DIR"/userdata/*/config/localconfig.vdf; do
        [[ -f "$config" ]] || continue
        if [[ -z "$newest" || "$config" -nt "$newest" ]]; then
            newest="$config"
        fi
    done
    [[ -n "$newest" ]] && echo "${newest%/config/localconfig.vdf}"
}

# Steam rewrites shortcuts.vdf when it exits, so it has to be closed while
# we edit it. It is reopened afterwards.
STEAM_WAS_RUNNING=0

close_steam() {
    steam_is_running || return 0
    STEAM_WAS_RUNNING=1

    info "Closing Steam while the shortcut is added (it will reopen)..."
    steam -shutdown >/dev/null 2>&1 &

    local waited=0
    while steam_is_running; do
        (( waited < 30 )) || die "Steam didn't close. Close it yourself and try again."
        sleep 1
        (( waited += 1 ))
    done
}

reopen_steam() {
    (( STEAM_WAS_RUNNING )) || return 0
    info "Reopening Steam..."
    steam -silent >/dev/null 2>&1 &
    disown
}

# Adds the game to shortcuts.vdf, or updates it if it's already there, and
# prints its app ID. shortcuts.vdf is a binary file, which is much easier to
# edit safely from Python (always available, since Proton itself needs it).
write_steam_shortcut() {
    local shortcuts_file="$1" name="$2" exe="$3" start_dir="$4" icon="$5"

    python3 - "$shortcuts_file" "$name" "$exe" "$start_dir" "$icon" <<'PYTHON'
import os, struct, sys, zlib

path, name, exe, start_dir, icon = sys.argv[1:]

# Each entry is a type byte, a NUL-terminated key, then the value.
MAP, STRING, INT32, END = 0x00, 0x01, 0x02, 0x08

def read_string(data, pos):
    end = data.index(b"\0", pos)
    return data[pos:end].decode("utf-8", "surrogateescape"), end + 1

def read_map(data, pos):
    entries = {}
    while True:
        kind = data[pos]
        pos += 1
        if kind == END:
            return entries, pos
        key, pos = read_string(data, pos)
        if kind == MAP:
            entries[key], pos = read_map(data, pos)
        elif kind == STRING:
            entries[key], pos = read_string(data, pos)
        elif kind == INT32:
            entries[key] = struct.unpack_from("<i", data, pos)[0]
            pos += 4
        else:
            sys.exit(f"Unknown value type {kind} in {path}, leaving it untouched.")

def encode(text):
    return text.encode("utf-8", "surrogateescape") + b"\0"

def write_map(entries):
    out = b""
    for key, value in entries.items():
        if isinstance(value, dict):
            out += bytes([MAP]) + encode(key) + write_map(value)
        elif isinstance(value, int):
            out += bytes([INT32]) + encode(key) + struct.pack("<i", value)
        else:
            out += bytes([STRING]) + encode(key) + encode(value)
    return out + bytes([END])

root = {}
if os.path.exists(path):
    with open(path, "rb") as f:
        root, _ = read_map(f.read(), 0)
shortcuts = root.setdefault("shortcuts", {})

quoted_exe = f'"{exe}"'
shortcut = next((s for s in shortcuts.values() if s.get("Exe") in (exe, quoted_exe)), None)

if shortcut is None:
    # Steam's own formula for a non-Steam game's ID, stored as a signed int.
    app_id = zlib.crc32((quoted_exe + name).encode()) | 0x80000000
    shortcut = {
        "appid": app_id - 2**32, "AppName": "", "Exe": "", "StartDir": "", "icon": "",
        "ShortcutPath": "", "LaunchOptions": "", "IsHidden": 0, "AllowDesktopConfig": 1,
        "AllowOverlay": 1, "OpenVR": 0, "Devkit": 0, "DevkitGameID": "",
        "DevkitOverrideAppID": 0, "LastPlayTime": 0, "FlatpakAppID": "", "tags": {},
    }
    next_index = max((int(k) for k in shortcuts if k.isdigit()), default=-1) + 1
    shortcuts[str(next_index)] = shortcut

shortcut.update({"AppName": name, "Exe": quoted_exe, "StartDir": f'"{start_dir}"', "icon": icon})

with open(path + ".tmp", "wb") as f:
    f.write(write_map(root))
os.replace(path + ".tmp", path)

print(shortcut["appid"] & 0xFFFFFFFF)
PYTHON
}

# Steam looks for custom artwork in userdata/<user>/config/grid, in files
# named after the shortcut's app ID.
download_steam_artwork() {
    local grid_dir="$1" app_id="$2"

    if [[ -z "${STORE[name]:-}" ]]; then
        warn "No Steam store match, so no artwork was added. Set GAME_APP_ID to fix this."
        return 0
    fi

    # Artwork type, the suffix Steam expects, and what it's used for.
    local -A suffixes=([wide]="" [portrait]="p" [hero]="_hero" [logo]="_logo")
    local kind url extension target
    mkdir -p "$grid_dir"

    for kind in wide portrait hero logo; do
        url="${STORE[$kind]:-}"
        [[ -n "$url" ]] || continue

        extension="${url%%\?*}"
        extension="${extension##*.}"
        target="$grid_dir/$app_id${suffixes[$kind]}.$extension"

        # Remove artwork from an earlier run that may have a different extension.
        rm -f "$grid_dir/$app_id${suffixes[$kind]}".{png,jpg,jpeg,webp}

        if curl -fsSL --max-time 30 -o "$target" "$url"; then
            info "Added $kind artwork"
        else
            rm -f "$target"
        fi
    done
}

add_to_steam() {
    command -v python3 >/dev/null || die "Adding to Steam needs python3."

    local user_dir
    user_dir="$(steam_user_dir)" \
        || die "No Steam account found in $STEAM_DIR/userdata. Log in to Steam once first."

    # Gather everything before closing Steam, so it's closed for as short a time as possible.
    resolve_game_name
    prepare_icon
    load_steam_store_info

    local shortcuts_file="$user_dir/config/shortcuts.vdf"

    if (( DRY_RUN )); then
        info "Would add \"$GAME_NAME\" to $shortcuts_file"
        info "  launching $SCRIPT_PATH, with icon $ICON_FILE"
        local kind
        for kind in wide portrait hero logo; do
            [[ -n "${STORE[$kind]:-}" ]] && info "  $kind artwork: ${STORE[$kind]}"
        done
        return 0
    fi

    close_steam

    [[ -f "$shortcuts_file" ]] && cp "$shortcuts_file" "$shortcuts_file.bak"
    local app_id
    if ! app_id="$(write_steam_shortcut "$shortcuts_file" "$GAME_NAME" "$SCRIPT_PATH" "$GAME_DIR" "$ICON_FILE")"; then
        reopen_steam
        die "Couldn't update $shortcuts_file"
    fi
    info "Added \"$GAME_NAME\" to Steam (backup of the old list: shortcuts.vdf.bak)"

    download_steam_artwork "$user_dir/config/grid" "$app_id"
    reopen_steam
}


# ════════════════════════════════════════════════════════════════════════════
#  Environment
# ════════════════════════════════════════════════════════════════════════════

OVERLAY_PRELOAD=""

join_by() {
    local separator="$1"; shift
    local IFS="$separator"
    echo "$*"
}

build_dll_overrides() {
    local overrides=()

    # DXVK and VKD3D are installed into the prefix as native DLLs; keep them
    # in charge of Direct3D.
    if (( ! USE_WINED3D )); then
        overrides+=(d3d8=n d3d9=n d3d10=n d3d10core=n d3d11=n d3d12=n d3d12core=n dxgi=n openvr_api_dxvk=n)
    fi

    overrides+=("${FIX_DLL_OVERRIDES[@]}")
    [[ -n "$EXTRA_DLL_OVERRIDES" ]] && overrides+=("$EXTRA_DLL_OVERRIDES")

    join_by ';' "${overrides[@]}"
}

setup_environment() {
    export WINEDLLOVERRIDES
    WINEDLLOVERRIDES="$(build_dll_overrides)"

    export STEAM_COMPAT_DATA_PATH="$COMPAT_DATA_DIR"
    export STEAM_COMPAT_CLIENT_INSTALL_PATH="$STEAM_DIR"
    export STEAM_COMPAT_INSTALL_PATH="$GAME_DIR"

    # Let the Steam runtime container see the game and prefix, wherever they are.
    export PRESSURE_VESSEL_FILESYSTEMS_RW="$GAME_DIR:$DATA_DIR:$COMPAT_DATA_DIR"

    (( DEBUG ))       || export WINEDEBUG="-all"
    (( USE_WINED3D )) && export PROTON_USE_WINED3D=1
    (( USE_WAYLAND )) && export PROTON_ENABLE_WAYLAND=1

    if (( STEAM_OVERLAY )); then
        # Applied in build_command, so only the game gets it, not this script's helpers.
        OVERLAY_PRELOAD="$STEAM_DIR/ubuntu12_32/gameoverlayrenderer.so:$STEAM_DIR/ubuntu12_64/gameoverlayrenderer.so"
        export ENABLE_VK_LAYER_VALVE_steam_overlay_1=1
        export SteamOverlayGameId="${STEAM_APP_ID:-${FIX_FAKE_APP_ID:-480}}"
    fi

    local variable
    for variable in "${EXTRA_ENV[@]}"; do
        export "$variable"
    done

    (( DRY_RUN )) || mkdir -p "$COMPAT_DATA_DIR"
}


# ════════════════════════════════════════════════════════════════════════════
#  Redistributables
# ════════════════════════════════════════════════════════════════════════════
#
# Steam installs what a game needs before its first launch by following the
# installscript.vdf files that come with it: the game's own, and one for each
# shared component in _CommonRedist (Visual C++, .NET, DirectX, ...). Each
# "Run Process" step is run in the prefix, unless the step's "HasRunKey"
# registry key already has a value named after the step.
#
# We do the same, and also run the usual installers (REDIST_INSTALLERS) when
# a game includes them without an installscript.vdf. Finished steps are
# listed in a file inside the prefix, so they run once per prefix.

REDIST_STATE_FILE=""

# Exit codes that mean an install worked: success, success but a reboot is
# needed (3010, 1641), and a newer version is already installed (1638).
REDIST_SUCCESS_CODES=(0 1638 1641 3010)

is_success_code() {
    local code="$1" success
    for success in "${REDIST_SUCCESS_CODES[@]}"; do
        [[ "$code" == "$success" ]] && return 0
    done
    return 1
}

redist_is_done() {
    [[ -f "$REDIST_STATE_FILE" ]] && grep -qxF "$1" "$REDIST_STATE_FILE"
}

mark_redist_done() {
    mkdir -p "${REDIST_STATE_FILE%/*}"
    echo "$1" >> "$REDIST_STATE_FILE"
}

# The Windows path Wine sees a Linux path as (Z: is the Linux root).
windows_path() {
    local path="$1"
    printf 'Z:%s' "${path//\//\\}"
}

# Runs a program in the prefix with the same Proton and runtime as the game.
# stdin is closed so Wine can't swallow input meant for our loops.
run_in_prefix() {
    local command=()
    [[ -n "$RUNTIME_RUN" ]] && command+=("$RUNTIME_RUN" --)
    command+=("$PROTON_DIR/proton" run "$@")

    if (( DEBUG )); then
        "${command[@]}" < /dev/null
    else
        "${command[@]}" < /dev/null > /dev/null 2>&1
    fi
}

# Checks whether a registry key in the prefix has a value with this name.
# Wine keeps the registry in text files: system.reg for HKEY_LOCAL_MACHINE
# and user.reg for HKEY_CURRENT_USER, with every backslash in key names
# doubled. 32-bit programs see HKLM\Software under Software\Wow6432Node.
registry_has_value() {
    local key="$1" value_name="$2"
    local hive="${key%%\\*}"
    local subkey="${key#*\\}"
    local file

    case "${hive^^}" in
        HKEY_LOCAL_MACHINE|HKLM) file="$PREFIX_DIR/system.reg" ;;
        HKEY_CURRENT_USER|HKCU)  file="$PREFIX_DIR/user.reg" ;;
        *) return 1 ;;
    esac
    [[ -f "$file" ]] || return 1

    local wow_subkey="$subkey"
    if [[ "${subkey,,}" == software\\* ]]; then
        wow_subkey="Software\\Wow6432Node\\${subkey#*\\}"
    fi

    KEY="${subkey//\\/\\\\}" WOW_KEY="${wow_subkey//\\/\\\\}" NAME="$value_name" awk '
        BEGIN {
            key = tolower(ENVIRON["KEY"])
            wow_key = tolower(ENVIRON["WOW_KEY"])
            wanted = "\"" tolower(ENVIRON["NAME"]) "\"="
        }
        /^\[/ {
            section = tolower(substr($0, 2, index($0, "]") - 2))
            in_key = (section == key || section == wow_key)
            next
        }
        in_key && index(tolower($0), wanted) == 1 { found = 1; exit }
        END { exit !found }
    ' "$file"
}

# Prints one line per "Run Process" step in an installscript.vdf. Fields are
# separated by \x1f: name, HasRunKey, Is64BitWindows, OSType, then each
# process and its command, in order. The file is a nested text format with
# repeated keys, which is far easier to read properly in Python.
read_install_script() {
    python3 - "$1" <<'PYTHON'
import re, sys

with open(sys.argv[1], encoding="utf-8-sig", errors="replace") as f:
    text = f.read()

# Quoted strings and braces. Comments and [$CONDITION] tags are skipped.
TOKEN = re.compile(r'"((?:\\.|[^"\\])*)"|([{}])|//[^\n]*|\[[^\]\n]*\]')

def tokens():
    for match in TOKEN.finditer(text):
        if match.group(1) is not None:
            yield re.sub(r"\\(.)", r"\1", match.group(1))
        elif match.group(2):
            yield match.group(2)

def parse(stream):
    """Reads (key, value) pairs up to the closing brace. Keys can repeat."""
    pairs = []
    for key in stream:
        if key == "}":
            break
        value = next(stream, "")
        pairs.append((key, parse(stream) if value == "{" else value))
    return pairs

def get(pairs, name, default=""):
    if isinstance(pairs, list):
        for key, value in pairs:
            if key.lower() == name:
                return value
    return default

root = parse(tokens())
steps = get(get(root, "installscript", []), "run process", [])

for name, step in (steps if isinstance(steps, list) else []):
    requirements = get(step, "requirement_os", [])
    fields = [name, get(step, "hasrunkey"), get(requirements, "is64bitwindows"), get(requirements, "ostype")]
    number = 1
    while get(step, f"process {number}"):
        fields += [get(step, f"process {number}"), get(step, f"command {number}")]
        number += 1
    print("\x1f".join(field.replace("\x1f", " ").replace("\n", " ") for field in fields))
PYTHON
}

# The folder %INSTALLDIR% stands for in an installscript.vdf: the one holding
# _CommonRedist for shared components, otherwise the script's own folder.
install_dir_for() {
    local script="$1"
    local lowercase="${script,,}"
    if [[ "$lowercase" == */_commonredist/* ]]; then
        local before="${lowercase%%/_commonredist/*}"
        echo "${script:0:${#before}}"
    else
        echo "${script%/*}"
    fi
}

# Runs a Windows command line in the prefix and returns its exit code.
#
# It goes through a small batch file, so Windows parses the command line and
# expands variables like %windir% the way Steam's installer would. Proton
# doesn't pass exit codes back, so the batch file writes it to a file.
#
# The batch file lives in a temporary folder rather than the game folder,
# because cmd misreads paths containing characters like & when starting it.
run_command_line_in_prefix() {
    local command_line="$1"
    local work_dir
    work_dir="$(mktemp -d "${TMPDIR:-/tmp}/ofme.XXXXXX")"
    local batch_file="$work_dir/step.cmd"
    local result_file="$work_dir/result.txt"

    printf '@echo off\r\n%s\r\n>"%s" echo %%errorlevel%%\r\n' \
        "$command_line" "$(windows_path "$result_file")" > "$batch_file"

    run_in_prefix "$batch_file" || true

    local exit_code=1
    [[ -f "$result_file" ]] && read -r exit_code < "$result_file"
    rm -rf "$work_dir"
    return "$exit_code"
}

# Runs one process from an installscript.vdf, filling in %INSTALLDIR%.
run_install_script_process() {
    local install_dir="$1" process="$2" arguments="$3"
    local token='%INSTALLDIR%'

    local windows_install_dir
    windows_install_dir="$(windows_path "$install_dir")"
    windows_install_dir="${windows_install_dir//%/%%}"   # a single % starts a variable in batch files

    process="${process//"$token"/"$windows_install_dir"}"
    arguments="${arguments//"$token"/"$windows_install_dir"}"

    # Batch files have to be started with "call" to come back afterwards.
    local call=""
    [[ "${process,,}" == *.cmd || "${process,,}" == *.bat ]] && call="call "

    run_command_line_in_prefix "$call\"$process\" $arguments"
}

# Steam's checks read the prefix's registry, so the prefix has to exist first.
create_prefix_if_missing() {
    [[ -f "$PREFIX_DIR/system.reg" ]] && return 0
    (( DRY_RUN )) && return 0
    info "Creating the Wine prefix..."
    run_command_line_in_prefix "exit /b 0" || true
}

install_from_script() {
    local script="$1"
    local install_dir relative_script
    install_dir="$(install_dir_for "$script")"
    relative_script="${script#"$GAME_DIR"/}"
    create_prefix_if_missing

    local fields name has_run_key needs_64bit os_type steps id i status
    while IFS=$'\x1f' read -r -a fields; do
        name="${fields[0]}"
        has_run_key="${fields[1]:-}"
        needs_64bit="${fields[2]:-}"
        os_type="${fields[3]:-}"
        steps=("${fields[@]:4}")    # process, command, process, command, ...
        id="$relative_script: $name"

        # Proton prefixes are 64-bit Windows 10, so skip steps for 32-bit
        # Windows or for a specific (older) Windows version.
        [[ "$needs_64bit" == 0 || -n "$os_type" ]] && continue

        redist_is_done "$id" && continue
        if [[ -n "$has_run_key" ]] && registry_has_value "$has_run_key" "$name"; then
            continue
        fi

        if (( DRY_RUN )); then
            info "Would install: $id"
            continue
        fi

        info "Installing $name ($relative_script)..."
        status=0
        for (( i = 0; i < ${#steps[@]}; i += 2 )); do
            status=0
            run_install_script_process "$install_dir" "${steps[i]}" "${steps[i + 1]:-}" || status=$?
            is_success_code "$status" || break
        done

        if is_success_code "$status"; then
            mark_redist_done "$id"
        else
            warn "Installing $name failed (exit code $status). It will be tried again next launch."
        fi
    done < <(read_install_script "$script")
}

install_known_installers() {
    local entry pattern arguments installer windows_installer id status

    for entry in "${REDIST_INSTALLERS[@]}"; do
        pattern="${entry%%|*}"
        arguments="${entry#*|}"

        while IFS= read -r -d '' installer; do
            # Folders with their own installscript.vdf are handled by it.
            [[ -f "${installer%/*}/installscript.vdf" ]] && continue

            id="${installer#"$GAME_DIR"/}"
            redist_is_done "$id" && continue

            if (( DRY_RUN )); then
                info "Would install: $id"
                continue
            fi

            info "Installing $id..."
            status=0
            windows_installer="$(windows_path "$installer")"
            run_command_line_in_prefix "\"${windows_installer//%/%%}\" $arguments" || status=$?

            if is_success_code "$status"; then
                mark_redist_done "$id"
            else
                warn "Installing $id failed (exit code $status). It will be tried again next launch."
            fi
        done < <(find_game_files "$REDIST_SCAN_DEPTH" "$pattern")
    done
}

install_redistributables() {
    (( INSTALL_REDISTS )) || return 0
    REDIST_STATE_FILE="$PREFIX_DIR/ofme-installed-redists.txt"

    local script
    while IFS= read -r -d '' script; do
        install_from_script "$script"
    done < <(find_game_files "$REDIST_SCAN_DEPTH" 'installscript.vdf')

    install_known_installers
}


# ════════════════════════════════════════════════════════════════════════════
#  Launch
# ════════════════════════════════════════════════════════════════════════════

build_command() {
    LAUNCH_COMMAND=()
    [[ -n "$OVERLAY_PRELOAD" ]] && LAUNCH_COMMAND+=(env "LD_PRELOAD=${LD_PRELOAD:+$LD_PRELOAD:}$OVERLAY_PRELOAD")
    LAUNCH_COMMAND+=("${WRAPPER[@]}")
    [[ -n "$RUNTIME_RUN" ]] && LAUNCH_COMMAND+=("$RUNTIME_RUN" --)
    LAUNCH_COMMAND+=("$PROTON_DIR/proton" run "$GAME_EXE" "${GAME_ARGS[@]}")
}

print_dry_run() {
    local variable
    echo "Working directory: ${GAME_EXE%/*}"
    echo "Environment:"
    for variable in WINEDLLOVERRIDES WINEDEBUG STEAM_COMPAT_DATA_PATH STEAM_COMPAT_CLIENT_INSTALL_PATH \
                    STEAM_COMPAT_INSTALL_PATH PROTON_USE_WINED3D PROTON_ENABLE_WAYLAND \
                    ENABLE_VK_LAYER_VALVE_steam_overlay_1 SteamOverlayGameId; do
        [[ -n "${!variable:-}" ]] && echo "  $variable=${!variable}"
    done
    for variable in "${EXTRA_ENV[@]}"; do
        echo "  $variable"
    done
    echo "Command:"
    printf '  %q' "${LAUNCH_COMMAND[@]}"
    echo
}

launch_game() {
    build_command

    if (( DRY_RUN )); then
        print_dry_run
        return 0
    fi

    # Fixes look for their DLLs and configs relative to the executable.
    cd "${GAME_EXE%/*}"
    info "Launching ${GAME_EXE##*/}"

    if (( ! DEBUG )); then
        exec "${LAUNCH_COMMAND[@]}"
    fi

    local log="$DATA_DIR/last-run.log"
    mkdir -p "$DATA_DIR"
    {
        echo "Date:      $(date)"
        echo "Game:      $GAME_EXE"
        echo "Proton:    $PROTON_DIR"
        echo "Runtime:   ${RUNTIME_RUN:-none}"
        echo "Overrides: $WINEDLLOVERRIDES"
        grep -m1 '^PRETTY_NAME=' /etc/os-release 2>/dev/null || true
        echo "────────────────────────────────────────"
    } > "$log"

    local status=0
    "${LAUNCH_COMMAND[@]}" 2>&1 | tee -a "$log" || status=$?
    echo "Exit code: $status" >> "$log"
    info "Game exited with code $status. Log saved to $log"
    return "$status"
}


# ════════════════════════════════════════════════════════════════════════════
#  Main
# ════════════════════════════════════════════════════════════════════════════

main() {
    load_user_config
    parse_arguments "$@"

    if (( SHOW_VERSION )); then
        echo "ofme-launch $OFME_VERSION"
        return 0
    fi
    if (( UPDATE_NOW )); then
        update_now
        return 0
    fi
    auto_update "$@"

    if (( LIST_PROTON )); then
        list_installed_proton
        return 0
    fi

    find_game_exe

    if (( ADD_TO_MENU || ADD_TO_STEAM )); then
        if (( ADD_TO_MENU )); then
            add_to_menu
        fi
        if (( ADD_TO_STEAM )); then
            add_to_steam
        fi
        return 0
    fi

    ensure_steam_running
    select_proton
    select_steam_runtime

    scan_fix_dlls
    apply_fix_patches
    read_fix_app_ids
    setup_environment

    install_redistributables
    launch_game
}

main "$@"

#!/usr/bin/env bash
#
# Installs JetBrains Rider for the current user. No root and no rpm-ostree
# layering, so it works on Bazzite's read-only system image. Because it isn't
# a Flatpak, Rider can launch tools in your home folder, such as Godot.
#
# Usage:
#   ./install-rider.sh             Install the latest stable release
#   ./install-rider.sh 2026.3.1    Install a specific stable release
#
# Run it again at any time to upgrade or switch versions. Your Rider settings
# live in ~/.config/JetBrains and are not touched.

set -euo pipefail

readonly RELEASE_FEED_URL="https://data.services.jetbrains.com/products/releases?code=RD&type=release"

readonly APPLICATIONS_DIRECTORY="$HOME/.local/opt"
readonly INSTALL_DIRECTORY="$APPLICATIONS_DIRECTORY/rider"
readonly COMMAND_DIRECTORY="$HOME/.local/bin"
readonly COMMAND_PATH="$COMMAND_DIRECTORY/rider"
readonly DESKTOP_ENTRY_DIRECTORY="$HOME/.local/share/applications"
readonly DESKTOP_ENTRY_PATH="$DESKTOP_ENTRY_DIRECTORY/jetbrains-rider.desktop"

log() { printf '==> %s\n' "$*"; }

fail() {
    printf 'Error: %s\n' "$*" >&2
    exit 1
}

require_commands() {
    local command_name
    for command_name in curl find jq sha256sum tar; do
        command -v "$command_name" >/dev/null || fail "'$command_name' is required but not installed."
    done
}

# Looks for running programs whose executable lives in the install folder.
require_rider_closed() {
    local real_install_directory running_programs
    # Bazzite's /home is a symlink to /var/home, and /proc shows the real path.
    real_install_directory="$(realpath --canonicalize-missing "$INSTALL_DIRECTORY")"
    running_programs="$(find /proc -maxdepth 2 -name exe -lname "$real_install_directory/*" 2>/dev/null || true)"
    if [[ -n "$running_programs" ]]; then
        fail "Rider is running. Close it, then run this again."
    fi
}

refuse_to_replace_unrelated_files() {
    if [[ -e "$COMMAND_PATH" && ! -L "$COMMAND_PATH" ]]; then
        fail "$COMMAND_PATH already exists and is not a symlink. Move it, then run this again."
    fi
    if [[ -e "$INSTALL_DIRECTORY" && ! -f "$INSTALL_DIRECTORY/product-info.json" ]]; then
        fail "$INSTALL_DIRECTORY exists but is not a Rider install. Move it, then run this again."
    fi
}

# Prints the key JetBrains uses for this machine in its release feed.
detect_platform_key() {
    case "$(uname -m)" in
        x86_64) echo "linux" ;;
        aarch64) echo "linuxARM64" ;;
        *) fail "Unsupported architecture: $(uname -m)" ;;
    esac
}

# Prints the version, archive URL and checksum URL, one per line.
resolve_release() {
    local requested_version="$1" platform_key="$2" feed_url="$RELEASE_FEED_URL" release_feed

    # Without a requested version, ask only for the newest release.
    [[ -n "$requested_version" ]] || feed_url+="&latest=true"

    release_feed="$(curl --fail --silent --show-error --location --retry 3 "$feed_url")" \
        || fail "Could not read the JetBrains release list."

    jq --exit-status --raw-output \
        --arg version "$requested_version" --arg platform "$platform_key" '
        first(.RD[] | select($version == "" or .version == $version))
        | .version, .downloads[$platform].link, .downloads[$platform].checksumLink
        | strings
    ' <<<"$release_feed" || fail "Could not find Rider ${requested_version:-latest} for this machine."
}

download_and_unpack() {
    local archive_url="$1" checksum_url="$2" work_directory="$3"
    local archive_path="$work_directory/rider.tar.gz" expected_checksum

    curl --fail --location --retry 3 --progress-bar --output "$archive_path" "$archive_url" \
        || fail "Could not download $archive_url"

    log "Verifying checksum"
    expected_checksum="$(curl --fail --silent --show-error --location --retry 3 "$checksum_url")" \
        || fail "Could not download $checksum_url"
    # The published file reads "<checksum> *<file name>"; keep only the checksum.
    sha256sum --check --status <<<"${expected_checksum%% *}  $archive_path" \
        || fail "Checksum mismatch for $archive_url"

    log "Unpacking"
    mkdir "$work_directory/rider"
    tar --extract --gzip --file "$archive_path" --directory "$work_directory/rider" --strip-components=1
    [[ -f "$work_directory/rider/product-info.json" ]] || fail "The archive does not look like Rider."
}

# Swaps the new version in only after it is fully unpacked.
replace_install() {
    local work_directory="$1"

    log "Installing to $INSTALL_DIRECTORY"
    if [[ -e "$INSTALL_DIRECTORY" ]]; then
        mv "$INSTALL_DIRECTORY" "$work_directory/previous-rider"
    fi
    mv "$work_directory/rider" "$INSTALL_DIRECTORY"
}

# Reads one value from the Linux launch details that ship with Rider.
read_launch_detail() {
    local detail_name="$1"
    jq --exit-status --raw-output --arg name "$detail_name" \
        'first(.launch[] | select(.os == "Linux"))[$name] // empty' \
        "$INSTALL_DIRECTORY/product-info.json" || fail "Rider's product-info.json has no $detail_name."
}

add_to_path() {
    local executable_path="$1"

    log "Linking $COMMAND_PATH"
    mkdir -p "$COMMAND_DIRECTORY"
    ln -sfn "$executable_path" "$COMMAND_PATH"

    # Bazzite's default shell setup already includes ~/.local/bin.
    if [[ ":$PATH:" != *":$COMMAND_DIRECTORY:"* ]]; then
        # shellcheck disable=SC2016  # Written literally so the shell expands it at login.
        local path_line='export PATH="$HOME/.local/bin:$PATH"'
        if ! grep -qsxF "$path_line" "$HOME/.bashrc"; then
            printf '\n%s\n' "$path_line" >>"$HOME/.bashrc"
        fi
        log "Added $COMMAND_DIRECTORY to PATH in ~/.bashrc (open a new terminal to use it)"
    fi
}

create_desktop_entry() {
    local executable_path="$1" window_class="$2"

    log "Creating $DESKTOP_ENTRY_PATH"
    mkdir -p "$DESKTOP_ENTRY_DIRECTORY"
    cat >"$DESKTOP_ENTRY_PATH" <<EOF
[Desktop Entry]
Type=Application
Name=JetBrains Rider
GenericName=Integrated Development Environment
Comment=IDE for .NET and game development
Exec="$executable_path" %f
Icon=$INSTALL_DIRECTORY/bin/rider.svg
Terminal=false
Categories=Development;IDE;
StartupNotify=true
StartupWMClass=$window_class
EOF

    if command -v update-desktop-database >/dev/null; then
        update-desktop-database "$DESKTOP_ENTRY_DIRECTORY" || true
    fi
}

main() {
    [[ $# -le 1 ]] || fail "Usage: $0 [version]"
    [[ "$EUID" -ne 0 ]] || fail "Run this as your normal user, not with sudo."
    require_commands
    require_rider_closed
    refuse_to_replace_unrelated_files

    local platform_key release_details version archive_url checksum_url
    platform_key="$(detect_platform_key)"
    release_details="$(resolve_release "${1:-}" "$platform_key")"
    { read -r version && read -r archive_url && read -r checksum_url; } <<<"$release_details" \
        || fail "The JetBrains release list has no download for this machine."

    # Work beside the install folder: /tmp is held in memory on Bazzite, and
    # the download is several gigabytes.
    mkdir -p "$APPLICATIONS_DIRECTORY"
    work_directory="$(mktemp -d "$APPLICATIONS_DIRECTORY/.rider-install.XXXXXX")"
    trap 'rm -rf "$work_directory"' EXIT

    log "Downloading Rider $version"
    download_and_unpack "$archive_url" "$checksum_url" "$work_directory"
    require_rider_closed
    replace_install "$work_directory"

    local launcher_path window_class
    launcher_path="$(read_launch_detail launcherPath)"
    window_class="$(read_launch_detail startupWmClass)"
    add_to_path "$INSTALL_DIRECTORY/$launcher_path"
    create_desktop_entry "$INSTALL_DIRECTORY/$launcher_path" "$window_class"

    log "Done: Rider $version. Run 'rider' or open it from your app menu."
}

main "$@"

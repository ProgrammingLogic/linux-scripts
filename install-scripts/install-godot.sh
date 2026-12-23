#!/usr/bin/env bash
#
# Installs the Godot editor for the current user. No root and no rpm-ostree
# layering, so it works on Bazzite's read-only system image.
#
# Usage:
#   ./install-godot.sh          Install the latest stable release
#   ./install-godot.sh 4.7.2    Install a specific stable release
#
# Run it again at any time to upgrade or switch versions.

set -euo pipefail

readonly REPOSITORY_URL="https://github.com/godotengine/godot"
readonly RAW_CONTENT_URL="https://raw.githubusercontent.com/godotengine/godot"

readonly INSTALL_DIRECTORY="$HOME/.local/opt/godot"
readonly COMMAND_DIRECTORY="$HOME/.local/bin"
readonly DESKTOP_ENTRY_DIRECTORY="$HOME/.local/share/applications"

readonly EXECUTABLE_PATH="$INSTALL_DIRECTORY/godot"
readonly ICON_PATH="$INSTALL_DIRECTORY/icon.svg"
readonly COMMAND_PATH="$COMMAND_DIRECTORY/godot"
readonly DESKTOP_ENTRY_PATH="$DESKTOP_ENTRY_DIRECTORY/org.godotengine.Godot.desktop"

log() { printf '==> %s\n' "$*"; }

fail() {
    printf 'Error: %s\n' "$*" >&2
    exit 1
}

download() {
    local url="$1" destination="$2"
    curl --fail --silent --show-error --location --retry 3 \
        --output "$destination" "$url" || fail "Could not download $url"
}

require_commands() {
    local command_name
    for command_name in curl git unzip sha512sum; do
        command -v "$command_name" >/dev/null || fail "'$command_name' is required but not installed."
    done
}

# Prints the release tag, such as "4.7.2-stable".
resolve_release_tag() {
    local requested_version="$1"

    if [[ -n "$requested_version" ]]; then
        printf '%s-stable\n' "${requested_version%-stable}"
        return
    fi

    # Sorting the stable tags by version puts the newest release last.
    local latest_release_tag
    latest_release_tag="$(git ls-remote --tags --refs "$REPOSITORY_URL" '*-stable' \
        | sed 's|.*refs/tags/||' | sort --version-sort | tail -n 1)" \
        || fail "Could not look up the latest Godot release."
    printf '%s\n' "$latest_release_tag"
}

# Prints the architecture suffix Godot uses in its Linux file names.
detect_architecture() {
    case "$(uname -m)" in
        x86_64) echo "x86_64" ;;
        aarch64) echo "arm64" ;;
        *) fail "Unsupported architecture: $(uname -m)" ;;
    esac
}

verify_checksum() {
    local directory="$1" file_name="$2" checksum_line
    checksum_line="$(grep -F "  $file_name" "$directory/SHA512-SUMS.txt")" \
        || fail "No published checksum found for $file_name"
    (cd "$directory" && sha512sum --check --status <<<"$checksum_line") \
        || fail "Checksum mismatch for $file_name"
}

# The icon moved to misc/logo/ in newer releases; older ones keep it at the root.
download_icon() {
    local release_tag="$1" destination="$2" icon_source
    for icon_source in misc/logo/icon.svg icon.svg; do
        if curl --fail --silent --location --retry 3 --output "$destination" \
            "$RAW_CONTENT_URL/$release_tag/$icon_source"; then
            return
        fi
    done
    fail "Could not download the Godot icon for $release_tag"
}

install_godot() {
    local release_tag="$1" work_directory="$2"
    local binary_name archive_name release_url
    binary_name="Godot_v${release_tag}_linux.$(detect_architecture)"
    archive_name="$binary_name.zip"
    release_url="$REPOSITORY_URL/releases/download/$release_tag"

    log "Downloading Godot $release_tag"
    download "$release_url/$archive_name" "$work_directory/$archive_name"
    download "$release_url/SHA512-SUMS.txt" "$work_directory/SHA512-SUMS.txt"
    download_icon "$release_tag" "$work_directory/icon.svg"

    log "Verifying checksum"
    verify_checksum "$work_directory" "$archive_name"

    log "Installing to $INSTALL_DIRECTORY"
    unzip -q "$work_directory/$archive_name" -d "$work_directory"
    mkdir -p "$INSTALL_DIRECTORY"
    install -m 755 "$work_directory/$binary_name" "$EXECUTABLE_PATH"
    install -m 644 "$work_directory/icon.svg" "$ICON_PATH"
}

add_to_path() {
    if [[ -e "$COMMAND_PATH" && ! -L "$COMMAND_PATH" ]]; then
        fail "$COMMAND_PATH already exists and is not a symlink. Move it, then run this again."
    fi

    log "Linking $COMMAND_PATH"
    mkdir -p "$COMMAND_DIRECTORY"
    ln -sfn "$EXECUTABLE_PATH" "$COMMAND_PATH"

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
    log "Creating $DESKTOP_ENTRY_PATH"
    mkdir -p "$DESKTOP_ENTRY_DIRECTORY"
    cat >"$DESKTOP_ENTRY_PATH" <<EOF
[Desktop Entry]
Type=Application
Name=Godot Engine
GenericName=Game Engine
Comment=Create 2D and 3D games
Exec="$EXECUTABLE_PATH" %f
Icon=$ICON_PATH
Terminal=false
Categories=Development;IDE;
MimeType=application/x-godot-project;
StartupWMClass=Godot
EOF

    if command -v update-desktop-database >/dev/null; then
        update-desktop-database "$DESKTOP_ENTRY_DIRECTORY" || true
    fi
}

main() {
    [[ $# -le 1 ]] || fail "Usage: $0 [version]"
    [[ "$EUID" -ne 0 ]] || fail "Run this as your normal user, not with sudo."
    require_commands

    local release_tag
    release_tag="$(resolve_release_tag "${1:-}")"
    [[ "$release_tag" =~ ^[0-9]+(\.[0-9]+)+-stable$ ]] || fail "Unexpected release: $release_tag"

    work_directory="$(mktemp -d)"
    trap 'rm -rf "$work_directory"' EXIT

    install_godot "$release_tag" "$work_directory"
    add_to_path
    create_desktop_entry

    log "Done: Godot $("$EXECUTABLE_PATH" --version). Run 'godot' or open it from your app menu."
}

main "$@"

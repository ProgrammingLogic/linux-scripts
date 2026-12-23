#!/usr/bin/env bash
#
# Installs Claude Desktop on Bazzite. Bazzite's system image is read-only and
# Claude Desktop ships as a .deb, so this puts it in an Ubuntu Distrobox
# container, installs it from Anthropic's apt repository there, and adds it to
# your host app menu.
#
# Usage:
#   ./install-claude-desktop.sh
#
# Run it on the host, not inside a container. Safe to run again: it reuses the
# container if it already exists. Set CLAUDE_CONTAINER to use a container name
# other than "claude". To update later, use update-scripts/update-claude-desktop.sh.

set -euo pipefail

readonly CONTAINER="${CLAUDE_CONTAINER:-claude}"
readonly IMAGE="docker.io/library/ubuntu:24.04"

readonly KEY_URL="https://downloads.claude.ai/claude-desktop/key.asc"
readonly KEY_FINGERPRINT="31DDDE24DDFAB679F42D7BD2BAA929FF1A7ECACE"
readonly KEYRING_PATH="/usr/share/keyrings/claude-desktop-archive-keyring.asc"
readonly REPO_LINE="deb [arch=amd64,arm64 signed-by=$KEYRING_PATH] https://downloads.claude.ai/claude-desktop/apt/stable stable main"
readonly SOURCES_PATH="/etc/apt/sources.list.d/claude-desktop.list"

if [[ -n "${CONTAINER_ID:-}" || -f /run/.containerenv ]]; then
    echo "Run this on the Bazzite host, not inside a container." >&2
    exit 1
fi

if ! command -v distrobox >/dev/null 2>&1; then
    echo "distrobox isn't installed. It comes with Bazzite; on other distros, install it first." >&2
    exit 1
fi

if distrobox list --no-color 2>/dev/null | awk -F'|' '{gsub(/ /, "", $2); print $2}' | grep -qx "$CONTAINER"; then
    echo "Using the existing '$CONTAINER' container."
else
    echo "Creating the '$CONTAINER' container from $IMAGE..."
    distrobox create --name "$CONTAINER" --image "$IMAGE" --yes
fi

echo "Installing Claude Desktop inside '$CONTAINER' (you may be asked for your password)..."
distrobox enter "$CONTAINER" -- bash -s <<EOF
set -euo pipefail

sudo apt-get update
sudo apt-get install -y curl gnupg ca-certificates

key_file="\$(mktemp)"
trap 'rm -f "\$key_file"' EXIT
curl -fsSL "$KEY_URL" -o "\$key_file"

fingerprint="\$(gpg --show-keys --with-colons "\$key_file" | awk -F: '/^fpr:/ { print \$10; exit }')"
if [[ "\$fingerprint" != "$KEY_FINGERPRINT" ]]; then
    echo "Signing key fingerprint doesn't match (got '\$fingerprint'). Stopping." >&2
    exit 1
fi

sudo install -m 0644 "\$key_file" "$KEYRING_PATH"
echo "$REPO_LINE" | sudo tee "$SOURCES_PATH" >/dev/null

sudo apt-get update
sudo apt-get install -y claude-desktop

distrobox-export --app claude-desktop
dpkg-query -W -f='Installed Claude Desktop version \${Version}\n' claude-desktop
EOF

echo "Done. Open Claude from your app menu (listed as \"Claude (on $CONTAINER)\")."
echo "To update later, run update-scripts/update-claude-desktop.sh."

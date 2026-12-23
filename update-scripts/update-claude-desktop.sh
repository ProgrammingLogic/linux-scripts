#!/usr/bin/env bash
#
# Updates Claude Desktop installed in a Distrobox container (Ubuntu/Debian,
# from Anthropic's apt repository). Bazzite's system updates don't reach
# inside the container, so this does it for you.
#
# Usage:
#   ./update-claude-desktop.sh
#
# Works from the host or from inside the container. Set CLAUDE_CONTAINER to
# use a container name other than "claude". Quit Claude Desktop first.

set -euo pipefail

readonly CONTAINER="${CLAUDE_CONTAINER:-claude}"
readonly UPDATE_COMMAND='sudo apt update && sudo apt install --only-upgrade -y claude-desktop && dpkg-query -W -f="Claude Desktop is now version \${Version}\n" claude-desktop'

if pgrep -f '/usr/lib/claude-desktop/claude-desktop' >/dev/null 2>&1; then
    echo "Claude Desktop is running. Quit it first so the update can replace its files."
    read -rp "Continue anyway? [y/N] " answer
    [[ "${answer,,}" == y* ]] || { echo "Cancelled."; exit 1; }
fi

if [[ "${CONTAINER_ID:-}" == "$CONTAINER" ]]; then
    # Already inside the container.
    bash -c "$UPDATE_COMMAND"
elif command -v distrobox >/dev/null 2>&1; then
    # On the host: run the update inside the container.
    distrobox enter "$CONTAINER" -- bash -c "$UPDATE_COMMAND"
else
    echo "Can't find distrobox, and this isn't the '$CONTAINER' container." >&2
    exit 1
fi

echo "Done. Open Claude Desktop again from your app menu."

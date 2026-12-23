# linux-scripts
Collection of Linux scripts so I don't have to keep recreating them.

They're written for [Bazzite](https://bazzite.gg/), so nothing needs root or
`rpm-ostree` layering, but most will work on any Linux distro.

## Scripts

### Install scripts (`install-scripts/`)

Each installs an app for the current user under `~/.local`. Run it again at
any time to upgrade or switch versions.

| Script | What it does |
| --- | --- |
| `install-godot.sh [version]` | Installs the Godot editor (latest stable, or the version given). |
| `install-rider.sh [version]` | Installs JetBrains Rider (latest stable, or the version given). |
| `install-claude-desktop.sh` | Installs Claude Desktop in an Ubuntu 24.04 Distrobox container (named `claude` by default; set `CLAUDE_CONTAINER` to change it) from Anthropic's apt repository, after checking the signing key's fingerprint, and adds it to your app menu. Run it on the host. Unlike the others, it installs into the container rather than `~/.local`; update it with `update-claude-desktop.sh`. |

### Update scripts (`update-scripts/`)

| Script | What it does |
| --- | --- |
| `update-claude-desktop.sh` | Updates Claude Desktop inside its Distrobox container (named `claude` by default; set `CLAUDE_CONTAINER` to change it) with `apt`. Works from the host or inside the container. Quit Claude Desktop first. |

## Usage

```bash
git clone https://github.com/ProgrammingLogic/linux-scripts.git
cd linux-scripts
./install-scripts/install-godot.sh
```

### Run a script as a command

To run a script by name from any terminal, add an alias to `~/.bashrc`. For
example, for `update-claude-desktop`:

```bash
echo "alias update-claude-desktop='$PWD/update-scripts/update-claude-desktop.sh'" >> ~/.bashrc
source ~/.bashrc
```

Run the `echo` line from the repository folder so `$PWD` points at it.

## License

See [LICENSE](LICENSE).

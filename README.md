# Oz’s macOS Setup

I use this script to get new Macs up and running quickly. I choose which of my favorite apps, tools, and settings I want, and the script handles the setup for me.

![Welcome screen with a pixel art Mac displaying a sunset](docs/welcome.png)

## Preview your setup

Open Terminal on an **Apple Silicon Mac running macOS 15 or later**. You can [read the script](install.sh) before running it. macOS includes both curl and Bash.

```sh
curl -fsS https://setup.tamir.sh | /bin/bash -s -- --dry-run
```

Use **↑ ↓** to move, **Space** to select, **Tab** to expand a group and **I** to inspect a command. Press **Enter** to continue or **Esc** to go back. A dry run ends with your plan and makes no changes.

![Python and Node.js checklist showing nested Python versions and the Homebrew command for uv](docs/python.png)

## Install

```sh
curl -fsS https://setup.tamir.sh | /bin/bash
```

Run as yourself, without `sudo`. Setup downloads and verifies [Gum](https://github.com/charmbracelet/gum), then opens the same wizard. Review your choices and type `install` to approve. Some steps require an administrator password or App Store sign-in.

Setup skips software it detects and preserves existing configuration. If you pause, the summary shows how to resume.

**Match Oz’s Dock layout** is optional under **macOS settings**. Review the new order and type `dock` to replace your pins. Setup saves a local backup and prints the `--restore-dock` command to undo the change.

Every push to `main` builds and tests the [Cloudflare Worker](worker/) before deploying the bundled installer to [setup.tamir.sh](https://setup.tamir.sh).

[View the live script](https://setup.tamir.sh/install.sh) · [Update the catalog](.agents/skills/update-mac-setup/SKILL.md)

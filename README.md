# Oz’s macOS Setup

I use this script to get new Macs up and running quickly. I choose which of my favorite apps, tools, and settings I want, and the script handles the setup for me.

![Welcome screen with a pixel art Mac displaying a sunset](docs/welcome.png)

## Preview your setup

On **Apple Silicon with macOS 15 or later**, save [install.sh](install.sh) to Downloads and open Terminal. The built-in Bash is all you need to start.

```sh
/bin/bash ~/Downloads/install.sh --dry-run
```

Use **↑ ↓** to move, **Space** to select, **Tab** to expand a group and **I** to inspect a command. Press **Enter** to continue or **Esc** to go back. A dry run ends with your plan and makes no changes.

![Python and Node.js checklist showing nested Python versions and the Homebrew command for uv](docs/python.png)

## Install

```sh
/bin/bash ~/Downloads/install.sh
```

Run as yourself, without `sudo`. Setup downloads and verifies [Gum](https://github.com/charmbracelet/gum), then opens the same wizard. Review your choices and type `install` to approve. Some steps require an administrator password or App Store sign-in.

Setup skips software it detects and preserves existing configuration. If you pause, the summary shows how to resume.

[Browse the installer](install.sh) · [Update the catalog](.agents/skills/update-mac-setup/SKILL.md)

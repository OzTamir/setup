# Oz’s macOS Setup

I use this script to get new Macs up and running quickly. I choose which of my favorite apps, tools, and settings I want, and the script handles the setup for me.

![Welcome screen with a pixel art Mac displaying a sunset](docs/welcome.png)

## Install

Open Terminal on an **Apple Silicon Mac running macOS 15 or later**. Run this as yourself, without `sudo`. You can [read the script](install.sh) first.

```sh
curl -fsS https://setup.tamir.sh | bash
```

Setup downloads and verifies [Gum](https://github.com/charmbracelet/gum), then opens the wizard. Review your choices and type `install` once to run the full plan. Some steps may need an administrator password or sign-in.

Setup skips software it detects and preserves existing configuration.

## Preview your setup

A dry run walks through the same wizard and prints your plan without making changes.

```sh
curl -fsS https://setup.tamir.sh | bash -s -- --dry-run
```

Use **↑ ↓** to move, **Space** to select, **Tab** to expand a group and **I** to inspect a command. Press **Enter** to continue or **Esc** to go back.

![Python and Node.js checklist showing nested Python versions and the Homebrew command for uv](docs/python.png)

Every push to `main` builds and tests the [Cloudflare Worker](worker/) before deploying the bundled installer to [setup.tamir.sh](https://setup.tamir.sh).

[View the live script](https://setup.tamir.sh/install.sh) · [Update the catalog](.agents/skills/update-mac-setup/SKILL.md)

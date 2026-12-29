# Mac setup

For Apple Silicon Macs on macOS 15 or later. Open Terminal as your normal user, without `sudo`. Installation needs internet access and administrator privileges.

## Try it from this checkout

```sh
/bin/bash install.sh --dry-run
/bin/bash install.sh
```

Both commands open the same welcome screen, checklists and review. With `--dry-run`, press **Enter** on **Show plan** to print your choices and exit. The report separates what would be set up from existing items, protected settings and manual steps. It stays in Terminal after the wizard closes. There are no downloads, sign-ins or changes to your Mac.

The full-screen wizard runs on macOS’s built-in Bash 3.2 in a terminal at least 40×14. A dry run uses the built-in `less` pager for details. A regular run downloads and verifies [Gum 0.17.0](https://github.com/charmbracelet/gum/releases/tag/v0.17.0) for typed input, scrolling details, retries and progress. No Homebrew, Git or Python is needed to start. To reuse a verified archive, set `MAC_SETUP_GUM_ARCHIVE` to your local `gum_0.17.0_Darwin_arm64.tar.gz` path.

## Choose and review

Press **Enter** on **Get started**. The full wizard has seven pages.

| Page | What’s selected by default |
| --- | --- |
| Developer tools | Git with local identity prompts and ignore patterns, GitHub CLI with optional sign-in, `~/Code`, Cursor (Grok Build), Sublime Text, Visual Studio Code and full Xcode |
| Python & Node.js | uv, latest stable Python, pipx, NVM, Node.js LTS and pnpm |
| Terminal & shell | jq, ripgrep, tmux, snitch, Ghostty, Oh My Zsh with seven plugins and a single-line Starship prompt |
| Everyday & work | 1Password, Chrome, Mimestream, Spotify, Obsidian, Tailscale, Notion, Slack, Zoom, Linear and Figma |
| AI & utilities | ChatGPT, Codex CLI, Google Gemini, FluidVoice, Rex, Raycast, Rectangle Pro, BetterDisplay, OpenLogi and Amphetamine |
| Media & design | VLC, FFmpeg, ImageMagick, yt-dlp, Blender, OrcaSlicer, Autodesk Fusion and Adobe Creative Cloud |
| macOS settings | Dark appearance, natural scrolling off, Dock recents off, tiling off, Finder icon view and external drives on the desktop |

- **↑ / ↓** moves between items. **Space** toggles one. **A** selects all or clears a fully selected page. Empty pages are fine.
- **I** shows the focused item’s purpose, commands and caveats. Press `q` to close the viewer.
- **Enter** saves the page and advances. **Esc** discards edits on that page and goes back. You can also use **→** and **←**.
- On **Review**, use **↑ / ↓** to focus a page and **E** to edit it. Saving or cancelling returns to Review. **I** opens the full plan, including dependencies, skipped items and manual reminders. **Q** quits from Review.
- On a regular run, choose **Continue** and type `install` to approve the first changes. An empty response returns to Review. A dry run ends at the plan and never asks for approval.

### Nested choices

Press **Tab** on a group or one of its options to collapse or expand it. The fraction beside a collapsed group shows how many of its options are selected. Collapsing keeps every choice, including when you go back or edit from Review.

| Group | Options |
| --- | --- |
| Git | Ask for Git name and email, global Git ignore file |
| GitHub CLI (gh) | Sign in to GitHub |
| Python (uv) | Latest stable by default, plus any specific versions you choose. Clear all versions for uv alone. |
| Oh My Zsh | Git, macOS, z, Terraform, autosuggestions, completions and syntax highlighting |
| Starship CLI | Custom Starship prompt. Clear the prompt for the CLI alone. |

**Space** on a parent turns off the group. Turning it back on restores your previous choices during this run. Selecting an individual child while the parent is off enables just that child and its parent. Existing tools are skipped independently of their children. With `--only`, you can request Git settings alone without installing Homebrew Git.

## Run a smaller setup

```sh
/bin/bash install.sh --list
/bin/bash install.sh --explain pref-tiling
/bin/bash install.sh --dry-run --only editors,vlc
/bin/bash install.sh --only python-312,gh,ghostty --dry-run
/bin/bash install.sh --dry-run | less
/bin/bash install.sh --only shell,git-ignore
```

`--list` prints group and item IDs. `--explain ID` shows one item’s setup steps. Both work offline.

When output is redirected or no interactive terminal is available, `--dry-run` prints the initial plan without prompts. Piping the script *into* Bash still opens the wizard when its output goes to Terminal.

`--only` accepts those stable IDs and shows just the relevant pages. A group includes **all** its items, even optional ones. Choose `python-latest` or `python-312` for one interpreter. The `python` group selects every offered version. Setup adds dependencies only when needed.

Use `cursor` and `vscode` as aliases for `grok-build-app` and `visual-studio-code` with `--only` or `--explain`. [Homebrew lists Cursor as Grok Build](https://formulae.brew.sh/cask/grok-build-app). Setup checks for both `Cursor.app` and `Grok Build.app` before installing.

## Install and resume

Installation runs in up to five groups in dependency order. After the first, press **Enter** to continue, **I** to inspect, **S** to skip a group or **Esc** to pause. On failure, retry, skip or stop. Completed work stays in place. The summary lists manual steps and `--only` arguments for unfinished tasks.

- [Homebrew](https://docs.brew.sh/Installation) can install Apple Command Line Tools. Follow the Apple prompts. Vendor installers may also ask for administrator access.
- Setup checks common paths, app bundles, receipts, files and individual preferences before applying changes. Custom locations can escape detection. Conflicting or uncertain settings stay intact. A conflict skips the whole preference group. Unchecking an item leaves it installed.
- Existing shell startup files, Git configuration and Starship templates stay intact. Check the summary for missing shell lines. Managed features live in `~/.config/mac-setup/`. Open a new terminal afterward. Some preferences take effect at the next sign-in.
- Xcode is a large download. Sign in to the App Store for [mas](https://github.com/mas-cli/mas#app-store-apple-account-requirements) or defer the apps. Install Lightroom and Photoshop after signing in to Creative Cloud. Complete permissions, licenses and network connections in each app.

## Distribution

This checkout is for local review. Once HTTPS hosting has been configured and verified, the intended command is

```sh
curl -fsSL --proto '=https' https://setup.tamir.sh | /bin/bash
```

Serve the reviewed `install.sh` as plain text over HTTPS. A [bare hostname defaults to HTTP](https://everything.curl.dev/cmdline/urls/scheme.html). The script reads prompts from `/dev/tty` and waits for the final compound command before starting.

Piping trusts the HTTPS origin. For independent verification, save the script, compare its SHA-256 with a trusted digest and review it before running. Gum and Homebrew bootstraps use pinned SHA-256 checksums. Shell checkouts use pinned Git commits. App and runtime versions follow upstream catalogs.

## Maintain the setup

Open this repository on the reference Mac and invoke [`$update-mac-setup`](.agents/skills/update-mac-setup/SKILL.md) to compare installed software and portable preferences with the catalog. Only the maintenance helper requires Python 3.9+. Keep inventory reports, private configuration, personal Git values and credentials out of Git.

```sh
/bin/bash -n install.sh
/bin/bash tests/run.sh
/usr/bin/expect tests/terminal.exp
```

Tests use temporary homes. Set `MAC_SETUP_GUM_ARCHIVE` to run terminal tests offline. Before release, test real downloads, Apple prompts, App Store sign-in, a fresh login shell and a second run on a disposable Mac.

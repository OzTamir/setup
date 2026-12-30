---
name: update-mac-setup
description: Compare the main Mac with the OzTamir/setup installer and refresh its public app catalog, terminal configuration, or portable macOS preferences. Use for periodic setup reviews and requested additions or removals.
---

# Update Mac Setup

Work in the setup checkout on the reference Mac. The installer targets a fresh Mac. Do not apply the installer to the reference machine during an audit.

## Compare

1. Inspect the working tree, `README.md`, the catalog and the dispatch for `--list`. Preserve unrelated edits. Run the following from the repo root in a trusted checkout. Python 3.9+ is only a maintenance dependency.

   ```sh
   /bin/bash install.sh --list | python3 -I -B .agents/skills/update-mac-setup/scripts/inventory.py
   ```

2. Keep the report local. `review` marks candidates missing from the menu. Check formulae and casks by token, apps by bundle name and tools and preferences against the implementation. The helper reads public Homebrew receipts, filters app names using the catalog and cached public cask names, checks a few shell features and queries individual preferences. Private taps, unmatched bundles, unrecognized values and package dependencies can be invisible. Missing software alone is insufficient evidence for removal.
3. Offer individual additions, removals and default changes, grouped for readability. Respect past exclusions. A tool can be present on the reference machine and intentionally omitted. Creative Cloud covers Adobe app installation. For an audit-only request, stop after reporting.

## Update and verify

- Confirm each package against the current public Homebrew or vendor listing, including the app artifact, publisher, architecture and license requirements. Check the minimum macOS version in [Apple’s Xcode listing](https://apps.apple.com/us/app/xcode/id497799835) against `xcode_min_os` and its tests. Keep large downloads and sign-in steps explicit.
- Keep group and item IDs stable for `--only`. In `setup_catalog`, define dependencies before consumers. Assign execution stages in `setup_group` and map every item to one of the seven checklist pages in `setup_page_for`. Page order and installation order are independent. Remember that a group selector includes optional items.
- Compare pinned apps in order with `dock_defaults`. Include only approved public apps and portable stack settings. Keep picker results and edits local to the run. Never copy bookmarks, personal paths, pinned documents, Dock plists or backups. Test **Select Dock Order** with installed and selected apps, cancellation, reset and dry run. Keep the separate confirmation and test writes in a temporary preferences domain.
- Maintain the Git, GitHub CLI, Python, Oh My Zsh and Starship groups in `ui_page_rows`. Use existing dependencies where applicable. Git settings are grouped for display and work independently with `--only`. Preserve implicit dependencies so that a protected prompt can skip installing Starship.
- Keep checklist rows consecutive even on tall screens. Check **Tab** to collapse or expand, **Space** to toggle a group or child, restored choices after Back and Review, and `--only` with a child on its own. For renamed packages, verify selectors, old and new app names, command links and the inventory helper together.
- Keep `setup_option_label`, `setup_explain`, the read-only probe and the actual action in sync. Compare `/bin/bash install.sh --explain ID` with the implementation and verify the new item in a targeted `--only ID --dry-run`. Protect existing and uncertain settings. Drop unneeded dependencies for skipped items.
- Keep Bash 3.2 compatibility and stock macOS startup tools. Bash draws the full-screen checklists and review. Gum handles typed input, the pager, retry menus and formula spinners. Keep typed approval before installation and read interactive input through `/dev/tty` when piped.
- One typed `install` approves the entire plan, including Homebrew dependencies and selected free App Store downloads. Keep the Git identity prompt after downloads. Scope `NONINTERACTIVE=1` to Homebrew's verified installer after visible administrator authentication. Scope `HOMEBREW_NO_ASK=1` to approved package installs.
- Keep formula spinners disconnected from keyboard input and show errors on failure. Leave casks attached to Terminal for administrator prompts. Test unattended dependencies, retry and visible cask prompts.
- Verify that `--dry-run` follows the same checklists and Review, uses the system pager and prints the edited plan without downloading Gum, asking for approval or reaching the installation code. Redirect output to check the initial plan without interaction. Keep private plans out of Git.
- Test all seven pages and a single-item route. Check Space, A, Enter, Esc, item details with I and Q, and editing a focused page with E from Review. Verify all stages run without further group approvals. Check retry, skip and stop with isolated test fixtures, including progress into the next stage after a skipped failure. Verify narrow and wide layouts. Update tests and README with the behavior.
- Keep `python-latest` dynamic and check the offered Python series. Verify pinned NVM, Oh My Zsh and plugin revisions. For Gum, verify the official Darwin ARM64 archive and SHA-256, update the bootstrap, README and terminal test together, then test input, pager and exit codes. Review the Homebrew installer at a specific commit and update the revision and SHA-256 together.
- Recreate only approved settings from portable values. Never import raw dotfiles, preference domains, machine identifiers, private URLs, account information, credentials, histories or the inventory report. Use runtime prompts and native sign-in flows for personal details. Extend the helper only with narrowly scoped, non-sensitive checks.
- Run `/bin/bash -n install.sh`, `/bin/bash tests/run.sh`, `/usr/bin/expect tests/terminal.exp` with terminal access, the comparison again and `git diff --check`. Inspect all proposed changes, including new and staged files, for private data. Report test coverage and any unverified clean-machine behavior. Commit, push or deploy only within the user's authorization.

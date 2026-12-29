#!/bin/bash
# macOS ships Bash 3.2. Keep all execution behind the final compound command.
# shellcheck shell=bash

setup_group() {
    case "$1" in
        dev|python|terminal) phase[group_count]=0 ;;
        shell|version-control) phase[group_count]=1 ;;
        everyday|assistants|utilities|work|editors) phase[group_count]=2 ;;
        media|store) phase[group_count]=3 ;;
        desktop|tweaks|accounts) phase[group_count]=4 ;;
        *) return 1 ;;
    esac
    group_id[group_count]=$1
    title[group_count]=$2
    group_count=$((group_count + 1))
}

# id, kind, initial selection, label, optional app name, optional earlier dependencies
setup_item() {
    group[item_count]=$((group_count - 1))
    id[item_count]=$1
    kind[item_count]=$2
    picked[item_count]=$3
    label[item_count]=$4
    app[item_count]=${5:-}
    requires[item_count]=${6:-}
    item_count=$((item_count + 1))
}

setup_list() {
    local i
    for ((i=0; i<item_count; i++)); do
        printf '%s\t%s\t%s\t%s\t%s\t%s\n' "${group_id[group[i]]}" "${id[i]}" \
            "${kind[i]}" "${picked[i]}" "${label[i]}" "${app[i]}"
    done
}

setup_usage() {
    cat <<'HELP'
Mac setup  ·  Apple Silicon, macOS 15 or later

  /bin/bash install.sh --dry-run          Print the proposed changes
  /bin/bash install.sh --list             Tab-separated catalog with IDs
  /bin/bash install.sh --explain ID       Explain a command or setting
  /bin/bash install.sh --only ID,ID       Review only these groups or items
  /bin/bash install.sh --only ID --dry-run

With redirected output, --dry-run prints the initial plan without prompting.
HELP
}

setup_alias() {
    case "$1" in
        cursor) token=grok-build-app ;;
        vscode) token=visual-studio-code ;;
        *) token=$1 ;;
    esac
}

setup_only() {
    local i token found
    local -a tokens
    case "$1" in ''|,*|*,|*,,*|*[!a-z0-9,+._-]*) return 1 ;; esac
    IFS=, read -r -a tokens <<< "$1"
    for ((i=0; i<item_count; i++)); do picked[i]=0; done
    for token in "${tokens[@]}"; do
        setup_alias "$token"
        found=0
        for ((i=0; i<item_count; i++)); do
            if [[ ${id[i]} == "$token" || ${group_id[group[i]]} == "$token" ]]; then
                picked[i]=1
                found=1
            fi
        done
        if (( !found )); then printf 'Unknown ID: %s\n' "$token" >&2; return 1; fi
    done
}

# Dependencies must precede their consumers. One reverse pass adds transitives.
setup_resolve() {
    local i j dep
    active=("${picked[@]}")
    need_brew=0
    need_clt=0
    selected_count=0
    for ((i=item_count-1; i>=0; i--)); do
        (( active[i] )) || continue
        selected_count=$((selected_count + 1))
        case "${kind[i]}" in
            formula|cask) need_brew=1; need_clt=1 ;;
        esac
        case "${id[i]}" in
            omz|nvm|git-*|gh-login) need_clt=1 ;;
        esac
        for dep in ${requires[i]}; do
            for ((j=0; j<i; j++)); do
                if [[ ${id[j]} == "$dep" ]]; then active[j]=1; break; fi
            done
            if (( j == i )); then printf 'Invalid prerequisite: %s\n' "$dep" >&2; return 1; fi
        done
    done
}

# Read-only probes. 0 = missing, 10 = present, 11 = conflicting or incomplete.
# Never launch a discovered binary. In particular /usr/bin/git can be a CLT stub.
setup_check_app() {
    local bundle=$1 path binary
    for path in "/Applications/$bundle" "$HOME/Applications/$bundle"; do
        [[ -e "$path" || -L "$path" ]] || continue
        [[ -f "$path/Contents/Info.plist" ]] || return 11
        for binary in "$path/Contents/MacOS/"*; do
            if [[ -f "$binary" && -x "$binary" ]]; then return 10; fi
        done
        return 11
    done
    return 0
}

setup_check_package() {
    local token=$1 type=$2 bundle=${3:-} command_name=$1
    local prefix=${brew_bin%/bin/brew} path rack receipt
    local -a bins links
    if [[ -n "$bundle" ]]; then
        setup_check_app "$bundle" || return $?
        # These casks also link a CLI. An unrelated CLI is not the app.
        links=()
        case "$token" in
            grok-build-app)
                setup_check_app Cursor.app || return $?
                path="$prefix/Caskroom/cursor"
                if [[ -e "$path" || -L "$path" ]]; then return 11; fi
                links=(cursor grok-build) ;;
            sublime-text) links=(subl) ;;
            visual-studio-code) links=(code code-tunnel) ;;
            vlc) links=(vlc) ;;
            rex-app) links=(rex) ;;
            openlogi) links=(openlogi) ;;
        esac
        for command_name in "${links[@]}"; do
            path="$prefix/bin/$command_name"
            if [[ -e "$path" || -L "$path" ]]; then return 11; fi
        done
    else
        case "$token" in
            ripgrep) command_name=rg ;;
            imagemagick) command_name=magick ;;
        esac
        bins=("$HOME/.local/bin" "$prefix/bin" /usr/local/bin "$HOME/.cargo/bin" "$HOME/bin")
        case "$token" in
            jq) bins+=(/usr/bin) ;; # Real system jq on recent macOS.
            pnpm) bins+=("$HOME/Library/pnpm" "$HOME/.local/share/pnpm") ;;
        esac
        if [[ "$token" == pnpm || "$token" == codex ]]; then
            if [[ ${NVM_BIN:-} == "$HOME"/.nvm/versions/node/*/bin ]]; then bins+=("$NVM_BIN"); fi
        fi
        for path in "${bins[@]}"; do
            path="$path/$command_name"
            if [[ "$token" == git && "$path" -ef /usr/bin/git ]]; then return 11; fi
            if [[ -f "$path" && -x "$path" ]]; then return 10; fi
            if [[ -e "$path" || -L "$path" ]]; then return 11; fi
        done
    fi
    case "$type" in
        formula)
            rack="$prefix/Cellar/$token"
            for receipt in "$rack"/*/INSTALL_RECEIPT.json; do
                if [[ -f "$receipt" ]]; then return 10; fi
            done ;;
        cask)
            rack="$prefix/Caskroom/$token"
            if [[ -f "$rack/.metadata/INSTALL_RECEIPT.json" ]]; then return 10; fi ;;
        *) return 11 ;;
    esac
    if [[ -e "$rack" || -L "$rack" ]]; then return 11; fi
    return 0
}

# Reject symlinked or non-directory ancestors before creating files in the home tree.
setup_safe_parent() {
    local dir=${1%/*}
    while [[ "$dir" != "$HOME" ]]; do
        [[ "$dir" == "$HOME"/* && ! -L "$dir" && ( ! -e "$dir" || -d "$dir" ) ]] || return 1
        dir=${dir%/*}
    done
}

setup_check_item() {
    local i=$1 key=${id[$1]} file='' p
    case "${kind[i]}" in
        formula|cask) setup_check_package "$key" "${kind[i]}" "${app[i]}"; return $? ;;
        manual) return 12 ;;
    esac
    case "$key" in
        pref-*) setup_check_preference "$key"; return $? ;;
        xcode|amphetamine) setup_check_app "${app[i]}"; return $? ;;
        code-dir)
            if [[ -d "$HOME/Code" ]]; then return 10; fi
            file="$HOME/Code" ;;
        nvm)
            if [[ -s "$HOME/.nvm/nvm.sh" ]]; then
                for p in "$HOME"/.nvm/versions/node/*/bin/node; do
                    [[ -x "$p" ]] && return 10
                done
            fi
            file="$HOME/.nvm" ;;
        omz|plugin-*|prompt)
            file="$HOME/.config/mac-setup/enabled/$key"
            if [[ -f "$file" && -s "$HOME/.config/mac-setup/init.zsh" ]]; then
                case "$key" in
                    omz) p="$HOME/.oh-my-zsh/oh-my-zsh.sh" ;;
                    prompt) p="$HOME/.config/starship.toml" ;;
                    plugin-complete) p="$HOME/.oh-my-zsh/custom/plugins/zsh-completions/src" ;;
                    plugin-suggest) p="$HOME/.oh-my-zsh/custom/plugins/zsh-autosuggestions/zsh-autosuggestions.plugin.zsh" ;;
                    plugin-highlight) p="$HOME/.oh-my-zsh/custom/plugins/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh" ;;
                    *) p="$HOME/.oh-my-zsh/plugins/${key#plugin-}" ;;
                esac
                [[ -e "$p" ]] && return 10
                return 11
            fi
            if [[ "$key" == omz ]]; then
                if [[ -f "$HOME/.oh-my-zsh/oh-my-zsh.sh" ]]; then return 10; fi
                file="$HOME/.oh-my-zsh"
            elif [[ "$key" == prompt ]]; then
                file="$HOME/.config/starship.toml"
            elif [[ -e "$HOME/.oh-my-zsh" && ! -f "$HOME/.config/mac-setup/enabled/omz" ]]; then
                return 11
            fi ;;
        git-ignore|git-identity)
            # Never let Git rewrite a pre-existing config, including included files.
            if [[ -n "${GIT_CONFIG_GLOBAL+x}" || -n "${XDG_CONFIG_HOME:-}" && "$XDG_CONFIG_HOME" != "$HOME/.config" ]]; then return 11; fi
            if [[ "$key" == git-ignore ]]; then
                file="$HOME/.config/git/ignore"
                [[ ! -e "$file" && ! -L "$file" ]] || return 11
            else
                file="$HOME/.gitconfig"
            fi
            for p in "$HOME/.gitconfig" "$HOME/.config/git/config"; do
                if [[ -e "$p" || -L "$p" ]]; then return 11; fi
            done ;;
        python-*)
            [[ -z "${UV_PYTHON_INSTALL_DIR:-}${UV_PYTHON_BIN_DIR:-}${XDG_DATA_HOME:-}${XDG_BIN_HOME:-}" ]] || return 11
            setup_safe_parent "$HOME/.local/bin/python" || return 11
            if [[ "$key" != python-latest ]]; then
                for p in "$HOME"/.local/share/uv/python/cpython-3."${key#python-3}".*-macos-*/bin/python3; do
                    if [[ -x "$p" ]]; then return 10; fi
                done
            fi
            file="$HOME/.local/share/uv/python/.check" ;;
        gh-login)
            [[ -z "${GH_CONFIG_DIR:-}${GITHUB_TOKEN:-}${GH_TOKEN:-}" ]] || return 11
            file="${XDG_CONFIG_HOME:-$HOME/.config}/gh" ;;
        *) return 11 ;;
    esac
    setup_safe_parent "$file" || return 11
    if [[ -L "$file" || -e "$file" ]]; then return 11; fi
    return 0
}

setup_scan() {
    local i j status dep protected=' '
    local -a needed
    ready=0; present=0; preserved=0; manual=0
    for ((i=0; i<item_count; i++)); do
        plan[i]=off
        (( active[i] )) || continue
        status=0
        setup_check_item "$i" || status=$?
        if (( status == 0 )); then
            for dep in ${requires[i]}; do
                if [[ "$protected" == *" $dep "* ]]; then status=11; fi
            done
        fi
        case "$status" in
            0) plan[i]=new ;;
            10) plan[i]=present ;;
            12) plan[i]=manual ;;
            *) plan[i]=keep; protected="$protected${id[i]} " ;;
        esac
    done
    # An installed or protected consumer needs no new prerequisites.
    needed=("${picked[@]}")
    selected_count=0
    for ((i=item_count-1; i>=0; i--)); do
        if (( !needed[i] )); then plan[i]=off; continue; fi
        selected_count=$((selected_count+1))
        case "${plan[i]}" in
            new)
                ready=$((ready+1))
                for dep in ${requires[i]}; do
                    for ((j=0; j<i; j++)); do
                        if [[ ${id[j]} == "$dep" ]]; then needed[j]=1; break; fi
                    done
                done ;;
            present) present=$((present+1)) ;;
            keep) preserved=$((preserved+1)) ;;
            manual) manual=$((manual+1)) ;;
        esac
    done
    active=("${needed[@]}")
    setup_needs -1
}

setup_needs() {
    local i
    need_brew=0; need_clt=0
    for ((i=0; i<item_count; i++)); do
        [[ ${plan[i]} == new ]] || continue
        (( $1 < 0 || phase[group[i]] == $1 )) || continue
        case "${kind[i]}" in formula|cask) need_brew=1; need_clt=1 ;; esac
        case "${id[i]}" in omz|plugin-suggest|plugin-complete|plugin-highlight|nvm|git-*) need_clt=1 ;; esac
    done
}

setup_keep_reason() {
    case "$1" in
        pref-*) reason='preference already set or unreadable' ;;
        git-*) reason='existing Git configuration' ;;
        gh-login) reason='existing GitHub CLI configuration or environment' ;;
        prompt) reason='existing prompt or shell configuration' ;;
        plugin-*|omz) reason='existing or incomplete shell installation' ;;
        python-*) reason='custom Python paths or protected files' ;;
        *) reason='conflicting path or protected dependency' ;;
    esac
}

setup_preview() {
    local i prev=-1 suffix info reason line about action note stage=${1:--1}
    printf '\n  Mac setup   /   %s selected   ·   %s ready   ·   %s present   ·   %s preserved\n' \
        "$selected_count" "$ready" "$present" "$preserved"
    if (( need_clt )); then printf '  Check Apple Command Line Tools and install if missing.\n'; fi
    if (( need_brew )); then printf '  Check Homebrew and prepare the shell environment.\n'; fi
    for ((i=0; i<item_count; i++)); do
        (( active[i] && (stage < 0 || phase[group[i]] == stage) )) || continue
        if (( prev != group[i] )); then
            prev=${group[i]}
            printf '\n  %s\n' "${title[prev]}"
        fi
        case "${plan[i]}" in
            new) info='Set up' ;;
            present) info='Present' ;;
            keep) info='Preserve' ;;
            manual) info='Manual' ;;
            *) info=${plan[i]} ;;
        esac
        suffix=''
        if (( !picked[i] )); then suffix='  + dependency'; fi
        if [[ ${plan[i]} == keep ]]; then
            setup_keep_reason "${id[i]}"
            suffix="  ($reason)"
        fi
        printf '    %-10s  %s%s\n' "$info" "${label[i]}" "$suffix"
        if [[ ${2:-} == explain && ${plan[i]} == new ]]; then
            setup_explain "$i" || return 1
            printf '      %s\n' "$about"
            while IFS= read -r line; do printf '      %s%s%s\n' "$accent" "$line" "$plain"; done <<< "$action"
            printf '      %s\n\n' "$note"
        fi
    done
    printf '\n  Present items are skipped. Conflicting or uncertain settings stay intact.\n'
    if (( !dry )) && [[ -e "$HOME/.zprofile" || -e "$HOME/.zshrc" ]]; then
        printf '  Existing shell files stay intact. Any missing hooks are listed at the end.\n'
    fi
    printf '\n'
}

setup_explain_id() {
    local i about action note token
    setup_alias "$1"
    for ((i=0;i<item_count;i++)); do
        if [[ ${id[i]} == "$token" ]]; then
            setup_explain "$i" || return 1
            printf '\n  %s\n\n%s\n\nSetup steps\n%s\n\n%s\n' "${label[i]}" "$about" "$action" "$note"
            if [[ -n ${requires[i]} ]]; then printf 'Requires %s\n' "${requires[i]}"; fi
            case "${kind[i]}" in
                formula|cask) printf 'Uses Homebrew and Apple Command Line Tools if needed.\n' ;;
            esac
            return 0
        fi
    done
    printf 'Unknown item. Use --list for available IDs.\n' >&2
    return 2
}

setup_preferences_catalog() {
    setup_group desktop 'macOS preferences'
    setup_item pref-dark task 1 'Use Dark appearance'
    setup_item pref-scroll task 1 'Turn off natural scrolling'
    setup_item pref-recents task 1 'Hide recently used apps in the Dock'
    setup_item pref-tiling task 1 'Disable edge, top and Option-drag tiling and tiled window margins'
    setup_item pref-icons task 1 'Use icon view for new Finder windows'
    setup_item pref-drives task 1 'Show external and removable disks on the desktop and hide internal disks'

    setup_group tweaks 'Optional macOS settings'
    setup_item pref-hidden task 0 'Show hidden files in Finder'
    setup_item pref-extensions task 0 'Show all filename extensions'
    setup_item pref-pathbar task 0 'Show the Finder path bar'
    setup_item pref-screenshots task 0 'Save screenshots to ~/Screenshots'
    setup_item pref-period task 0 'Turn off adding a period with double-space'
    setup_item power-sleep manual 0 'In Battery settings, prevent sleep on power adapter when the display is off'
    setup_item input-source manual 0 'Review Spotlight shortcuts before assigning Cmd+Space to the previous input source'
    setup_item home-end manual 0 'Review Home and End key bindings for Windows-style navigation'
    setup_item volumes manual 0 'Review whether to unhide /Volumes system-wide or use Finder > Go > Go to Folder'
}

# 0 absent, 10 present and identical, 11 conflict or uncertain. Never export a domain.
setup_probe_preference() {
    local domain=$1 key=$2 type=$3 want=$4 actual info disk=0 canonical=$1
    local dir="$HOME/Library/Preferences" file="$HOME/Library/Preferences/$1.plist"
    local LC_ALL=C
    if [[ $domain == NSGlobalDomain ]]; then
        canonical=kCFPreferencesAnyApplication
        file="$dir/.GlobalPreferences.plist"
    fi
    [[ ! -L $dir && ! -L $file && ( ! -e $dir || ( -d $dir && -x $dir ) ) ]] || return 11
    if [[ -e $file ]]; then
        [[ -f $file && -r $file ]] || return 11
        # plutil treats periods as key-path separators. defaults uses the literal key.
        if actual=$(/usr/bin/plutil -extract "${key//./\\.}" raw -expect "$type" "$file" 2>&1); then
            [[ $actual == "$want" ]] || return 11
            disk=1
        else
            case "$actual" in
                *'No value at that key path or invalid key path: '*) ;;
                *) return 11 ;;
            esac
        fi
    fi
    if info=$(defaults read-type "$domain" "$key" 2>&1); then
        case "$type:$info" in
            'bool:Type is boolean') if [[ $want == true ]]; then want=1; else want=0; fi ;;
            'string:Type is string') ;;
            *) return 11 ;;
        esac
        actual=$(defaults read "$domain" "$key" 2>/dev/null) || return 11
        [[ $actual == "$want" ]] || return 11
        return 10
    fi
    # An unexpected diagnostic must never be mistaken for a missing key.
    (( !disk )) || return 11
    case "$info" in
        "Error: Could not find key '$key' in domain '$canonical'."|\
        "Error: Could not find key '$key' in domain '$domain'."|\
        *"The domain/default pair of ($domain, $key) does not exist"|\
        *"The domain/default pair of ($canonical, $key) does not exist") return 0 ;;
        "Error: Domain '$domain' not found."|"Error: Domain '$canonical' not found.")
            [[ ! -e $file ]] || return 11 ;;
        *) return 11 ;;
    esac
}

# Keep the displayed commands and applied arguments in sync.
# The caller owns pref_args. The display path stays literal.
setup_preference_values() {
    local task=$1 folder=$2
    case "$task" in
        pref-dark) set -- NSGlobalDomain AppleInterfaceStyle string Dark ;;
        pref-scroll) set -- NSGlobalDomain com.apple.swipescrolldirection bool false ;;
        pref-recents) set -- com.apple.dock show-recents bool false ;;
        pref-tiling)
            set -- com.apple.WindowManager EnableTilingByEdgeDrag bool false \
                   com.apple.WindowManager EnableTopTilingByEdgeDrag bool false \
                   com.apple.WindowManager EnableTilingOptionAccelerator bool false \
                   com.apple.WindowManager EnableTiledWindowMargins bool false ;;
        pref-icons) set -- com.apple.finder FXPreferredViewStyle string icnv ;;
        pref-drives)
            set -- com.apple.finder ShowExternalHardDrivesOnDesktop bool true \
                   com.apple.finder ShowRemovableMediaOnDesktop bool true \
                   com.apple.finder ShowHardDrivesOnDesktop bool false ;;
        pref-hidden) set -- com.apple.finder AppleShowAllFiles bool true ;;
        pref-extensions) set -- NSGlobalDomain AppleShowAllExtensions bool true ;;
        pref-pathbar) set -- com.apple.finder ShowPathbar bool true ;;
        pref-screenshots)
            set -- com.apple.screencapture location string "$folder" ;;
        pref-period) set -- NSGlobalDomain NSAutomaticPeriodSubstitutionEnabled bool false ;;
        *) return 11 ;;
    esac
    pref_args=("$@")
}

# Display text only. Commands are never interpreted or used to apply changes.
setup_explain() {
    local key type plugin
    local -a pref_args
    about=''; action=''; note=''
    [[ ${1:-} =~ ^(0|[1-9][0-9]*)$ ]] || return 1
    key=${id[$1]:-}; type=${kind[$1]:-}
    case "$type" in
        formula|cask) action="brew install --$type $key" ;;
        manual) action='Add a reminder to the final checklist.' ;;
        task) ;;
        *) return 1 ;;
    esac

    case "$key" in
        git) about='Track code changes, create branches and merge work.'
            note='Installs the Homebrew version alongside Apple developer tools.' ;;
        gh) about='Work with GitHub repositories, issues and pull requests in Terminal.'
            note='Sign-in is optional. You can also run gh auth login later.' ;;
        grok-build-app) about='Edit code and work with AI in the Cursor desktop editor.'
            note='Homebrew now installs Grok Build.app. An existing Cursor.app is kept.' ;;
        sublime-text) about='Edit code, markup and prose in a lightweight text editor.'
            note='Includes the subl command. Activate your license in the app.' ;;
        visual-studio-code) about='Edit and debug projects with Visual Studio Code.'
            note='Includes code and code-tunnel. Choose extensions and sync settings in the app.' ;;
        vlc) about='Play local audio and video files or open a network stream.'
            note='Includes the vlc command. File associations are left to you.' ;;
        nvm) about='Switch Node.js versions and start with the current LTS release.'
            action='Fetch a pinned copy of nvm-sh/nvm in a temporary folder.
nvm install --lts
Move the completed installation to ~/.nvm and enable it in Zsh.'
            note='An existing ~/.zshrc may need the setup line added manually.' ;;
        pnpm) about='Install JavaScript packages and run project scripts.'
            note='This setup also selects NVM and Node.js LTS.' ;;
        pipx) about='Run Python command-line apps in isolated environments.'
            note='Setup adds ~/.local/bin to PATH or suggests a profile edit.' ;;
        code-dir) about='Keep local checkouts together in a projects folder.'
            action='mkdir -p "$HOME/Code"'
            note='Creates the folder only. Repositories stay where they are.' ;;
        uv) about='Manage Python versions, environments and project dependencies.'
            note='Setup adds ~/.local/bin to PATH or suggests a profile edit.' ;;
        python-latest|python-3*)
            if [[ $key == python-latest ]]; then
                about='Use the newest stable CPython 3 release in the uv index.'
            else
                about="Use the latest stable CPython 3.${key#python-3} patch offered by uv."
            fi
            action='Resolve the version from the uv download list at install time.
uv python install --no-config "$resolved"'
            note='The first install adds --default if both Python links are free.' ;;
        jq) about='Filter and reshape JSON in shell pipelines.'
            note='Setup uses the macOS copy when available.' ;;
        ripgrep) about='Search source files for text or regular expressions.'
            note='The command is rg. It respects Git ignore rules by default.' ;;
        tmux) about='Split a terminal into panes and reconnect to running sessions.'
            note='Start a session with tmux when needed.' ;;
        snitch) about='Inspect network connections from Terminal.'
            note='Run snitch yourself when you want to inspect connections.' ;;
        ghostty) about='Use a separate terminal app for shells and command-line work.'
            note='Setup leaves your default terminal unchanged.' ;;
        omz) about='Load a Zsh framework with the plugins you choose.'
            action='Fetch a pinned ohmyzsh/ohmyzsh checkout into ~/.oh-my-zsh.
Enable it through ~/.config/mac-setup/init.zsh.'
            note='Existing ~/.zshrc files get a manual follow-up if needed.' ;;
        plugin-git) about='Add convenient Git shortcuts to Zsh.'
            note='Uses the Git plugin bundled with Oh My Zsh.' ;;
        plugin-macos) about='Use shell shortcuts for common Mac and Finder operations.'
            note='Uses the macOS plugin bundled with Oh My Zsh.' ;;
        plugin-z) about='Jump to frequently used directories by typing part of a path.'
            note='The bundled z plugin learns from directories you visit.' ;;
        plugin-terraform) about='Add Terraform shortcuts and shell completions.'
            note='Install the Terraform executable separately if needed.' ;;
        plugin-suggest) about='See command suggestions from your Zsh history as you type.'
            plugin=zsh-autosuggestions
            note='The Oh My Zsh loader activates suggestions in new shells.' ;;
        plugin-complete) about='Add more tab completions for command-line tools.'
            plugin=zsh-completions
            note='The loader extends fpath before Oh My Zsh starts.' ;;
        plugin-highlight) about='Color commands as you type to help spot mistakes.'
            plugin=zsh-syntax-highlighting
            note='The setup loader activates highlighting last.' ;;
        starship) about='Install the command-line program that renders the shell prompt.'
            note='Choose the custom prompt separately to enable it in Zsh.' ;;
        prompt) about='Show the path, Git branch and runtime versions on one line.'
            action='Create ~/.config/starship.toml with bracketed segments.
Enable Starship through ~/.config/mac-setup/init.zsh.'
            note='Includes the Starship program. Existing prompt files stay intact.' ;;
        git-ignore) about='Keep common system files and build artifacts out of commits.'
            action='Create ~/.config/git/ignore with .DS_Store, *.pyc and more.'
            note='Existing global Git settings and ignore files are preserved.' ;;
        git-identity) about='Set the author name and email shown on future commits.'
            action='Prompt locally and save your answers in a new ~/.gitconfig.'
            note='Press Enter to skip either field. Existing files stay intact.' ;;
        1password) about='Store and fill passwords with the 1Password desktop app.'
            note='Sign in to your vault in the app after installation.' ;;
        google-chrome) about='Browse the web and test sites with Chrome DevTools.'
            note='Set up profiles and browser sync separately.' ;;
        mimestream) about='Read and organize Gmail in a native Mac mail app.'
            note='Connect your mail accounts in the app.' ;;
        spotify) about='Listen to music and podcasts on your Mac.'
            note='Sign in to access your library and playlists.' ;;
        obsidian) about='Organize local Markdown notes in linked vaults.'
            note='Open or create a vault after installation.' ;;
        tailscale-app) about='Connect this Mac to your private Tailscale network.'
            note='Sign in and approve network access separately.' ;;
        chatgpt) about='Use ChatGPT from a dedicated Mac app.'
            note='Sign in separately to access your account.' ;;
        codex) about='Work on code with Codex from Terminal.'
            note='Installs the CLI. Run codex to complete sign-in.' ;;
        google-gemini) about='Use Google Gemini from a native Mac app.'
            note='Connect your Google account in the app.' ;;
        fluidvoice) about='Dictate text with local speech recognition.'
            note='Review microphone access when you first use the app.' ;;
        rex-app) about='Keep terminal sessions running and reconnect to them in Rex.'
            note='The cask also links the rex command. Pair devices separately.' ;;
        raycast) about='Launch apps and run shortcuts from the keyboard.'
            note='Set the launcher shortcut after installation.' ;;
        rectangle-pro) about='Move and resize windows using keyboard shortcuts.'
            note='Review Accessibility access and license activation in the app.' ;;
        betterdisplay) about='Adjust display resolution, scaling and brightness.'
            note='Configure each monitor on this Mac.' ;;
        openlogi) about='Customize supported Logitech mice and keyboards.'
            note='The cask also links the openlogi command.' ;;
        notion) about='Open shared pages, databases and notes in the Notion app.'
            note='Sign in to access your workspaces.' ;;
        slack) about='Chat with your team in channels and direct messages.'
            note='Sign in to your workspaces separately.' ;;
        zoom) about='Join video meetings and share your screen.'
            note='Approve camera, microphone or screen access when needed.' ;;
        linear) about='Track issues, projects and engineering work.'
            note='Sign in to open your workspace.' ;;
        figma) about='Edit interface designs and review prototypes on your Mac.'
            note='Sign in to open your team files.' ;;
        ffmpeg) about='Convert, trim and inspect video and audio from Terminal.'
            note='Run ffmpeg to process files or ffprobe to inspect them.' ;;
        imagemagick) about='Resize, convert and process images in batches.'
            note='Use the magick command in Terminal.' ;;
        yt-dlp) about='Save media from supported sites using the command line.'
            note='FFmpeg is useful for combining separate audio and video tracks.' ;;
        blender) about='Model, animate and render 3D scenes.'
            note='Set up add-ons separately.' ;;
        orcaslicer) about='Prepare 3D models for printing and preview each layer.'
            note='Choose a printer and filament profile in the app.' ;;
        autodesk-fusion) about='Design mechanical parts and prepare them for manufacturing.'
            note='The vendor installer may need your input and an Autodesk login.' ;;
        adobe-creative-cloud) about='Manage Adobe desktop apps and updates.'
            note='Sign in, then install Lightroom and Photoshop separately.' ;;
        mas) about='Get Mac App Store apps from Terminal.'
            note='Setup includes mas when a selected App Store app needs it.' ;;
        amphetamine) about='Keep this Mac awake during long jobs.'
            action='mas get 937984704'
            note='Sign in to the App Store or defer this download.' ;;
        xcode) about='Build and debug Apple apps with the full Xcode IDE.'
            action='mas get 497799835'
            note='Large App Store download. Sign in or choose to get it later.' ;;
        pref-dark) about='Give macOS and supported apps a dark appearance.' ;;
        pref-scroll) about='Reverse the default scrolling direction for this user.' ;;
        pref-recents) about='Hide the recent apps section while keeping your Dock pins.' ;;
        pref-tiling) about='Turn off edge, top and Option-drag tiling and tile margins.' ;;
        pref-icons) about='Use icons as the default view for new Finder windows.' ;;
        pref-drives) about='Show external and removable media on the desktop. Hide internal disks.' ;;
        pref-hidden) about='Reveal hidden files and folders in Finder, including dotfiles.' ;;
        pref-extensions) about='Show file extensions such as .jpg and .sh in Finder.' ;;
        pref-pathbar) about='Show the folder hierarchy at the bottom of Finder windows.' ;;
        pref-screenshots) about='Keep new screenshots in ~/Screenshots instead of on the desktop.' ;;
        pref-period) about='Keep two spaces when you press the space bar twice.' ;;
        power-sleep) about='Keep jobs running while plugged in with the display off.'
            note='Review sleep options in System Settings under Battery.' ;;
        input-source) about='Consider Cmd+Space for switching keyboard input sources.'
            note='Check the Spotlight shortcut first to avoid a conflict.' ;;
        home-end) about='Review Windows-style Home and End behavior for text editing.'
            note='Keyboard bindings stay unchanged.' ;;
        volumes) about='Find mounted disks through the /Volumes folder.'
            note='Use Finder > Go > Go to Folder to avoid a system-wide change.' ;;
        gh-login) about='Connect GitHub CLI to your account using a browser.'
            action='gh auth login --hostname github.com --web --git-protocol https'
            note='Setup checks for a session first. You can sign in later.' ;;
        *) return 1 ;;
    esac

    case "$key" in
        plugin-*)
            if [[ -n ${plugin:-} ]]; then
                action="Fetch a pinned zsh-users/$plugin checkout.
Place it in ~/.oh-my-zsh/custom/plugins/$plugin."$'\n'
            fi
            action+="Create ~/.config/mac-setup/enabled/$key." ;;
        pref-*)
            setup_preference_values "$key" '"$HOME/Screenshots"' || return 1
            set -- "${pref_args[@]}"
            if [[ $key == pref-screenshots ]]; then action='mkdir "$HOME/Screenshots"'; fi
            while (( $# )); do
                if [[ -n $action ]]; then action+=$'\n'; fi
                action+="defaults write $1 $2 -$3 $4"
                shift 4
            done
            note='Only missing settings are written. A conflict skips this item.' ;;
    esac
    return 0
}
setup_preference_task() {
    local action=$1 task=$2 status pending=0 folder="$HOME/Screenshots"
    local -a pref_args
    if [[ $task == pref-screenshots ]]; then
        [[ ! -L $folder && ( ! -e $folder || ( -d $folder && -w $folder && -x $folder ) ) ]] || return 11
    fi
    setup_preference_values "$task" "$folder" || return 11
    set -- "${pref_args[@]}"
    while (( $# )); do
        status=0
        setup_probe_preference "$1" "$2" "$3" "$4" || status=$?
        case "$status" in 0) pending=1 ;; 10) ;; *) return 11 ;; esac
        if [[ $task == pref-screenshots && ! -d $folder ]]; then
            pending=1
            if [[ $action == apply ]]; then mkdir "$folder" || return 1; fi
        fi
        if [[ $action == apply && $status == 0 ]]; then
            defaults write "$1" "$2" "-$3" "$4" || return 1
        fi
        shift 4
    done
    (( pending )) || return 10
}

setup_check_preference() {
    setup_preference_task check "$1"
}

setup_apply_preference() {
    # Recheck the complete group before writing even one missing key.
    setup_check_preference "$1" || return $?
    setup_preference_task apply "$1"
}

setup_main() {
    local dry=0 resume_review=0 only='' status reply choice bold='' plain='' accent='' muted='' warn=''
    local item_count=0 group_count=0 need_clt need_brew selected_count ready present preserved manual
    local -a group_id title group id kind picked initial active label app requires phase stages plan remembered
    remembered=()
    local brew_bin=/opt/homebrew/bin/brew gum_bin='' rows cols width
    stages=('Developer tools' 'Shell and Git' 'Applications' 'Media and App Store' 'Mac and accounts')
    export PATH=/usr/bin:/bin:/usr/sbin:/sbin
    unset CDPATH
    setup_catalog || return 1
    while (( $# )); do
        case "$1" in
            --help|-h) setup_usage; return 0 ;;
            --list) setup_list; return 0 ;;
            --dry-run) dry=1 ;;
            --explain)
                if [[ $# -ne 2 ]]; then setup_usage >&2; return 2; fi
                setup_explain_id "$2"; return $? ;;
            --only)
                if [[ -n "$only" || -z "${2:-}" ]]; then setup_usage >&2; return 2; fi
                only=$2; shift ;;
            *) setup_usage >&2; return 2 ;;
        esac
        shift
    done
    if (( !dry )); then setup_usage; return 0; fi
    if [[ -n "$only" ]]; then setup_only "$only" || return 2; fi
    initial=("${picked[@]}")
    setup_resolve || return 1
    if (( dry )); then
        setup_scan
        setup_preview
        printf '  Dry run. No downloads or changes.\n'
        return 0
    fi
}

setup_catalog() {
    setup_group dev 'Development'
    setup_item git formula 1 'Git'
    setup_item gh formula 1 'GitHub CLI'
    setup_item nvm task 1 'NVM and the current Node.js LTS'
    setup_item pnpm formula 1 'pnpm' '' nvm
    setup_item pipx formula 1 'pipx and the local bin directory on PATH'
    setup_item code-dir task 1 'Create ~/Code'

    setup_group python 'Python'
    setup_item uv formula 1 'uv Python manager'
    setup_item python-latest task 1 'Latest stable CPython available from uv' '' uv
    local minor
    for minor in 15 14 13 12 11; do
        setup_item "python-3$minor" task 0 "CPython 3.$minor (latest patch)" '' uv
    done

    setup_group terminal 'Terminal tools'
    setup_item jq formula 1 'jq'
    setup_item ripgrep formula 1 'ripgrep'
    setup_item tmux formula 1 'tmux'
    setup_item snitch formula 1 'snitch'
    setup_item ghostty cask 1 'Ghostty' 'Ghostty.app'

    setup_group shell 'Zsh and prompt'
    setup_item omz task 1 'Oh My Zsh'
    setup_item plugin-git task 1 'Git plugin' '' omz
    setup_item plugin-macos task 1 'macOS plugin' '' omz
    setup_item plugin-z task 1 'z directory jumping' '' omz
    setup_item plugin-terraform task 1 'Terraform plugin (shell integration only)' '' omz
    setup_item plugin-suggest task 1 'Zsh autosuggestions' '' omz
    setup_item plugin-complete task 1 'Additional Zsh completions' '' omz
    setup_item plugin-highlight task 1 'Zsh syntax highlighting' '' omz
    setup_item starship formula 0 'Starship binary'
    setup_item prompt task 1 'One-line Starship prompt with bracketed branch and runtimes' '' starship

    setup_group version-control 'Git settings'
    setup_item git-ignore task 1 'Global ignore file for OS and build artifacts'
    setup_item git-identity task 1 'Ask locally for missing Git name and email'

    setup_group editors 'Code editors'
    setup_item grok-build-app cask 1 'Cursor (Grok Build)' 'Grok Build.app'
    setup_item sublime-text cask 1 'Sublime Text' 'Sublime Text.app'
    setup_item visual-studio-code cask 1 'Visual Studio Code' 'Visual Studio Code.app'

    setup_group everyday 'Everyday apps'
    setup_item 1password cask 1 '1Password' '1Password.app'
    setup_item google-chrome cask 1 'Google Chrome' 'Google Chrome.app'
    setup_item mimestream cask 1 'Mimestream' 'Mimestream.app'
    setup_item spotify cask 1 'Spotify' 'Spotify.app'
    setup_item obsidian cask 1 'Obsidian' 'Obsidian.app'
    setup_item tailscale-app cask 1 'Tailscale' 'Tailscale.app'

    setup_group assistants 'AI and voice tools'
    setup_item chatgpt cask 1 'ChatGPT' 'ChatGPT.app'
    setup_item codex cask 1 'Codex CLI'
    setup_item google-gemini cask 1 'Google Gemini' 'Gemini.app'
    setup_item fluidvoice cask 1 'FluidVoice' 'FluidVoice.app'
    setup_item rex-app cask 1 'Rex' 'Rex.app'

    setup_group utilities 'Desktop utilities'
    setup_item raycast cask 1 'Raycast' 'Raycast.app'
    setup_item rectangle-pro cask 1 'Rectangle Pro' 'Rectangle Pro.app'
    setup_item betterdisplay cask 1 'BetterDisplay' 'BetterDisplay.app'
    setup_item openlogi cask 1 'OpenLogi' 'OpenLogi.app'

    setup_group work 'Collaboration'
    setup_item notion cask 1 'Notion' 'Notion.app'
    setup_item slack cask 1 'Slack' 'Slack.app'
    setup_item zoom cask 1 'Zoom' 'zoom.us.app'
    setup_item linear cask 1 'Linear' 'Linear.app'
    setup_item figma cask 1 'Figma' 'Figma.app'

    setup_group media 'Media and design'
    setup_item vlc cask 1 'VLC' 'VLC.app'
    setup_item ffmpeg formula 1 'FFmpeg'
    setup_item imagemagick formula 1 'ImageMagick'
    setup_item yt-dlp formula 1 'yt-dlp'
    setup_item blender cask 1 'Blender' 'Blender.app'
    setup_item orcaslicer cask 1 'OrcaSlicer' 'OrcaSlicer.app'
    setup_item autodesk-fusion cask 1 'Autodesk Fusion (vendor installer)' 'Autodesk Fusion.app'
    setup_item adobe-creative-cloud cask 1 'Adobe Creative Cloud (install Lightroom and Photoshop after sign-in)' 'Utilities/Adobe Creative Cloud/ACC/Creative Cloud.app'

    setup_group store 'App Store'
    setup_item mas formula 0 'Mac App Store CLI'
    setup_item amphetamine task 1 'Amphetamine (requires App Store sign-in)' 'Amphetamine.app' mas
    setup_item xcode task 1 'Full Xcode (large download, requires App Store sign-in)' 'Xcode.app' mas

    setup_preferences_catalog
    setup_group accounts 'GitHub sign-in'
    setup_item gh-login task 1 'Offer GitHub browser login with gh' '' gh
}

# Keep this as the final, complete command. A truncated pipe cannot start setup.
if [[ -z "${BASH_SOURCE[0]:-}" || "${BASH_SOURCE[0]}" == "$0" ]]; then
    setup_main "$@"
    exit $?
fi

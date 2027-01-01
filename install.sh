#!/bin/bash
# macOS ships Bash 3.2. Keep all execution behind the final compound command.
# shellcheck shell=bash

setup_group() {
    case "$1" in
        dev|python|terminal) phase[group_count]=0 ;;
        shell) phase[group_count]=1 ;;
        everyday|assistants|utilities|work|editors) phase[group_count]=2 ;;
        media|store) phase[group_count]=3 ;;
        desktop|tweaks|version-control|accounts) phase[group_count]=4 ;;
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

  /bin/bash install.sh                    Customize and review
  /bin/bash install.sh --dry-run          Choose items and print the plan only
  /bin/bash install.sh --list             Tab-separated catalog with IDs
  /bin/bash install.sh --explain ID       Explain a command or setting
  /bin/bash install.sh --only ID,ID       Review only these groups or items
  /bin/bash install.sh --only ID --dry-run
  /bin/bash install.sh --restore-dock ID   Review a local Dock backup

With redirected output, --dry-run prints the initial plan without prompting.
The installer always asks before applying a selection. Run as yourself.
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

# Called after preflight, tty setup and installation of the scratch cleanup trap.
setup_bootstrap_gum() {
    # Gum 2.0.2 ignores Space in choose (charmbracelet/gum#1143).
    local version=0.17.0
    local expected=e2a4b8596efa05821d8c58d0c1afbcd7ad1699ba69c689cc3ff23a4a99c8b237
    local name="gum_${version}_Darwin_arm64" url tmp archive digest answer
    gum_bin=''
    if [[ $(/usr/bin/uname -sm) != 'Darwin arm64' ]]; then
        printf 'The setup menu requires a native Apple Silicon terminal.\n' >&2
        return 1
    fi
    if [[ ${1:-} == --offline && -z ${MAC_SETUP_GUM_ARCHIVE:-} ]]; then
        printf 'Set MAC_SETUP_GUM_ARCHIVE to the local %s.tar.gz archive.\n' "$name" >&2
        return 1
    fi
    [[ -n ${scratch:-} && -d $scratch ]] || return 1
    tmp=$(/usr/bin/mktemp -d "$scratch/menu.XXXXXXXX") || return 1
    archive="$tmp/menu.tar.gz"
    url="https://github.com/charmbracelet/gum/releases/download/v$version/$name.tar.gz"
    while :; do
        if [[ ${MAC_SETUP_GUM_ARCHIVE+x} ]]; then
            # Verify and extract the same private copy, even if the original changes.
            if [[ ! -f $MAC_SETUP_GUM_ARCHIVE ]] || ! /bin/cat < "$MAC_SETUP_GUM_ARCHIVE" > "$archive"; then
                printf 'Check that MAC_SETUP_GUM_ARCHIVE points to a readable %s.tar.gz file.\n' "$name" >&2
                return 1
            fi
        else
            printf 'Downloading Gum %s for this session…\n' "$version" >&2
            if ! /usr/bin/curl -q -fsSL --proto '=https' --proto-redir '=https' \
                --connect-timeout 12 --max-time 90 -o "$archive" "$url"; then
                printf 'Check your connection to GitHub. [r] Retry or [Enter] cancel > ' >&2
                IFS= read -r answer || return 1
                case "$answer" in r|R|retry) continue ;; *) return 1 ;; esac
            fi
        fi
        digest=$(/usr/bin/openssl dgst -sha256 < "$archive") || return 1
        if [[ ${digest##* } != "$expected" ]]; then
            printf 'Gum checksum mismatch. Discard this download and verify the release before trying again.\n' >&2
            return 1
        fi
        break
    done
    if ! /usr/bin/tar -xOzf "$archive" "$name/gum" > "$tmp/gum" ||
        ! /bin/chmod 700 "$tmp/gum" || ! "$tmp/gum" --version >/dev/null; then
        printf 'Cannot start Gum. Check free space and choose a TMPDIR that allows executables.\n' >&2
        return 1
    fi
    gum_bin="$tmp/gum"
}

# Read-only probes. 0 = missing, 10 = present, 11 = conflicting or incomplete, 12 = manual.
# Never launch a discovered binary. In particular /usr/bin/git can be a CLT stub.
setup_check_app() {
    local bundle=$1 expected_id=${2:-} path binary
    for path in "/Applications/$bundle" "$HOME/Applications/$bundle"; do
        [[ -e "$path" || -L "$path" ]] || continue
        [[ -f "$path/Contents/Info.plist" ]] || return 11
        if [[ -n "$expected_id" ]]; then
            [[ $(/usr/bin/plutil -extract CFBundleIdentifier raw -o - "$path/Contents/Info.plist" 2>/dev/null) == "$expected_id" ]] || return 11
        fi
        for binary in "$path/Contents/MacOS/"*; do
            if [[ -f "$binary" && -x "$binary" ]]; then return 10; fi
        done
        return 11
    done
    return 0
}

setup_check_package() {
    local token=$1 type=$2 bundle=${3:-} command_name=$1
    local prefix=${brew_bin%/bin/brew} path rack receipt expected_id=''
    local -a bins links
    if [[ -n "$bundle" ]]; then
        # Plotly also ships orca.app, which can occupy the same path.
        if [[ "$token" == orca ]]; then expected_id=com.stablyai.orca; fi
        setup_check_app "$bundle" "$expected_id" || return $?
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
            orca)
                # Without a verified app, preserve any existing release or RC.
                for path in "$prefix/Caskroom/orca" "$prefix/Caskroom/orca@rc"; do
                    if [[ -e "$path" || -L "$path" ]]; then return 11; fi
                done
                links=(orca) ;;
            vlc|openscreen) links=("$token") ;;
            rex-app) links=(rex) ;;
            openlogi) links=(openlogi) ;;
            obsidian) links=(obsidian) ;;
            betterdisplay) links=(betterdisplaycli) ;;
            blender) links=(blender) ;;
            tailscale-app)
                # The vendor package puts its launcher outside the Homebrew prefix.
                path=/usr/local/bin/tailscale
                if [[ -e "$path" || -L "$path" ]]; then return 11; fi ;;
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

setup_xcode_supported() {
    local major minor patch version
    version=$(sw_vers -productVersion) || return 1
    IFS=. read -r major minor patch <<< "$version"
    [[ "$major" =~ ^[0-9]+$ && "$minor" =~ ^[0-9]+$ ]] || return 1
    (( major > ${xcode_min_os%.*} || (major == ${xcode_min_os%.*} && minor >= ${xcode_min_os#*.}) ))
}

setup_check_item() {
    local i=$1 key=${id[$1]} file='' p
    case "${kind[i]}" in
        formula|cask) setup_check_package "$key" "${kind[i]}" "${app[i]}"; return $? ;;
        manual) return 12 ;;
    esac
    case "$key" in
        dock) setup_check_dock; return $? ;;
        pref-*) setup_check_preference "$key"; return $? ;;
        xcode)
            setup_check_app "${app[i]}" || return $?
            setup_xcode_supported || return 12
            return 0 ;;
        amphetamine) setup_check_app "${app[i]}"; return $? ;;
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
    ready=0; present=0; preserved=0; manual=0; dock_summary=''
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
        dock)
            reason='Dock is managed, unreadable or changed during review'
            if [[ -n "${dock_restore:-}" ]]; then reason='check the Dock backup ID and permissions'; fi ;;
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
    local i prev=-1 suffix info reason line about action note
    printf '\n  Mac setup   /   %s selected   ·   %s ready   ·   %s present   ·   %s preserved\n' \
        "$selected_count" "$ready" "$present" "$preserved"
    if (( need_clt )); then printf '  Check Apple Command Line Tools and install if missing.\n'; fi
    if (( need_brew )); then
        printf '  Check Homebrew and prepare the shell environment.\n'
        printf '  Homebrew installs required dependencies with each approved package.\n'
    fi
    for ((i=0; i<item_count; i++)); do
        (( active[i] )) || continue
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
        elif [[ ${plan[i]} == manual && ${id[i]} == xcode ]]; then
            suffix="  (App Store requires macOS $xcode_min_os or later)"
        fi
        printf '    %-10s  %s%s\n' "$info" "${label[i]}" "$suffix"
        if [[ ${id[i]} == dock && -n "$dock_summary" ]]; then
            printf '      %s\n' "$dock_summary"
            if [[ ${plan[i]} == new ]]; then printf '      Replacing pins requires separate approval.\n'; fi
            # The editable draft may contain unavailable apps. Only show
            # the resolved pins here, even in the expanded plan.
            if [[ ${1:-} == explain && ${plan[i]} == new ]]; then
                setup_explain "$i" || return 1
                printf '      %s\n\n' "$note"
            fi
            continue
        fi
        if [[ ${1:-} == explain && ${plan[i]} == new ]]; then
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

# Screen navigation. Run the widgets on a real terminal, reserving stdout for results.
setup_dimensions() {
    local size
    size=$(stty size 2>/dev/null) || size=''
    read -r rows cols <<< "$size"
    (( rows > 0 )) || rows=24
    (( cols > 0 )) || cols=80
    width=$((cols - 6))
    if (( width < 34 || rows < 14 )); then
        setup_leave_screen
        printf 'Enlarge Terminal to at least 40 columns and 14 rows, then restart setup.\n' >&2
        exit 2
    fi
}

# Gum owns wizard prompts, the document viewer and formula spinners. Checklists use
# one terminal frame so the focused row and its explanation move together.
ui_restore() {
    if [[ -n "${saved_tty:-}" ]]; then
        /bin/stty "$saved_tty" 2>/dev/null || :
        saved_tty=''
    fi
}

setup_leave_screen() {
    ui_restore
    if [[ ${in_screen:-0} == 1 ]]; then
        printf '\033[0m\033[?25h\033[?1049l'
        in_screen=0
    fi
}

ui_key() {
    local ch tail='' next LC_ALL=C
    IFS= read -r -n 1 ch || setup_ui_error 130
    case "$ch" in
        $'\033')
            # Bash 3.2 has no fractional read timeout. VTIME distinguishes
            # a lone Escape from an arrow without consuming the next key.
            /bin/stty min 0 time 1 || exit 2
            while (( ${#tail} < 12 )); do
                next=$(/bin/dd bs=1 count=1 2>/dev/null) || exit 2
                [[ -n "$next" ]] || break
                tail+=$next
                case "$tail" in '['|O|*';'|*[0-9]) continue ;; *) break ;; esac
            done
            /bin/stty min 1 time 0 || exit 2
            case "$tail" in
                '') key=back ;; '['*A|OA) key=up ;; '['*B|OB) key=down ;;
                '['*C|OC) key=right ;; '['*D|OD) key=left ;;
                '[H'|'[1~'|OH) key=home ;; '[F'|'[4~'|OF) key=end ;;
                '[5~') key=pgup ;; '[6~') key=pgdown ;; *) key=ignore ;;
            esac ;;
        ''|$'\r') key=enter ;;
        $'\t') key=tab ;;
        ' ') key=space ;;
        $'\003') setup_ui_error 130 ;;
        *) key=$ch ;;
    esac
}

# All coordinates are relative to a centered viewport. Paint once per key.
ui_put() {
    local y=$1 x=$2 fg=$3 value=$4 bg=${5:-233} size=${6:-0} weight=${7:-0} pad='' seq
    (( y > 0 && y <= vh && x > 0 && x <= vw )) || return 0
    if (( size > 0 )); then
        if (( ${#value} > size )); then value="${value:0:size-1}…"; fi
        printf -v pad '%*s' "$((size-${#value}))" ''
    fi
    value=$value$pad
    if (( ${#value} > vw-x+1 )); then value=${value:0:vw-x+1}; fi
    printf -v seq '\033[%d;%dH' "$((vy+y))" "$((vx+x))"
    frame+=$seq
    if [[ -n "$plain" ]]; then
        frame+=$'\033['"0;${weight};38;5;${fg};48;5;${bg}m"
    fi
    frame+=$value
}

ui_rule() {
    local rule
    printf -v rule '%*s' "$vw" ''
    ui_put "$1" 1 239 "${rule// /─}"
}

ui_start() {
    local step=$1 label=$2 tag right i
    setup_dimensions
    if [[ -z "${saved_tty:-}" ]]; then
        saved_tty=$(/bin/stty -g) || exit 2
        /bin/stty -echo -icanon isig min 1 time 0 || exit 2
    fi
    if (( !in_screen )); then printf '\033[?1049h'; in_screen=1; fi
    vw=$((cols-4)); vh=$rows
    (( vw <= 122 )) || vw=122
    (( vh <= 40 )) || vh=40
    vx=$(((cols-vw)/2)); vy=$(((rows-vh)/2))
    frame=$'\033[?25l\033[H'
    if [[ -n "$plain" ]]; then frame+=$'\033[0;48;5;233m'; fi
    frame+=$'\033[2J'
    top=2; foot=$((vh-1))
    if (( vh < 19 )); then top=1; foot=$vh; fi
    ui_put "$top" 2 111 '◈' 233 0 1
    ui_put "$top" 4 255 'Mac Setup' 233 0 1
    tag=' macOS '
    if (( dry )); then tag=' Dry run '; fi
    if [[ -z "$plain" ]]; then tag="[$tag]"; fi
    ui_put "$top" "$((vw-${#tag}))" 153 "$tag" 237 0 1
    if (( vw >= 68 )); then
        local -a steps
        steps=(Welcome Customize Review Install)
        if (( dry )); then steps[3]=Summary; fi
        right=$(((vw-42)/2+1))
        for ((i=0; i<4; i++)); do
            label=${steps[i]}
            if (( i < step )); then
                ui_put "$top" "$right" 115 "✓ $label"
            elif (( i == step )); then
                ui_put "$top" "$right" 153 "● $label" 233 0 1
            else
                ui_put "$top" "$right" 246 "  $label"
            fi
            right=$((right+${#label}+4))
        done
    elif (( ${#label} <= vw-25 )); then
        ui_put "$top" 16 153 "$label" 233 0 1
    fi
    ui_rule "$((top+1))"
    if (( vh >= 17 )); then ui_rule "$((foot-1))"; fi
    first=$((top+3)); last=$((foot-3))
    if (( vh < 22 )); then first=$((top+2)); last=$((foot-2)); fi
    if (( vh < 17 )); then last=$((foot-1)); fi
}

ui_show() {
    printf '%s\033[0m' "$frame"
    ui_key
}

ui_footer() {
    local keys=$1 button=$2 tx
    if [[ "$button" == 'Get started' && $vw -ge 52 ]]; then
        button="  $button   Enter ↵  "
    else
        button="  $button  ↵  "
    fi
    if [[ -z "$plain" ]]; then button="[$button]"; fi
    tx=$((vw-${#button}))
    ui_put "$foot" 2 249 "$keys" 233 "$((tx-3))"
    if [[ -n "$plain" && ${#keys} -le $((tx-3)) ]]; then
        local shortcut word at=2
        for word in $keys; do
            shortcut=${keys%%"$word"*}
            at=$((at+${#shortcut}))
            case "$word" in
                Esc|↑↓|←→|Space|Tab|A|E|I|Q|S)
                    ui_put "$foot" "$at" 153 "$word" 233 0 1 ;;
            esac
            keys=${keys#*"$word"}
            at=$((at+${#word}))
        done
    fi
    ui_put "$foot" "$tx" 16 "$button" 111 0 1
}

# A small landscape drawn in half cells. Each pair of rows is one line.
ui_mac() {
    local y=$1 x=$2 i j p q fg bg run start
    local -a art ink
    ink=(17 18 19 25 62 104 141 183 222 225 147 111 75 68 61 60)
    art=(
        22222222222222222222222222
        33333333333333333333333333
        44444494444444444444444444
        55555555555555555885555555
        66666666666666668888666666
        77777777777777778888777777
        999999999A99999998899999A9
        88888888AAA88888888888AAAA
        777AA77ABBBBA7777777AABBBA
        6AABBAABBBBBAA6666AABBBBBB
        BBBCCBBBBBCCCCBAAABBBCCCCC
        CCCCDCCCDDCCCCCBBBCCCCCDDD
        DDDDDDDEEDDDDDDDCCDDDDEEEE
        EEEEEEEEFFEEDEDDEEEEEEFFFF
    )
    if [[ -z "$plain" ]]; then
        ui_put "$y" "$x" 255 '╭──────────────────────────╮'
        ui_put "$((y+1))" "$x" 255 '│                          │'
        ui_put "$((y+2))" "$x" 255 '│          >_              │'
        ui_put "$((y+3))" "$x" 255 '│                          │'
        ui_put "$((y+4))" "$x" 255 '╰──────────────────────────╯'
        ui_put "$((y+5))" "$((x-2))" 255 '╰───────────╴      ╶───────────╯'
        return
    fi
    ui_put "$y" "$x" 249 '╭──────────────────────────╮'
    for ((i=0;i<7;i++)); do
        ui_put "$((y+i+1))" "$x" 249 '│                          │'
        j=0
        while (( j < 26 )); do
            p=${art[2*i]:j:1}; q=${art[2*i+1]:j:1}
            fg=${ink[16#$p]}; bg=${ink[16#$q]}; start=$j; run=''
            while (( j < 26 )) && [[ ${art[2*i]:j:1} == "$p" && ${art[2*i+1]:j:1} == "$q" ]]; do
                run+='▀'; j=$((j+1))
            done
            ui_put "$((y+i+1))" "$((x+1+start))" "$fg" "$run" "$bg"
        done
    done
    ui_put "$((y+8))" "$((x-2))" 251 '▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀'
    ui_put "$((y+8))" "$((x+10))" 245 '▀▀▀▀▀▀▀▀'
    ui_put "$((y+1))" "$((x-3))" 153 '✦'
    ui_put "$((y+6))" "$((x+30))" 183 '✦'
}

setup_welcome() {
    local total=$1 key x y middle offset message
    while :; do
        ui_start 0 Welcome
        middle=$(((first+last)/2))
        if (( vw >= 74 && last-first >= 9 )); then
            offset=$(((vw-74)/2))
            ui_mac "$((middle-4))" "$((offset+4))"
            x=$((offset+40)); y=$((middle-3))
        else
            x=$(((vw-34)/2+1)); y=$((middle-3))
            if (( last-first >= 16 )); then
                ui_mac "$((middle-8))" "$((x+3))"
                y=$((middle+2))
            fi
        fi
        ui_put "$y" "$x" 255 'Set up your Mac' 233 0 1
        if (( total == 1 )); then message='in one checklist.'
        else message="across $total checklists."; fi
        ui_put "$((y+2))" "$x" 252 'Choose apps, tools and settings'
        ui_put "$((y+3))" "$x" 252 "$message"
        if (( dry )); then
            ui_put "$((y+5))" "$x" 115 'Preview your choices' 233 0 1
            ui_put "$((y+6))" "$x" 248 'No downloads or changes.'
        else
            ui_put "$((y+5))" "$x" 115 'Review before installing' 233 0 1
            ui_put "$((y+6))" "$x" 248 'Existing settings are kept.'
        fi
        ui_footer 'Esc  Quit' 'Get started'
        ui_show
        case "$key" in
            enter|right) choice=start; return ;;
            back|q) choice=quit; return ;;
        esac
    done
}

setup_ui_error() {
    local code=$1
    setup_leave_screen
    if (( code == 130 && dry )); then
        printf '\nDry run cancelled. No changes made.\n'
    elif (( code == 130 )); then
        printf '\nSetup stopped. Completed changes remain in place.\n'
    else
        printf 'The menu closed unexpectedly (exit %s). Stopping safely.\n' "$code" >&2
    fi
    exit "$code"
}

# Keep interactive system prompts and retry dialogs on the real terminal.
setup_options() {
    local height=$1 code
    shift
    if choice=$("$gum_bin" choose --no-show-help --height="$height" --padding='0 2' \
        --header='↑↓ Move    Enter Select    Esc Cancel' --header.foreground=248 \
        --cursor='›  ' --cursor.foreground=111 --selected.foreground=111 \
        --label-delimiter='|' "$@"); then
        if [[ -z "$choice" ]]; then setup_ui_error 2; fi
    else
        code=$?
        if (( code == 1 )); then choice=back; else setup_ui_error "$code"; fi
    fi
}

# Short names keep each checkbox on one line, even in a narrow Terminal window.
setup_option_label() {
    local key=$1
    text=$2
    case "$key" in
        git) text='Git' ;;
        gh) text='GitHub CLI' ;;
        nvm) text='Node.js LTS and NVM' ;;
        pnpm) text='pnpm' ;;
        pipx) text='pipx' ;;
        code-dir) text='Create ~/Code' ;;
        uv) text='uv' ;;
        python-latest) text='Latest stable Python' ;;
        python-3*) text="Python 3.${key#python-3}" ;;
        plugin-terraform) text='Terraform plugin' ;;
        starship) text='Starship CLI' ;;
        prompt) text='Custom Starship prompt' ;;
        git-ignore) text='Global Git ignore file' ;;
        git-identity) text='Ask for Git name and email' ;;
        adobe-creative-cloud) text='Adobe Creative Cloud' ;;
        autodesk-fusion) text='Autodesk Fusion' ;;
        mas) text='Mac App Store CLI' ;;
        amphetamine) text='Amphetamine' ;;
        xcode) text='Xcode' ;;
        pref-dark) text='Dark appearance' ;;
        pref-scroll) text='Natural scrolling off' ;;
        pref-recents) text='Hide recent apps in the Dock' ;;
        pref-tiling) text='Turn off window tiling' ;;
        pref-icons) text='Finder icon view' ;;
        pref-drives) text='External drives on desktop' ;;
        pref-hidden) text='Show hidden files' ;;
        pref-extensions) text='Show filename extensions' ;;
        pref-screenshots) text='Save to ~/Screenshots' ;;
        pref-period) text='No double-space period' ;;
        power-sleep) text='Power adapter sleep' ;;
        input-source) text='Language shortcut' ;;
        home-end) text='Home and End keys' ;;
        volumes) text='Show /Volumes' ;;
        gh-login) text='Sign in to GitHub' ;;
    esac
}

# The seven pages only control presentation. Stable catalog groups remain
# valid for --only and determine execution order independently of the UI.
setup_page_for() {
    case "${id[$1]}" in
        nvm|pnpm|pipx|uv|python-*) bucket=1 ;;
        xcode) bucket=0 ;;
        *)
            case "${group_id[group[$1]]}" in
                dev|version-control|accounts|editors) bucket=0 ;;
                terminal|shell) bucket=2 ;;
                everyday|work) bucket=3 ;;
                assistants|utilities|store) bucket=4 ;;
                media) bucket=5 ;;
                desktop|tweaks) bucket=6 ;;
                *) return 1 ;;
            esac ;;
    esac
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
                formula|cask) printf 'Uses Homebrew and Apple Command Line Tools if needed. Required dependencies install automatically.\n' ;;
            esac
            return 0
        fi
    done
    printf 'Unknown item. Use --list for available IDs.\n' >&2
    return 2
}

# Wrap words for the available column, preserving intentional line breaks.
ui_wrap() {
    local rest fragment part
    wrapped=()
    while IFS= read -r rest; do
        while (( ${#rest} > $1 )); do
            fragment=${rest:0:$1}
            part=${fragment% *}
            [[ -n "$part" ]] || part=$fragment
            wrapped+=("$part")
            rest=${rest:${#part}}; rest=${rest# }
        done
        wrapped+=("$rest")
    done <<< "$2"
}

# The read-only path needs no bootstrap. Use the system pager without
# history, user configuration, editor commands or shell escapes.
setup_pager() {
    if (( dry )); then
        /usr/bin/env -i PATH=/usr/bin:/bin TERM="$TERM" LC_ALL=en_US.UTF-8 \
            LESSSECURE=1 LESSHISTFILE=- /usr/bin/less -R -P'↑↓ Scroll    q Return'
    else
        "$gum_bin" pager --soft-wrap --show-line-numbers=false --help.foreground=248 --match.foreground=111
    fi
}

ui_explanation() {
    local i=$1 x=$2 y=$3 w=$4 end=$5 expanded=$6
    local about action note text label_type fg j block body status='' badge=115
    local -a wrapped
    setup_explain "$i" || return 1
    setup_option_label "${id[i]}" "${label[i]}"
    if [[ -n ${last_child[i]} ]]; then
        case "${id[i]}" in
            git) note='Turning off Git also skips the selected Git settings.' ;;
            uv) text='Python (uv)'
                about='Pick one or more Python versions. Leave them all off for uv alone.'
                note='Turning Python off skips uv and every version.' ;;
            gh) note='Sign-in is optional. Turning off GitHub CLI also skips sign-in.' ;;
            omz) note='Choose plugins individually. Turning off Oh My Zsh skips all its plugins.' ;;
            starship) note='Clear the custom prompt to install the CLI alone.' ;;
        esac
        if (( folded[i] )); then note="Press Tab to show the nested options. $note"; fi
    elif (( parent[i] >= 0 )) && (( !checks[parent[i]] )); then
        case "${id[i]}" in
            git-identity|git-ignore) note="Selecting this also selects Git. $note" ;;
            python-*) note="Selecting this version enables Python and uv. $note" ;;
            gh-login) note='Selecting this also enables GitHub CLI. You can sign in later.' ;;
            plugin-*) note="Selecting this also enables Oh My Zsh. $note" ;;
            prompt) note='Selecting the custom prompt also enables the Starship CLI.' ;;
        esac
    fi
    case "${inspection[i]}" in
        10) status='Already present. Setup will skip this item.' ;;
        11) status='Existing setup protected. This item will be skipped.'; badge=222 ;;
        12) status='Reminder only. You make this change yourself.'; badge=222 ;;
    esac
    if [[ "${id[i]}" == dock && -z "${dock_restore:-}" && "${inspection[i]}" == 10 ]]; then
        status='Already matches. You can still edit the order.'
    fi
    case "${requires[i]}" in
        omz) if (( parent[i] < 0 )); then note="Requires Oh My Zsh. $note"; fi ;;
        gh) note="Requires GitHub CLI. $note" ;;
        mas) note="Requires the App Store CLI. $note" ;;
    esac
    if [[ -n "$status" ]]; then note="$status $note"; fi
    label_type='Setup steps'
    case "${kind[i]}" in
        formula|cask) label_type='Homebrew command' ;;
        manual) label_type='Manual step' ;;
        *) case "${id[i]}" in pref-*) label_type='System settings' ;; xcode|amphetamine) label_type='App Store command' ;; esac ;;
    esac
    if [[ "${id[i]}" == dock && -z "${dock_restore:-}" ]]; then label_type='Starting order'; fi
    if [[ ${id[i]} == xcode && ${inspection[i]} == 12 ]]; then
        label_type='Manual step'
        action='Choose a compatible version from Apple Developer.'
        note="Reminder only. App Store Xcode needs macOS $xcode_min_os or later."
    fi
    if (( expanded )); then
        setup_leave_screen
        if { printf '\n  %s%s%s\n\n%s\n\n%s%s%s\n%s\n\n%s\n' "$bold" "$text" "$plain" "$about" "$accent" "$label_type" "$plain" "$action" "$note"
             if [[ ${kind[i]} == formula || ${kind[i]} == cask ]]; then
                 printf '\nHomebrew and Apple Command Line Tools are prepared if missing.\nRequired dependencies install automatically.\n'
             fi
             printf '\nPress q to return to your choices.\n'
           } | setup_pager; then return 0; else j=$?; fi
        (( j == 1 )) || setup_ui_error "$j"
        return 0
    fi
    for ((j=y; j<=end; j++)); do ui_put "$j" "$x" 255 '' 235 "$w"; done
    x=$((x+2)); w=$((w-4))
    if (( end-y >= 12 )); then y=$((y+1)); fi
    ui_put "$y" "$x" 255 "$text" 235 "$w" 1
    y=$((y+1))
    for block in purpose command tip; do
        case "$block" in
            purpose) body=$about; fg=252 ;;
            command)
                if (( y+2 <= end )); then y=$((y+1)); fi
                if (( y+1 <= end )); then
                    ui_put "$y" "$x" 249 "$label_type" 235 "$w" 1; y=$((y+1))
                fi
                body=$action; fg=153 ;;
            tip)
                if (( y+1 > end )); then break; fi
                y=$((y+1)); body=$note; fg=248
                if [[ -n "$status" ]]; then fg=$badge; fi ;;
        esac
        ui_wrap "$w" "$body"
        for ((j=0; j<${#wrapped[@]}; j++)); do
            (( y <= end )) || return 0
            if (( y == end && j+1 < ${#wrapped[@]} )); then
                ui_put "$y" "$x" 153 'i  Show full details' 235 "$w"; return 0
            fi
            ui_put "$y" "$x" "$fg" "${wrapped[j]}" 235 "$w"
            y=$((y+1))
        done
    done
}

ui_rail() {
    local i y=$first fg text
    ui_put "$y" 2 248 'SETUP' 233 0 1
    y=$((y+2))
    for ((i=0;i<total;i++)); do
        y=$((y+1)); fg=247; text='○'
        if (( i < page )); then fg=115; text='✓'
        elif (( i == page )); then fg=153; text='●'; fi
        ui_put "$y" 2 "$fg" "$text  ${short[route[i]]}"
    done
    for ((y=first; y<=last; y++)); do ui_put "$y" 21 239 '│'; done
}

# Display children directly after their parent without changing execution order.
# An explicitly scoped child remains usable even if --only omits its parent.
ui_page_rows() {
    local i j owner
    local -a members children
    members=(); visible=(); parent=(); last_child=()
    for ((i=0; i<item_count; i++)); do
        [[ ${screen[i]} == "$b" ]] || continue
        parent[i]=-1
        # Git settings can use Apple's Git when requested on their own.
        # Grouping them here must not force a new Homebrew dependency.
        case "${id[i]}" in
            git-identity|git-ignore) owner=git ;;
            gh-login|python-*|plugin-*|prompt) owner=${requires[i]} ;;
            *) owner='' ;;
        esac
        if [[ -n $owner ]]; then
            for j in "${members[@]}"; do
                [[ ${id[j]} == "$owner" ]] || continue
                parent[i]=$j
                # Show identity first, but keep the ignore file first at install time.
                if [[ ${id[i]} == git-identity ]]; then children[j]="$i ${children[j]}"
                else children[j]="${children[j]} $i"; fi
                break
            done
        fi
        members+=("$i")
    done
    for i in "${members[@]}"; do
        (( parent[i] < 0 )) || continue
        visible+=("$i")
        for j in ${children[i]}; do
            visible+=("$j")
            last_child[i]=$j
        done
    done
}

# An off parent masks its children but retains their choices. Selecting a
# specific child while off opts into just that child and the required tool.
ui_toggle() {
    local i=$1 p=${parent[$1]} j
    if (( p >= 0 )) && (( !checks[p] )); then
        checks[p]=1
        for j in "${visible[@]}"; do
            if (( parent[j] == p )); then checks[j]=0; fi
        done
    fi
    checks[i]=$((1-checks[i]))
}

# Both Dock screens use indexes into the same local inventory. A bundle
# name is display data only, never an array subscript or a shell command.
ui_dock_list() {
    local y=$1 h=$2 w=$3 numbered=$4 j i marker bg fg ink weight badge
    if (( offset > pos )); then offset=$pos; fi
    if (( pos >= offset+h )); then offset=$((pos-h+1)); fi
    if (( offset+h > count )); then offset=$((count-h)); fi
    (( offset >= 0 )) || offset=0
    for ((j=offset; j<count && j<offset+h; j++)); do
        i=${items[j]}
        marker=' '; bg=233; fg=252; weight=0
        if (( j == pos )); then marker='›'; bg=60; fg=255; weight=1; fi
        badge=${states[i]}
        case "$badge" in
            Installed) ink=247 ;;
            Selected) ink=153 ;;
            Missing) ink=222 ;;
        esac
        if (( j == pos )) && [[ "$badge" == Installed ]]; then ink=255; fi
        if (( numbered )); then printf -v marker '%s %2d' "$marker" "$((j+1))"; fi
        ui_put "$y" 1 "$fg" " $marker  ${names[i]}" "$bg" "$((w-11))" "$weight"
        ui_put "$y" "$((w-10))" "$ink" " $badge" "$bg" 11
        y=$((y+1))
    done
}

# Only offer unpinned apps. Filter literal substrings, including spaces,
# without changing the caller's matching rules or rereading disk on each key.
ui_dock_picker() {
    local mode=$1 target=$2 pos=0 offset=0 query='' key title hint keys
    local i j count h y shown match_case=1
    local -a choices items
    choices=()
    for i in "${!names[@]}"; do
        [[ "${states[i]}" != Missing ]] || continue
        for j in "${draft[@]}"; do
            if (( j == i )); then continue 2; fi
        done
        choices+=("$i")
    done
    title="Replace app  ·  $target"
    if [[ "$mode" == add ]]; then title="Add app  ·  After $target"; fi
    if shopt -q nocasematch; then match_case=0; fi
    while :; do
        items=()
        shopt -s nocasematch
        for i in "${choices[@]}"; do
            if [[ "${names[i]}" == *"$query"* ]]; then items+=("$i"); fi
        done
        if (( match_case )); then shopt -u nocasematch; fi
        count=${#items[@]}
        ui_start 1 Customize
        y=$first; hint="$count apps"
        if (( count )); then hint="$((pos+1)) / $count"; fi
        ui_put "$y" 2 255 "$title" 233 "$((vw-${#hint}-4))" 1
        ui_put "$y" "$((vw-${#hint}))" 153 "$hint"
        shown=$query
        if (( ${#shown} > vw-12 )); then shown="…${shown:1+${#shown}-vw+12}"; fi
        ui_put "$((y+1))" 1 153 " Search  ${shown}▏" 235 "$vw"
        y=$((y+3)); h=$((last-y+1))
        if (( count )); then
            ui_dock_list "$y" "$h" "$vw" 0
        else
            ui_put "$y" 2 222 'No matching unpinned apps.'
            ui_put "$((y+1))" 2 248 'Try another name or press Esc.'
        fi
        keys='Esc Cancel    ↑↓ Select    Type to filter'
        if (( vw < 59 )); then keys='Esc Cancel  ↑↓ Select'; fi
        if (( vw < 40 )); then keys='Esc Cancel  ↑↓'; fi
        ui_footer "$keys" 'Choose'
        ui_show
        case "$key" in
            up) if (( pos > 0 )); then pos=$((pos-1)); fi ;;
            down) if (( pos+1 < count )); then pos=$((pos+1)); fi ;;
            pgup) pos=$((pos-h)); (( pos >= 0 )) || pos=0 ;;
            pgdown) if (( count )); then pos=$((pos+h)); (( pos < count )) || pos=$((count-1)); fi ;;
            home) pos=0 ;;
            end) if (( count )); then pos=$((count-1)); fi ;;
            back) return 1 ;;
            enter) if (( count )); then selection=${items[pos]}; return 0; fi ;;
            $'\177'|$'\010') query=${query%?}; pos=0 ;;
            $'\025') query=''; pos=0 ;;
            space|[[:print:]])
                if [[ "$key" == space ]]; then key=' '; fi
                if (( ${#query} < 255 )); then query+=$key; pos=0; fi ;;
        esac
    done
}

# Draft changes stay here until Enter. Esc returns to the same checklist
# with the last saved order, including when editing again from Review.
ui_dock_editor() {
    local name dock_path dock_status i j pos=0 offset=0 count available selection
    local key x y w h hint keys next message='' panel
    local -a names states original draft items
    names=(); states=(); draft=(); original=()
    while IFS= read -r name; do
        setup_dock_resolve "$name" edit || :
        names+=("$name"); states+=("$dock_status")
    done < <(setup_dock_names | LC_ALL=C /usr/bin/sort -u)
    for i in "${!names[@]}"; do
        for j in "${!dock_apps[@]}"; do
            if [[ "${names[i]}" == "${dock_apps[j]}" ]]; then draft[j]=$i; fi
        done
        for j in "${!dock_defaults[@]}"; do
            if [[ "${names[i]}" == "${dock_defaults[j]}" ]]; then original[j]=$i; fi
        done
    done
    if (( ${#draft[@]} != ${#dock_apps[@]} || ${#original[@]} != ${#dock_defaults[@]} )); then
        setup_ui_error 1
    fi
    while :; do
        count=${#draft[@]}; available=0
        for i in "${draft[@]}"; do
            if [[ "${states[i]}" != Missing ]]; then available=$((available+1)); fi
        done
        ui_start 1 Customize
        y=$first; w=$vw; panel=0
        if (( vw >= 68 )); then
            panel=$((vw/2-3)); w=$((vw-panel-2)); x=$((w+3))
            for ((i=first; i<=last; i++)); do ui_put "$i" "$x" 255 '' 235 "$panel"; done
            x=$((x+2))
            if (( last-first >= 13 )); then y=$((y+1)); fi
            ui_put "$y" "$x" 255 'Edit pins' 235 0 1
            ui_put "$((y+2))" "$x" 153 '← →   Move left or right' 235
            ui_put "$((y+3))" "$x" 153 ' R    Replace app' 235
            ui_put "$((y+4))" "$x" 153 ' A    Add after selection' 235
            ui_put "$((y+5))" "$x" 153 ' D    Remove pin' 235
            ui_put "$((y+6))" "$x" 153 ' 0    Reset to Oz’s order' 235
            ui_put "$((y+8))" "$x" 248 'Missing apps are skipped.' 235
            if (( y+11 <= last )); then
                ui_put "$((y+10))" "$x" 248 'Selected apps are pinned' 235
                ui_put "$((y+11))" "$x" 248 'once installed.' 235
            fi
        else
            ui_put "$last" 2 153 'R Replace  A Add  D Remove  0 Reset'
        fi
        y=$first; hint="$((pos+1)) / $count"
        ui_put "$y" 2 255 'Dock order' 233 0 1
        ui_put "$y" "$((w-${#hint}))" 153 "$hint" 233 0 1
        if [[ -n "$message" ]]; then
            ui_put "$((y+1))" 2 222 "$message"
        elif (( !panel )); then
            ui_put "$((y+1))" 2 248 '↑↓ Select   ←→ Move left or right'
        else
            ui_put "$((y+1))" 2 248 'Left to right, after Finder'
        fi
        y=$((y+3)); h=$((last-y+1))
        if (( !panel )); then h=$((h-1)); fi
        if (( h >= 10 )); then
            h=$((h-2))
            ui_put "$((y+h+1))" 2 248 'Folder   Applications (grid)'
        fi
        items=("${draft[@]}")
        ui_dock_list "$y" "$h" "$w" 1
        keys='Esc Discard    ↑↓ Select    ←→ Reorder'
        if (( !panel )); then keys='Esc Discard edits'; fi
        ui_footer "$keys" 'Save'
        ui_show
        message=''
        case "$key" in
            up|k) if (( pos > 0 )); then pos=$((pos-1)); fi ;;
            down|j) if (( pos+1 < count )); then pos=$((pos+1)); fi ;;
            home|g) pos=0 ;;
            end|G) pos=$((count-1)) ;;
            pgup) pos=$((pos-h)); (( pos >= 0 )) || pos=0 ;;
            pgdown) pos=$((pos+h)); (( pos < count )) || pos=$((count-1)) ;;
            left|right)
                next=$((pos-1))
                if [[ "$key" == right ]]; then next=$((pos+1)); fi
                if (( next >= 0 && next < count )); then
                    draft[pos]=${items[next]}; draft[next]=${items[pos]}; pos=$next
                fi ;;
            r|R|space)
                if ui_dock_picker replace "${names[draft[pos]]}"; then draft[pos]=$selection; fi ;;
            a|A)
                if ui_dock_picker add "${names[draft[pos]]}"; then
                    pos=$((pos+1))
                    draft=("${draft[@]:0:pos}" "$selection" "${draft[@]:pos}")
                fi ;;
            d|D|$'\177'|$'\010')
                if (( count == 1 )); then message='Keep at least one app.'; continue; fi
                unset 'draft[pos]'; draft=("${draft[@]}")
                if (( pos == count-1 )); then pos=$((pos-1)); fi ;;
            0) draft=("${original[@]}"); pos=0 ;;
            back) return 1 ;;
            enter)
                if (( !available )); then message='Add or replace a missing app.'; continue; fi
                dock_apps=()
                for i in "${draft[@]}"; do dock_apps+=("${names[i]}"); done
                return 0 ;;
        esac
    done
}

setup_category() {
    local b=$1 number=$2 total=$3 next=$4 i j text key pos=0 offset=0 num=0 count
    local x y h w code hint keys button selected panel bar status
    local p branch indent ink displayed fold_key dock_index=-1
    local -a visible checks inspection parent last_child effective
    local -a shown child_count child_selected
    checks=(); inspection=(); effective=()
    ui_page_rows
    for i in "${visible[@]}"; do
        checks[i]=${picked[i]}
        if [[ "${id[i]}" == dock && -z "${dock_restore:-}" ]]; then dock_index=$i; fi
        p=${parent[i]}
        if (( p >= 0 )); then
            child_count[p]=$((child_count[p]+1))
            # The default custom prompt implicitly selects the Starship CLI.
            # Show both checks, but let setup_scan prune unneeded prerequisites.
            if (( picked[i] )); then checks[p]=1
            elif (( !picked[p] )); then checks[i]=${remembered[i]:-${initial[i]}}; fi
        fi
        code=0
        setup_check_item "$i" || code=$?
        inspection[i]=$code
    done
    count=${#visible[@]}
    (( count )) || return 1
    while :; do
        ui_start 1 Customize
        x=1; y=$first
        if (( vw >= 101 && last-first >= 2*total )); then ui_rail; x=23; fi
        w=$((vw-x+1)); panel=0
        if (( w >= 67 )); then
            panel=$((w-38))
            if (( w >= 82 )); then panel=$((w-40)); fi
            w=$((w-panel-2))
        fi
        # A folded branch only affects navigation. Selection, All and saving
        # always operate on every item on the page.
        num=0; shown=(); child_selected=()
        for i in "${visible[@]}"; do
            p=${parent[i]}
            effective[i]=${checks[i]}
            if (( p >= 0 )) && (( !checks[p] )); then effective[i]=0; fi
            num=$((num+effective[i]))
            if (( p >= 0 )) && (( folded[p] )); then
                child_selected[p]=$((child_selected[p]+effective[i]))
                continue
            fi
            shown+=("$i")
        done
        displayed=${#shown[@]}
        ui_put "$y" "$((x+1))" 255 "${pages[b]}" 233 0 1
        hint="$number / $total"
        ui_put "$y" "$((x+w-${#hint}-1))" 153 "$hint" 233 0 1
        bar=''
        for ((j=0;j<total;j++)); do
            if (( j < number )); then bar+='━'; else bar+='─'; fi
        done
        ui_put "$((y+1))" "$((x+1))" 248 "$num of $count selected"
        ui_put "$((y+1))" "$((x+w-${#bar}-1))" 111 "$bar"
        y=$((y+3)); h=$((last-y+1))
        if (( panel )); then
            ui_explanation "${shown[pos]}" "$((x+w+2))" "$first" "$panel" "$last" 0
        elif (( h >= 9 )); then
            h=$((h-6))
            ui_explanation "${shown[pos]}" "$x" "$((last-4))" "$w" "$last" 0
        fi
        if (( offset > pos )); then offset=$pos; fi
        if (( pos >= offset+h )); then offset=$((pos-h+1)); fi
        if (( offset+h > displayed )); then offset=$((displayed-h)); fi
        (( offset >= 0 )) || offset=0
        for ((j=offset; j<displayed && j<offset+h; j++)); do
            i=${shown[j]}
            setup_option_label "${id[i]}" "${label[i]}"
            branch=''; indent=0; ink=252; p=${parent[i]}
            if (( p >= 0 )); then
                branch='├─ '; indent=3
                if (( last_child[p] == i )); then branch='╰─ '; fi
                if (( !checks[p] )); then ink=245; fi
                case "${id[i]}" in
                    python-latest) text='Latest stable' ;;
                    python-3*) text="3.${id[i]#python-3}" ;;
                esac
            elif [[ -n ${last_child[i]} ]]; then
                case "${id[i]}" in
                    uv) text='Python (uv)' ;;
                    gh) text='GitHub CLI (gh)' ;;
                esac
                if (( folded[i] )); then
                    text+="  ▸  ${child_selected[i]}/${child_count[i]}"
                else
                    text+='  ▾'
                fi
            fi
            selected='○'; status=247
            if (( effective[i] )); then selected='✓'; status=115; fi
            if (( j == pos )); then
                if (( indent )); then
                    # Some terminal fonts have box drawing glyphs only in regular weight.
                    ui_put "$y" "$x" 255 ' ›  ' 60 4 1
                    ui_put "$y" "$((x+4))" 153 "$branch" 60
                    ui_put "$y" "$((x+7))" 255 "$selected  $text" 60 "$((w-7))" 1
                else
                    ui_put "$y" "$x" 255 " ›  $selected  $text" 60 "$w" 1
                fi
            else
                if (( indent )); then ui_put "$y" "$((x+4))" 244 "$branch"; fi
                ui_put "$y" "$((x+4+indent))" "$status" "$selected"
                ui_put "$y" "$((x+7+indent))" "$ink" "$text" 233 "$((w-7-indent))"
            fi
            y=$((y+1))
        done
        if (( displayed > h )); then
            ui_put "$((first+1))" "$((x+w-11))" 248 "" 233 11
            hint="↓ $((pos+1))/$displayed"
            ui_put "$((first+1))" "$((x+w-${#hint}-1))" 111 "$hint"
        fi
        button='Next'
        if [[ "$next" == Review ]]; then button='Review'; fi
        keys='Esc Back    ↑↓ Move    Space Toggle    A All/none    I Details'
        if (( vw < 81 )); then keys='Esc Back  ↑↓ Move  Space Toggle  A All/none  I Details'; fi
        if (( vw < 71 )); then keys='Esc Back  Space Toggle  A All  I Details'; fi
        if (( vw < 57 )); then keys='Esc Back  Space Toggle  I Info'; fi
        if (( vw < 47 )); then keys='Esc  Space  I Info'; fi
        if (( dock_index >= 0 )) && (( effective[dock_index] )); then
            button='Edit Dock'
            if (( ${#keys}+21 > vw )); then button='Edit'; fi
        fi
        # Tab on a child folds the whole branch and focuses its parent.
        p=${shown[pos]}
        if (( parent[p] >= 0 )); then p=${parent[p]}; fi
        if [[ -n ${last_child[p]} ]]; then
            if (( folded[p] )); then fold_key=Expand; else fold_key=Collapse; fi
            if (( vw < 88 )); then
                if (( folded[p] )); then fold_key=Open; else fold_key=Fold; fi
            fi
            keys="Esc Back  ↑↓ Move  Space Toggle  Tab $fold_key  A All/none  I Details"
            if (( vw < 82 )); then keys="Esc Back  ↑↓ Move  Space Toggle  Tab $fold_key  A All  I Info"; fi
            if (( vw < 74 )); then keys="Esc Back  Space Toggle  Tab $fold_key  I Info"; fi
            if (( vw < 60 )); then keys="Esc  Space  Tab $fold_key  I Info"; fi
            if (( vw < 45 )); then keys='Esc  Space  Tab  I'; fi
        fi
        ui_footer "$keys" "$button"
        ui_show
        case "$key" in
            up|k) if (( pos > 0 )); then pos=$((pos-1)); fi ;;
            down|j) if (( pos+1 < displayed )); then pos=$((pos+1)); fi ;;
            pgup) pos=$((pos-h)); (( pos >= 0 )) || pos=0 ;;
            pgdown) pos=$((pos+h)); (( pos < displayed )) || pos=$((displayed-1)) ;;
            home|g) pos=0 ;;
            end|G) pos=$((displayed-1)) ;;
            tab)
                if [[ -n ${last_child[p]} ]]; then
                    while (( pos > 0 && shown[pos] != p )); do pos=$((pos-1)); done
                    folded[p]=$((1-folded[p]))
                fi ;;
            space) ui_toggle "${shown[pos]}" ;;
            a|A)
                for i in "${visible[@]}"; do
                    checks[i]=$((num<count))
                    if (( num == count && parent[i] >= 0 )); then checks[i]=${initial[i]}; fi
                done ;;
            i|I|'?') ui_explanation "${shown[pos]}" 0 0 0 0 1 ;;
            back|left) choice=back; return 0 ;;
            enter|right)
                if (( dock_index >= 0 )) && (( effective[dock_index] )); then
                    ui_dock_editor || continue
                fi
                for i in "${visible[@]}"; do
                    picked[i]=${effective[i]}
                    p=${parent[i]}
                    if (( p >= 0 )); then
                        remembered[i]=${checks[i]}
                        if (( effective[i] && !initial[p] )); then picked[p]=0; fi
                    fi
                done
                choice=next; return 0 ;;
        esac
    done
}

setup_details() {
    local status
    setup_leave_screen
    if setup_preview explain | setup_pager; then return 0; else status=$?; fi
    (( status == 1 )) || setup_ui_error "$status"
}

# Show pending choices on their editable pages. Keep implicit dependencies
# and protected or already satisfied items outside those lists.
setup_review_data() {
    local i r text b
    local -a visible parent last_child
    names=(); entries=()
    for ((r=0; r<total; r++)); do
        b=${route[r]}
        names[r]=${pages[b]}
        entries[r]=''
        ui_page_rows
        for i in "${visible[@]}"; do
            [[ ${plan[i]} == new && ${picked[i]} == 1 ]] || continue
            setup_option_label "${id[i]}" "${label[i]}"
            entries[r]="${entries[r]:+${entries[r]}, }$text"
        done
        if [[ -z "${entries[r]}" && ${1:-} != summary ]]; then entries[r]='Nothing to set up'; fi
    done
    for ((i=0;i<item_count;i++)); do
        case "${plan[i]}" in
            new)
                (( !picked[i] )) || continue
                r=$total; names[r]='Required tools' ;;
            present) r=$((total+2)); names[r]='Already present' ;;
            keep) r=$((total+3)); names[r]='Left unchanged' ;;
            manual) r=$((total+4)); names[r]='Reminders' ;;
            *) continue ;;
        esac
        setup_option_label "${id[i]}" "${label[i]}"
        if [[ ${plan[i]} == manual && ${id[i]} == xcode ]]; then text+=" (needs macOS $xcode_min_os+)"; fi
        entries[r]="${entries[r]:+${entries[r]}, }$text"
    done
    if (( need_clt || need_brew )); then
        r=$((total+1)); names[r]='If missing'
        entries[r]='Apple Command Line Tools'
        if (( need_brew )); then entries[r]+=', Homebrew'; fi
    fi
}

# Keep item names intact. On shorter screens focus a row to expand it.
ui_wrap_items() {
    local w=$1 lines=$2 entry line='' suffix i remaining
    local -a parts
    IFS=',' read -r -a parts <<< "$3"
    wrapped=()
    for ((i=0; i<${#parts[@]}; i++)); do
        entry=${parts[i]# }
        remaining=$((${#parts[@]}-i-1))
        suffix=''
        if (( remaining && lines == 1 )); then suffix=" +$remaining more"; fi
        if [[ -n "$line" ]] && (( ${#line}+2+${#entry}+${#suffix} > w )); then
            if (( lines == 1 )); then
                line+=" +$((remaining+1)) more"
                break
            fi
            wrapped+=("$line")
            lines=$((lines-1)); line=''
            i=$((i-1)); continue
        fi
        if (( ${#entry}+${#suffix} > w )); then
            if (( ${#parts[@]} > 1 )); then line="${#parts[@]} items"; break; fi
        fi
        line="${line:+$line, }$entry"
    done
    wrapped+=("$line")
}

setup_review() {
    local key heading tip button r y h w col j bg title_fg marker keys scroll=0 n extra i
    local lines expanded
    local -a names entries order wrapped
    setup_review_data
    order=("${!names[@]}")
    n=${#order[@]}
    if (( !selected_count )); then
        heading='Nothing selected'; tip='Edit a page or finish without changes.'; button='Finish'
    elif (( !ready )); then
        heading='No changes needed'; tip='Finish to see any manual reminders.'; button='Finish'
    else
        heading='Review your setup'; tip='You will confirm before making any changes.'; button='Continue'
    fi
    if (( dry )); then
        tip='Press Enter to print your plan and exit without changes.'
        button='Show plan'
    fi
    while :; do
        if (( focus_row >= n )); then focus_row=0; fi
        ui_start 2 Review
        y=$first; col=24
        if (( vw < 66 )); then col=21; fi
        ui_put "$y" 2 255 "$heading" 233 0 1
        if (( vw >= 52 )); then
            ui_put "$y" "$((vw-16))" 115 "$ready to set up"
        fi
        y=$((y+1))
        if (( vw > ${#tip}+1 && last-y > n )); then ui_put "$y" 2 248 "$tip"; y=$((y+1)); fi
        if (( last-y >= n )); then y=$((y+1)); fi
        h=$((last-y+1)); w=$((vw-col))
        if (( focus_row < scroll )); then scroll=$focus_row; fi
        if (( focus_row >= scroll+h )); then scroll=$((focus_row-h+1)); fi
        if (( scroll+h > n )); then scroll=$((n-h)); fi
        (( scroll >= 0 )) || scroll=0
        extra=$((h-n)); expanded=$((extra >= n))
        for ((i=scroll; i<n && y<=last; i++)); do
            r=${order[i]}; bg=233; title_fg=153; marker=' '
            if (( r >= total )); then title_fg=248; fi
            if (( i == focus_row )); then bg=60; title_fg=255; marker='›'; fi
            ui_put "$y" 1 "$title_fg" " $marker ${names[r]}" "$bg" "$((col-1))" 1
            lines=1
            # Spend spare rows on item names, giving the focused page priority.
            if (( extra > 0 && (expanded || i >= focus_row) )); then lines=$((extra+1)); fi
            ui_wrap_items "$w" "$lines" "${entries[r]}"
            for ((j=0; j<${#wrapped[@]}; j++)); do
                if (( j > 0 )); then
                    y=$((y+1)); extra=$((extra-1))
                    ui_put "$y" 1 252 '' "$bg" "$((col-1))"
                fi
                ui_put "$y" "$col" 252 "${wrapped[j]}" "$bg" "$w"
            done
            y=$((y+1))
        done
        # Use spare space for the resolved order, including in a Dock-only
        # review. The full plan and final approval always show every pin.
        if [[ -n "$dock_summary" ]] && (( last-y >= 2 )); then
            ui_wrap "$((vw-4))" "$dock_summary"
            if (( ${#wrapped[@]} < last-y )); then
                y=$((y+1))
                ui_put "$y" 2 255 'Dock layout' 233 0 1
                for ((j=0; j<${#wrapped[@]}; j++)); do
                    y=$((y+1))
                    ui_put "$y" 2 153 "${wrapped[j]}"
                done
            fi
        fi
        keys='Esc Back  ↑↓ Move  E Edit  I Full plan  Q Quit'
        if (( focus_row >= total )); then keys='Esc Back  ↑↓ Move  I Full plan  Q Quit'; fi
        if (( vw < 66 )); then keys='Esc Back  E Edit  I Plan  Q Quit'; fi
        if (( vw < 50 )); then keys='Esc  E Edit  I Plan'; fi
        if (( dry && vw < 50 )); then
            ui_footer 'Esc  E Edit  I Info' 'Done'
        else
            ui_footer "$keys" "$button"
        fi
        ui_show
        case "$key" in
            enter) choice=continue; return 0 ;;
            i|I|'?') setup_details ;;
            up|k) if (( focus_row > 0 )); then focus_row=$((focus_row-1)); fi ;;
            down|j) if (( focus_row+1 < n )); then focus_row=$((focus_row+1)); fi ;;
            e|E|space) if (( focus_row < total )); then choice=edit; return 0; else setup_details; fi ;;
            back|left) choice=back; return 0 ;;
            q|Q) choice=quit; return 0 ;;
        esac
    done
}

setup_route() {
    local bucket i
    local -a included
    pages=('Developer tools' 'Python & Node.js' 'Terminal & shell' 'Everyday & work' 'AI & utilities' 'Media & design' 'macOS settings')
    route=(); screen=(); included=()
    for ((i=0;i<item_count;i++)); do
        screen[i]=-1
        if [[ -n "$only" ]] && (( !initial[i] )); then continue; fi
        setup_page_for "$i" || return 1
        screen[i]=$bucket; included[bucket]=1
    done
    route=("${!included[@]}"); total=${#route[@]}
    (( total > 0 ))
}

# Print the same decisions as Review, with every item visible in scrollback.
# Never rescan the Mac or run an action to generate the report.
setup_dry_summary() {
    local total r row_name line others=0 w=$((cols-24))
    local -a route pages screen names entries wrapped
    setup_route || return 1
    setup_review_data summary
    (( w <= 96 )) || w=96
    if (( cols < 64 )); then w=$((cols-6)); fi
    printf '\n  %sDry run%s  ·  %d selected\n\n' "$bold" "$plain" "$selected_count"
    if (( ready )); then
        printf '  %sWould set up  ·  %d%s\n' "$accent" "$ready" "$plain"
    elif (( selected_count )); then
        printf '  Nothing to set up.\n'
    else
        printf '  Nothing selected.\n'
    fi
    for r in "${!names[@]}"; do
        [[ -n "${entries[r]}" ]] || continue
        if (( r > total+1 && !others )); then
            printf '\n'
            others=1
        fi
        row_name=${names[r]}
        # Keep the proposed changes in view even on a nearly configured Mac.
        # Review and I still list every package already present.
        if (( r == total+2 && present > 5 )); then
            wrapped=("$present items skipped")
        else
            ui_wrap_items "$w" "$((item_count+1))" "${entries[r]}"
        fi
        if (( cols < 64 )); then
            printf '  %s%s%s\n' "$bold" "$row_name" "$plain"
            printf '    %s\n' "${wrapped[@]}"
        else
            for line in "${wrapped[@]}"; do
                printf '    %s%-18s%s%s\n' "$bold" "$row_name" "$plain" "$line"
                row_name=''
            done
        fi
    done
    if [[ -n "${dock_summary:-}" ]]; then
        ui_wrap "$((cols-6))" "$dock_summary"
        printf '\n  Dock layout\n'
        printf '    %s\n' "${wrapped[@]}"
    fi
    printf '\n  No changes made.\n'
}

setup_plan() {
    local page=-1 total=0 next editing=0 focus_row=0
    local -a route pages short screen folded
    short=('Development' 'Runtimes' 'Terminal' 'Everyday & work' 'AI & utilities' 'Media & design' 'macOS')
    setup_route || return 1
    if (( resume_review )); then page=$total; fi
    while :; do
        if (( page < 0 )); then
            setup_welcome "$total"
            [[ "$choice" == start ]] || return 2
            page=0
        elif (( page < total )); then
            next=Review
            if (( !editing && page+1 < total )); then next=${pages[route[page+1]]}; fi
            setup_category "${route[page]}" "$((page+1))" "$total" "$next" || return 1
            if (( editing )); then
                page=$total; editing=0
            elif [[ "$choice" == back ]]; then
                page=$((page-1))
            else
                page=$((page+1))
            fi
        else
            setup_resolve || return 1
            setup_scan
            setup_review
            case "$choice" in
                continue) ui_restore; return 0 ;;
                back) page=$((total-1)) ;;
                quit) return 2 ;;
                edit) page=$focus_row; editing=1 ;;
            esac
        fi
    done
}

setup_fetch_brew() {
    local revision=1df8e3f87f3a84ebc3ec2ebde1e17fcd44909b68
    local digest=1a3e980f037257256f665a6dd3a67091d6f760e62459ea73c1bbd2e454c6530b
    local file="$scratch/homebrew.sh" result
    /usr/bin/curl -q -fsSL --proto '=https' --retry 2 --connect-timeout 15 \
        "https://raw.githubusercontent.com/Homebrew/install/$revision/install.sh" -o "$file" || return 1
    result=$(/usr/bin/openssl dgst -sha256 "$file") || return 1
    if [[ "${result##* }" != "$digest" ]]; then
        printf 'Homebrew installer checksum mismatch. Stopping.\n' >&2
        return 1
    fi
    setup_run_brew_installer "$file"
}

setup_brew_sudo() { /usr/bin/sudo "$@"; }

setup_run_brew_installer() (
    # Homebrew's unattended mode checks sudo without prompting. Authenticate
    # on the terminal first and expire only a ticket we obtained ourselves.
    if [[ -z "${HOMEBREW_NO_SUDO:-}" && -z "${SUDO_ASKPASS:-}" ]] &&
        ! setup_brew_sudo -n -v 2>/dev/null; then
        printf '  Homebrew needs administrator access to install in /opt/homebrew.\n'
        setup_brew_sudo -v || exit 1
        trap 'setup_brew_sudo -k' EXIT
    fi
    unset INTERACTIVE CI
    NONINTERACTIVE=1 /bin/bash "$1"
)

setup_tools_ready() {
    /usr/bin/xcode-select -p >/dev/null 2>&1 && /usr/bin/xcrun --find git >/dev/null 2>&1
}

setup_requirements() {
    local prefix=${brew_bin%/bin/brew}
    if (( need_brew )); then
        # The upstream installer can change ownership and reset an existing checkout.
        if [[ -L "$prefix" || ( -e "$prefix" && ( ! -f "$brew_bin" || ! -x "$brew_bin" ) ) ]]; then
            printf 'Check the existing Homebrew installation at %s before continuing.\n' "$prefix" >&2
            return 1
        fi
        if [[ ! -e "$prefix" ]]; then
            printf '\nInstalling Homebrew. macOS may ask for your password.\n'
            setup_fetch_brew && [[ -f "$brew_bin" && -x "$brew_bin" ]] || return 1
        fi
        "$brew_bin" --version || return 1
        setup_profile 'eval "$(/opt/homebrew/bin/brew shellenv zsh)"' || return 1
    fi
    if (( need_clt )) && ! setup_tools_ready; then
        /usr/bin/xcode-select --install || printf 'Check System Settings > General > Software Update.\n'
        setup_dimensions
        setup_options 2 'Recheck Apple Command Line Tools|check' 'Stop|stop'
        if [[ "$choice" != check ]]; then choice=stop; return 1; fi
        if ! setup_tools_ready; then
            printf 'Developer tools are unavailable. Finish installing them and rerun setup.\n' >&2
            return 1
        fi
    fi
    export PATH="/opt/homebrew/bin:/opt/homebrew/sbin:/usr/bin:/bin:/usr/sbin:/sbin:$HOME/.local/bin:/usr/local/bin:$HOME/.cargo/bin:$HOME/bin"
}

setup_remind() {
    local note
    for note in "${todo[@]}"; do
        if [[ "$note" == "$1" ]]; then return 0; fi
    done
    todo[${#todo[@]}]=$1
}

# Only publish complete, newly created files. A hard link cannot replace an existing name.
setup_create() {
    local dest=$1 mode=${2:-644} tmp
    setup_safe_parent "$dest" || return 11
    mkdir -p "${dest%/*}" || return 1
    tmp=$(mktemp "${dest%/*}/.mac-setup.XXXXXXXX") || return 1
    if ! cat > "$tmp" || ! chmod "$mode" "$tmp"; then
        rm -f -- "$tmp"
        return 1
    fi
    if [[ -e "$dest" || -L "$dest" ]]; then
        if [[ ! -L "$dest" && -f "$dest" ]] && cmp -s "$tmp" "$dest"; then
            rm -f -- "$tmp"
            return 0
        fi
        rm -f -- "$tmp"
        printf '  Keeping existing %s.\n' "$dest" >&2
        return 11
    fi
    if ! ln -h "$tmp" "$dest"; then rm -f -- "$tmp"; return 1; fi
    rm -f -- "$tmp"
}

setup_has_hook() {
    [[ -f "$1" && ! -L "$1" ]] && grep -Fqx -- "$2" "$1" 2>/dev/null
}

setup_hook() {
    local dest=$1 line=$2
    if setup_has_hook "$dest" "$line"; then return 0; fi
    if [[ -e "$dest" || -L "$dest" ]]; then
        setup_remind "Add to ~/${dest##*/} if needed  ·  $line"
        return 0
    fi
    setup_create "$dest" <<< "$line"
}

setup_profile() {
    local dest="$HOME/.zprofile" brew_line='eval "$(/opt/homebrew/bin/brew shellenv zsh)"'
    local local_line='export PATH="$HOME/.local/bin:$PATH"'
    if [[ -e "$dest" || -L "$dest" ]]; then
        setup_hook "$dest" "$1"
    else
        printf '%s\n%s\n' "$brew_line" "$local_line" | setup_create "$dest"
    fi
}

setup_identity() {
    local field reply file
    # An aborted attempt may already have written one field. Never reuse it.
    file=$(mktemp "$scratch/identity.XXXXXXXX") || return 1
    for field in name email; do
        if ! setup_input "Git $field for new commits" 'Enter to skip'; then continue; fi
        if [[ -n "$reply" ]]; then
            git config --file "$file" "user.$field" "$reply" || return 1
        fi
    done
    if [[ -s "$file" ]]; then
        setup_create "$HOME/.gitconfig" 600 < "$file"
    else
        deferred=1
        setup_remind 'Set your Git name and email before your first commit.'
    fi
}

# Keep short menu IDs separate from the full cask names used by Homebrew.
setup_brew_name() {
    case "$1" in
        orca) brew_name=stablyai/orca/orca ;;
        *) brew_name=$1 ;;
    esac
}

setup_brew_package() {
    local token=$1 type=$2 bundle=$3 brew_name
    local -a brew_install
    setup_check_package "$token" "$type" "$bundle" || return $?
    setup_brew_name "$token"
    if "$brew_bin" list "--$type" "$brew_name" >/dev/null 2>&1; then
        printf '  Already installed via Homebrew.\n'
        return 0
    fi
    # Plan approval includes dependencies. Scope this to the install command,
    # including on older Brew versions that opt in to prompts with HOMEBREW_ASK.
    brew_install=(/usr/bin/env -u HOMEBREW_ASK HOMEBREW_NO_ASK=1
        HOMEBREW_NO_INSTALL_CLEANUP=1 HOMEBREW_NO_INSTALLED_DEPENDENTS_CHECK=1
        "$brew_bin" install "--$type" "$brew_name")
    if [[ "$type" == formula && -n "${gum_bin:-}" ]]; then
        # Never leave a hidden formula prompt waiting on the user's keyboard.
        "$gum_bin" spin --show-error --spinner dot --spinner.foreground 6 \
            --title "Installing $token" -- "${brew_install[@]}" </dev/null
    else
        # App installers can still need an administrator password.
        "${brew_install[@]}"
    fi
}

# Pin new checkouts. Existing checkouts are user-owned and never reset.
setup_checkout() {
    local repo=$1 commit=$2 dest=$3 check=$4 temp
    if [[ "$dest" != "$scratch/nvm" ]]; then setup_safe_parent "$dest" || return 11; fi
    if [[ -f "$dest/$check" && ! -L "$dest" ]]; then return 0; fi
    if [[ -e "$dest" || -L "$dest" ]]; then
        printf 'Incomplete existing directory %s. Please review it.\n' "$dest" >&2
        return 1
    fi
    mkdir -p "${dest%/*}" || return 1
    temp=$(mktemp -d "$scratch/git.XXXXXXXX") || return 1
    /usr/bin/git -C "$temp" init -q &&
        /usr/bin/git -C "$temp" remote add origin "https://github.com/$repo.git" &&
        /usr/bin/git -C "$temp" fetch --quiet --depth=1 origin "$commit" &&
        /usr/bin/git -C "$temp" checkout -q -B master "$commit" &&
        [[ -f "$temp/$check" ]] &&
        [[ ! -e "$dest" && ! -L "$dest" ]] && mv -n "$temp" "$dest" && [[ ! -e "$temp" ]]
}

# Only read and replace the two pin arrays. Keep bookmarks as native plist data
# in the local backup, and build fresh file URLs on the destination Mac.
setup_dock_js() {
    cat <<'JXA'
ObjC.import("Foundation")
ObjC.import("CoreFoundation")

const user = $.kCFPreferencesCurrentUser
const host = $.kCFPreferencesAnyHost
const keys = ["persistent-apps", "persistent-others"]
const stack = { arrangement: 1, displayas: 1, showas: 2 } // Name, folder, grid.

function readPins(domain) {
    const prefs = $.NSUserDefaults.standardUserDefaults.persistentDomainForName(domain)
    if (keys.some(k => $.CFPreferencesAppValueIsForced($(k), domain)) ||
        ["contents-immutable", "static-only"].some(k =>
            $.CFPreferencesAppValueIsForced($(k), domain) || ObjC.unwrap(prefs.objectForKey(k))) ||
        ["static-apps", "static-others"].some(k =>
            $.CFPreferencesAppValueIsForced($(k), domain) || Number(prefs.objectForKey(k).count) > 0)) {
        throw Error("Dock layout is managed")
    }
    return ObjC.castRefToObject($.CFPreferencesCopyMultiple($(keys), domain, user, host))
}

function validate(pins) {
    if (Number(pins.count) !== 2) throw Error("Expected only the two Dock pin lists")
    for (const k of keys) {
        const list = pins.objectForKey(k)
        if (!list.isKindOfClass($.NSArray)) throw Error("Missing Dock pin list")
        for (let i = 0; i < Number(list.count); ++i) {
            const item = list.objectAtIndex(i)
            if (!item.isKindOfClass($.NSDictionary) || !item.objectForKey("tile-type").isKindOfClass($.NSString)) {
                throw Error("Invalid Dock tile")
            }
        }
    }
    return pins
}

function savePins(domain, pins) {
    $.CFPreferencesSetMultiple(validate(pins), null, domain, user, host)
    if (!$.CFPreferencesSynchronize(domain, user, host) || !readPins(domain).isEqualToDictionary(pins)) {
        throw Error("Could not verify the Dock update")
    }
}

function tile(path, folder) {
    const url = ObjC.unwrap($.NSURL.fileURLWithPathIsDirectory(path, true).absoluteString)
    const data = { "file-data": { _CFURLString: url, _CFURLStringType: 15 } }
    if (folder) Object.assign(data, stack)
    return { "tile-type": folder ? "directory-tile" : "file-tile", "tile-data": data }
}

// The Dock adds machine-specific fields and can store paths as URLs or plain text.
function matches(pins, paths) {
    const arrays = keys.map(k => pins.objectForKey(k))
    if (Number(arrays[0].count) !== paths.length || Number(arrays[1].count) !== 1) return false
    return paths.concat("/Applications").every((path, i) => {
        const folder = i === paths.length
        const item = folder ? arrays[1].objectAtIndex(0) : arrays[0].objectAtIndex(i)
        const data = item.objectForKey("tile-data")
        const raw = ObjC.unwrap(data.valueForKeyPath("file-data._CFURLString")) || ""
        const actual = raw.startsWith("file:") ? ObjC.unwrap($.NSURL.URLWithString(raw).path) : raw
        return actual.replace(/\/$/, "") === path &&
            ObjC.unwrap(item.objectForKey("tile-type")) === (folder ? "directory-tile" : "file-tile") &&
            (!folder || Object.keys(stack).every(k => ObjC.unwrap(data.objectForKey(k)) === stack[k]))
    })
}

function loadPins(path) {
    return validate($.NSDictionary.dictionaryWithContentsOfFile(path))
}

function run([name, mode, snapshot, restore, ...paths]) {
    const domain = $(name)
    const before = validate(readPins(domain))
    let target
    if (restore) {
        target = loadPins(restore)
        if (before.isEqualToDictionary(target)) return "same"
    } else {
        if (!paths.length) throw Error("No usable apps")
        if (matches(before, paths)) return "same"
        target = $({ "persistent-apps": paths.map(p => tile(p, false)),
                     "persistent-others": [tile("/Applications", true)] })
    }
    if (mode === "check") return "change"
    if (mode === "snapshot") {
        if (!before.writeToFileAtomically(snapshot, true)) throw Error("Unable to save Dock pins")
        return "saved"
    }
    if (mode !== "apply" || !before.isEqualToDictionary(loadPins(snapshot))) return "changed"
    savePins(domain, target)
    return "applied"
}
JXA
}

setup_dock_native() {
    setup_dock_js | /usr/bin/osascript -l JavaScript - com.apple.dock "$@"
}

# Only use app names locally. Never run discovered executables or show
# file paths, terminal control characters or unverified bundle metadata.
setup_dock_names() {
    local dir path name i
    printf '%s\n' "${dock_defaults[@]}" "${dock_apps[@]}"
    for dir in "${dock_dirs[@]}"; do
        for path in "$dir"/*.app; do
            [[ -d "$path" ]] || continue
            name=${path##*/}; name=${name%.app}
            case "$name" in
                ''|*[[:cntrl:]]*|Finder) continue ;;
                Launchpad) [[ -d /System/Applications/Apps.app ]] || continue ;;
            esac
            printf '%s\n' "$name"
        done
    done
    for ((i=0; i<item_count; i++)); do
        path=${app[i]}
        [[ "$path" == *.app ]] || continue
        name=${path##*/}
        printf '%s\n' "${name%.app}"
    done
}

# Use the same lookup for the editor, plan and final confirmation. Only a
# real bundle can reach the native writer, even if installation was requested.
setup_dock_resolve() {
    local name=$1 mode=$2 dir binary i bundle
    dock_path=''; dock_status=Missing
    [[ -n "$name" && "$name" != */* && "$name" != *[[:cntrl:]]* ]] || return 1
    if [[ "$name" == Apps && ! -d /System/Applications/Apps.app ]]; then name=Launchpad; fi
    for dir in "${dock_dirs[@]}"; do
        [[ -f "$dir/$name.app/Contents/Info.plist" ]] || continue
        for binary in "$dir/$name.app/Contents/MacOS/"*; do
            if [[ -f "$binary" && -x "$binary" ]]; then
                dock_path="$dir/$name.app"; dock_status=Installed
                return 0
            fi
        done
    done
    [[ "$mode" != apply ]] || return 1
    for ((i=0; i<item_count; i++)); do
        bundle=${app[i]##*/}
        [[ "$bundle" == "$name.app" && "${picked[i]}" == 1 ]] || continue
        if [[ "$mode" == edit ]]; then
            # Review can be revisited, so an earlier scan may be stale.
            setup_check_item "$i" || continue
        elif [[ "${plan[i]:-new}" != new ]]; then
            continue
        fi
        dock_path="/Applications/${app[i]}"; dock_status=Selected
        return 0
    done
    return 1
}

setup_dock_target() {
    local phase_name=$1 name dock_path dock_status
    dock_paths=(); dock_text=''; restore_file=''
    if [[ -n "${dock_restore:-}" ]]; then
        restore_file="$dock_root/$dock_restore/pins.plist"
        setup_safe_parent "$restore_file" && [[ -f "$restore_file" && ! -L "$restore_file" ]] || return 11
        dock_text="Restore apps and stacks from $dock_restore"
        return 0
    fi
    for name in "${dock_apps[@]}"; do
        setup_dock_resolve "$name" "$phase_name" || continue
        dock_paths+=("$dock_path")
        if [[ "$name" == Apps && "$dock_path" == */Launchpad.app ]]; then name=Launchpad; fi
        dock_text="${dock_text:+$dock_text → }$name"
    done
    (( ${#dock_paths[@]} )) || return 11
    dock_text+=" → Applications (grid)"
}

setup_check_dock() {
    local dock_root="$HOME/.config/mac-setup/dock-backups" restore_file dock_text state
    local -a dock_paths
    setup_safe_parent "$dock_root/check" || return 11
    setup_dock_target check || return 11
    state=$(setup_dock_native check '' "$restore_file" "${dock_paths[@]}" 2>/dev/null) || return 11
    case "$state" in
        same) dock_summary=$dock_text; return 10 ;;
        change) dock_summary=$dock_text ;;
        *) return 11 ;;
    esac
}

setup_restart_dock() {
    /usr/bin/killall -u "$(/usr/bin/id -un)" Dock 2>/dev/null ||
        setup_remind 'Sign out and back in to refresh the Dock.'
}

setup_apply_dock() {
    local dock_root="$HOME/.config/mac-setup/dock-backups" restore_file dock_text state reply backup snapshot i
    local -a dock_paths proposed
    setup_dock_target apply || return 11
    proposed=("${dock_paths[@]}")
    snapshot=$(mktemp "$scratch/dock.XXXXXXXX") || return 1
    if [[ -n "$restore_file" ]]; then
        cp "$restore_file" "$snapshot.restore" || return 1
        restore_file="$snapshot.restore"
    fi
    state=$(setup_dock_native snapshot "$snapshot" "$restore_file" "${dock_paths[@]}") || return 1
    [[ "$state" != same ]] || return 10
    [[ "$state" == saved ]] || return 1
    printf '\n  %s\n  This replaces all pinned apps and stacks. Other pins will be removed.\n' "$dock_text"
    printf '  Your files and apps stay installed. The current pins will be backed up locally.\n\n'
    if ! setup_input 'Type dock to replace pins and restart the Dock' 'Enter to keep the current Dock' ||
        [[ "$reply" != dock ]]; then
        deferred=1
        setup_remind 'Kept your Dock layout.'
        return 0
    fi
    if [[ -z "$restore_file" ]]; then
        setup_dock_target apply || return 11
        (( ${#dock_paths[@]} == ${#proposed[@]} )) || return 11
        for i in "${!proposed[@]}"; do
            [[ "${proposed[i]}" == "${dock_paths[i]}" ]] || return 11
        done
    fi
    setup_safe_parent "$dock_root/check" || return 11
    mkdir -p "$dock_root" || return 1
    backup=$(mktemp -d "$dock_root/dock.XXXXXXXX") || return 1
    setup_create "$backup/pins.plist" 600 < "$snapshot" || return 1
    printf '  Saved current pins in ~/.config/mac-setup/dock-backups/%s\n' "${backup##*/}"
    printf '  Restore them with --restore-dock %s\n' "${backup##*/}"
    state=$(setup_dock_native apply "$backup/pins.plist" "$restore_file" "${dock_paths[@]}") || return 1
    case "$state" in
        same) return 10 ;;
        changed) printf '  Dock changed since confirmation. Keeping your current pins.\n'; return 11 ;;
        applied)
            setup_remind "To undo the Dock change, rerun with --restore-dock ${backup##*/}"
            setup_restart_dock ;;
        *) return 1 ;;
    esac
}

setup_preferences_catalog() {
    dock_defaults=(Apps Mimestream 'Google Chrome' Photos ChatGPT Rex Spotify Obsidian)
    dock_apps=("${dock_defaults[@]}")
    dock_dirs=(/System/Applications /Applications "$HOME/Applications" /System/Applications/Utilities
               /Applications/Utilities '/Applications/Utilities/Adobe Creative Cloud/ACC')
    setup_group desktop 'macOS preferences'
    setup_item pref-dark task 1 'Use Dark appearance'
    setup_item pref-scroll task 1 'Turn off natural scrolling'
    setup_item pref-recents task 1 'Hide recently used apps in the Dock'
    setup_item dock task 0 'Select Dock Order'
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
    local key type plugin brew_name
    local -a pref_args
    about=''; action=''; note=''
    [[ ${1:-} =~ ^(0|[1-9][0-9]*)$ ]] || return 1
    key=${id[$1]:-}; type=${kind[$1]:-}
    case "$type" in
        formula|cask)
            setup_brew_name "$key"
            action="brew install --$type $brew_name" ;;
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
        openscreen) about='Record your screen and edit videos with zooms and captions.'
            note='Includes the openscreen command. Review recording permissions on first launch.' ;;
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
        orca) about='Run AI coding agents side by side in separate Git worktrees.'
            note="Uses StablyAI's Homebrew tap and includes the orca command." ;;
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
            note='Sign in to the App Store before installing.' ;;
        xcode) about='Build and debug Apple apps with the full Xcode IDE.'
            action='mas get 497799835'
            note="Large download for macOS $xcode_min_os or later. Requires App Store sign-in." ;;
        pref-dark) about='Give macOS and supported apps a dark appearance.' ;;
        pref-scroll) about='Reverse the default scrolling direction for this user.' ;;
        pref-recents) about='Hide the recent apps section while keeping your Dock pins.' ;;
        dock)
            about='Select this option to edit your pins on the next screen.'
            local dock_name
            for dock_name in "${dock_apps[@]}"; do action="${action:+$action → }$dock_name"; done
            action+=" → Applications (grid, sorted by name)."
            note='Type dock to confirm. Setup backs up your pins, replaces apps and stacks using osascript and restarts the Dock.'
            if [[ -n "${dock_restore:-}" ]]; then
                about='Restore pinned apps and stacks after a separate confirmation.'
                action="Restore the two pin lists from backup $dock_restore."
            else
                note+=' Skip missing apps. Use Launchpad if Apps is unavailable.'
            fi ;;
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

setup_run_item() {
    local i=$1
    case "${kind[i]}" in
        formula|cask)
            setup_brew_package "${id[i]}" "${kind[i]}" "${app[i]}" || return 1
            case "${id[i]}" in uv|pipx) setup_local_bin ;; esac ;;
        task)
            case "${id[i]}" in
                pref-*) setup_apply_preference "${id[i]}" ;;
                *) setup_task "${id[i]}" ;;
            esac ;;
        *) return 1 ;;
    esac
}

setup_input() {
    local status
    if reply=$("$gum_bin" input --no-show-help --header="$1" --placeholder="$2" \
        --header.foreground=153 --placeholder.foreground=248 --cursor.foreground=111 \
        --prompt.foreground=111 --prompt='› ' --padding="0 0 0 ${input_indent:-2}" --char-limit=200); then
        return 0
    else
        status=$?
        if (( status == 1 )); then reply=''; return 1; fi
        setup_ui_error "$status"
    fi
}

setup_gate() {
    local i stage y count noun=items reply input_indent prompts='' store=0
    local -a counts wrapped
    for ((i=0; i<item_count; i++)); do
        [[ ${plan[i]} == new ]] || continue
        stage=${phase[group[i]]}
        counts[stage]=$((counts[stage]+1))
        case "${id[i]}" in
            xcode|amphetamine) store=1 ;;
            git-identity) prompts+='Git name and email · ' ;;
            gh-login) prompts+='GitHub sign-in · ' ;;
            dock) prompts+='Dock confirmation · ' ;;
        esac
    done
    if (( store )); then prompts="App Store sign-in · $prompts"; fi
    if (( need_clt || store )); then prompts="Admin password · $prompts"; fi

    ui_start 2 Confirm
    y=$first
    if (( ready == 1 )); then noun=item; fi
    ui_put "$y" 2 255 'Ready to install?' 233 0 1
    ui_put "$y" "$((vw-10))" 115 "$ready $noun"
    ui_put "$((y+1))" 2 248 'One approval covers the full plan.'
    y=$((y+2))
    if (( last-y > ${#counts[@]}+4 )); then y=$((y+1)); fi
    for stage in "${!counts[@]}"; do
        count=${counts[stage]}
        ui_put "$y" 2 153 "  ${stages[stage]}" 235 "$((vw-2))"
        ui_put "$y" "$((vw-${#count}-2))" 255 "$count" 235 0 1
        y=$((y+1))
    done
    if (( last-y > 4 )); then y=$((y+1)); fi
    if (( need_brew )); then
        ui_put "$y" 2 248 'Includes Homebrew dependencies.'
        y=$((y+1))
    fi
    if [[ -n "$prompts" ]] && (( y < last-2 )); then
        ui_wrap "$((vw-2))" "${prompts% · }"
        if (( y+1+${#wrapped[@]} <= last-2 )); then
            ui_put "$y" 2 153 'Steps that may need your input' 233 0 1
            for i in "${!wrapped[@]}"; do
                y=$((y+1))
                ui_put "$y" 2 248 "${wrapped[i]}"
            done
        else
            ui_put "$y" 2 248 'Some steps may need your input.'
        fi
        y=$((y+1))
    fi

    if (( y < last-2 )); then y=$((y+1)); fi
    input_indent=$((vx+1))
    ui_footer 'Esc  Review' 'Install'
    # Return the tty to Gum before collecting deliberate typed approval.
    ui_restore
    printf '%s\033[0m\033[?25h\033[%d;%dH' "$frame" "$((vy+y))" 1
    setup_input 'Type install to begin' 'Enter or Esc returns to review' && [[ "$reply" == install ]]
}

setup_recover() {
    local name=$1 exit_status=$2 message=$3
    # Leave the command's own diagnostic visible. Never capture password or auth output.
    printf '\n  %s%sCould not finish%s  %s  ·  exit %s\n  %s\n\n' "$warn" "$bold" "$plain" "$name" "$exit_status" "$message"
    setup_dimensions
    setup_options 3 'Retry this step|retry' 'Skip and continue|skip' 'Stop and show remaining work|stop'
    if [[ "$choice" == back ]]; then choice=stop; fi
}

setup_progress() {
    local stage=$1 n=$2 total=$3 name=$4
    printf '\n  %s%s%s%s   %d / %d   %s\n' "$accent" "$bold" "${stages[stage]}" "$plain" "$n" "$total" "$name"
}

setup_finish() {
    local i count=0 present_count=0 keep_count=0 retries='' note reason
    setup_leave_screen
    for ((i=0; i<item_count; i++)); do
        case "${plan[i]}" in
            complete) count=$((count+1)) ;;
            present) present_count=$((present_count+1)) ;;
            keep)
                keep_count=$((keep_count+1))
                setup_keep_reason "${id[i]}"
                setup_remind "${label[i]}  ·  $reason" ;;
            manual)
                if [[ ${id[i]} == xcode ]]; then
                    setup_remind "Update to macOS $xcode_min_os or later for Xcode, or choose a compatible release at https://developer.apple.com/download/all/"
                else
                    setup_remind "${label[i]}"
                fi ;;
            new|skipped|failed|blocked) retries="${retries:+$retries,}${id[i]}" ;;
        esac
    done
    if [[ -f "$HOME/.config/mac-setup/init.zsh" ]]; then
        local hook='[[ -r "$HOME/.config/mac-setup/init.zsh" ]] && source "$HOME/.config/mac-setup/init.zsh"'
        if ! setup_has_hook "$HOME/.zshrc" "$hook"; then
            setup_remind "Add to ~/.zshrc if needed  ·  $hook"
        fi
    fi
    if [[ -n "$retries" ]]; then printf '\n  %sSetup paused%s\n' "$bold" "$plain"
    else printf '\n  %s✓  Setup complete%s\n' "$bold" "$plain"; fi
    printf '  %d completed   %d already present\n' "$count" "$present_count"
    if (( keep_count )); then printf '  %d preserved\n' "$keep_count"; fi
    for note in "${todo[@]}"; do printf '  [ ] %s\n' "$note"; done
    if [[ -n "$retries" ]]; then
        if [[ -n "${dock_restore:-}" ]]; then
            printf '\n  Restore paused  ·  rerun with --restore-dock %s\n' "$dock_restore"
        else
            printf '\n  Remaining items  ·  rerun with --only %s\n' "$retries"
        fi
        return 1
    fi
    if (( count )); then
        printf '  Open a new terminal. Some macOS changes take effect at next sign-in.\n'
    fi
    return 0
}

setup_apply() {
    local i stage n size dep block status deferred choice stopped=0 unavailable=' '
    local -a todo
    todo=()
    if (( !ready )); then setup_finish; return $?; fi
    setup_gate || return 3
    setup_leave_screen
    for ((stage=0; stage<${#stages[@]}; stage++)); do
        size=0
        for ((i=0; i<item_count; i++)); do
            [[ ${plan[i]} == new ]] && (( phase[group[i]] == stage )) || continue
            for dep in ${requires[i]}; do
                if [[ "$unavailable" == *" $dep "* ]]; then
                    plan[i]=blocked; unavailable="$unavailable${id[i]} "; break
                fi
            done
            if [[ ${plan[i]} == new ]]; then size=$((size+1)); fi
        done
        (( size )) || continue
        setup_needs "$stage"
        while :; do
            # A previous step's recovery choice must not affect this stage.
            choice=''
            if setup_requirements; then break; else status=$?; fi
            [[ "$choice" != stop ]] || break
            setup_recover 'Prerequisites' "$status" 'Check the network, administrator access and Apple Software Update.'
            [[ "$choice" == retry ]] || break
        done
        if [[ "$choice" == stop ]]; then break; fi
        if [[ "$choice" == skip ]]; then
            for ((i=0; i<item_count; i++)); do
                [[ ${plan[i]} == new ]] && (( phase[group[i]] == stage )) || continue
                plan[i]=skipped; unavailable="$unavailable${id[i]} "
            done
            continue
        fi
        n=0
        for ((i=0; i<item_count; i++)); do
            [[ ${plan[i]} == new ]] && (( phase[group[i]] == stage )) || continue
            n=$((n+1)); block=''
            for dep in ${requires[i]}; do
                if [[ "$unavailable" == *" $dep "* ]]; then block=$dep; break; fi
            done
            if [[ -n "$block" ]]; then
                printf '  Skipped %s because %s is unavailable.\n' "${id[i]}" "$block"
                plan[i]=blocked; unavailable="$unavailable${id[i]} "
                continue
            fi
            while :; do
                setup_progress "$stage" "$n" "$size" "${label[i]}"
                status=0; deferred=0
                # Never trust a stale preview. Recheck before every attempt.
                setup_check_item "$i" || status=$?
                if (( status == 0 )); then
                    setup_run_item "$i" || status=$?
                elif (( status != 10 )); then status=11; fi
                case "$status" in
                    0)
                        if (( deferred )); then plan[i]=deferred; printf '  Deferred\n'
                        else
                            plan[i]=complete
                            printf '  %s✓%s Done\n' "$accent" "$plain"
                        fi
                        break ;;
                    10) plan[i]=present; printf '  Already present\n'; break ;;
                    11) plan[i]=keep; unavailable="$unavailable${id[i]} "; printf '  Existing configuration preserved\n'; break ;;
                esac
                setup_recover "${label[i]}" "$status" 'Check the message above. Other steps can continue independently.'
                if [[ "$choice" == retry ]]; then continue; fi
                plan[i]=failed; unavailable="$unavailable${id[i]} "
                if [[ "$choice" != skip ]]; then stopped=1; fi
                break
            done
            (( !stopped )) || break
        done
        (( !stopped )) || break
    done
    setup_finish
}

setup_preflight() {
    local version
    if [[ $(uname -s) != Darwin || $EUID == 0 || ! -d "$HOME" || "$HOME" == / ]]; then
        printf 'Run this from Terminal as a signed-in macOS user, without sudo.\n' >&2
        return 1
    fi
    version=$(sw_vers -productVersion) || return 1
    if [[ $(uname -m) != arm64 || ${version%%.*} -lt 15 ]]; then
        printf 'Use a native Apple Silicon terminal on macOS 15 or later. Check Rosetta settings.\n' >&2
        return 1
    fi
}

setup_main() {
    local dry=0 resume_review=0 only='' status reply choice bold='' plain='' accent='' muted='' warn=''
    local login_path=$PATH
    local dock_restore='' dock_summary='' i
    local -a dock_apps dock_defaults dock_dirs
    local item_count=0 group_count=0 need_clt need_brew selected_count ready present preserved manual
    local -a group_id title group id kind picked initial active label app requires phase stages plan remembered
    remembered=()
    local brew_bin=/opt/homebrew/bin/brew gum_bin='' rows cols width xcode_min_os
    stages=('Developer tools' 'Shell and prompt' 'Applications' 'Media and App Store' 'Mac and accounts')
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
            --restore-dock)
                if [[ -n "$only" || ! "${2:-}" =~ ^dock\.[a-zA-Z0-9]{8}$ ]]; then setup_usage >&2; return 2; fi
                dock_restore=$2; only=dock; shift
                for ((i=0; i<item_count; i++)); do
                    if [[ ${id[i]} == dock ]]; then label[i]='Restore saved Dock pins'; fi
                done ;;
            *) setup_usage >&2; return 2 ;;
        esac
        shift
    done
    if [[ -n "$only" ]]; then setup_only "$only" || return 2; fi
    initial=("${picked[@]}")
    setup_resolve || return 1
    if (( !dry )); then setup_preflight || return 1; fi
    # A piped script still has a controlling terminal. A redirected dry run
    # must stay noninteractive so a report can be saved or used in checks.
    if [[ ${TERM:-dumb} == dumb || ( $dry == 1 && ! -t 1 ) ]] || ! { exec 3<>/dev/tty; } 2>/dev/null; then
        if (( dry )); then
            setup_scan
            setup_preview
            printf '  Dry run. No downloads or changes.\n'
            return 0
        fi
        printf 'Open a terminal with cursor support, or use --dry-run.\n' >&2
        return 2
    fi
    exec 0<&3 1>&3 2>&3 3>&-
    if [[ -z "${NO_COLOR:-}" ]]; then
        bold=$'\033[1m'; plain=$'\033[0m'; muted=$'\033[90m'; accent=$'\033[36m'; warn=$'\033[33m'
    fi
    local frame='' vw vh vx vy top foot first last saved_tty='' in_screen=0
    setup_dimensions
    trap setup_leave_screen EXIT
    trap 'setup_ui_error 130' INT TSTP
    trap 'exit 143' TERM HUP
    if (( !dry )); then
        local temp_root=${TMPDIR:-/tmp}
        [[ "$temp_root" == /* ]] || temp_root=/tmp
        scratch=$(mktemp -d "$temp_root/mac-setup.XXXXXXXX") || return 1
        trap 'setup_leave_screen; rm -rf -- "$scratch"' EXIT
        setup_bootstrap_gum || return 1
    fi
    cd "$HOME" || return 1
    while :; do
        status=0
        setup_plan || status=$?
        if (( status != 0 )); then
            setup_leave_screen
            if (( status == 2 )); then printf 'Cancelled. No changes applied.\n'; return 0; fi
            return "$status"
        fi
        if (( dry )); then
            setup_leave_screen
            setup_dry_summary
            return $?
        fi
        setup_apply || status=$?
        if (( status != 3 )); then return "$status"; fi
        resume_review=1
    done
}

setup_catalog() {
    # Minimum macOS for the full App Store release, independent of Command Line Tools.
    xcode_min_os=26.6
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
    setup_item chatgpt cask 1 'ChatGPT desktop' 'ChatGPT.app'
    setup_item codex cask 1 'Codex CLI'
    setup_item orca cask 1 'Orca' 'Orca.app'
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
    setup_item openscreen cask 1 'OpenScreen' 'Openscreen.app'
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
    # Leave personal input until the selected apps and settings have run.
    setup_group version-control 'Git settings'
    setup_item git-ignore task 1 'Global ignore file for OS and build artifacts'
    setup_item git-identity task 1 'Ask locally for missing Git name and email'

    setup_group accounts 'GitHub sign-in'
    setup_item gh-login task 1 'Offer GitHub browser login with gh' '' gh
}

setup_local_bin() {
    setup_profile 'export PATH="$HOME/.local/bin:$PATH"'
}

setup_nvm() {
    # Stage NVM v0.42.0 privately. A failed LTS download must remain retryable.
    [[ ! -e "$HOME/.nvm" && ! -L "$HOME/.nvm" ]] || return 11
    setup_checkout nvm-sh/nvm 2c3c81460220c3164d991cfcd68f130dc85e25e2 "$scratch/nvm" nvm.sh || return 1
    (
        export NVM_DIR="$scratch/nvm"
        . "$NVM_DIR/nvm.sh" --no-use || exit 1
        cd "$scratch" || exit 1
        nvm install --lts || exit 1
        if [[ ! -s "$NVM_DIR/alias/default" ]]; then nvm alias default 'lts/*' || exit 1; fi
        node --version
    ) || return 1
    setup_enable_nvm || return 1
    [[ ! -e "$HOME/.nvm" && ! -L "$HOME/.nvm" ]] &&
        mv -n "$scratch/nvm" "$HOME/.nvm" && [[ ! -e "$scratch/nvm" ]]
}

# uv ships its own download index. Exclude prereleases and free-threaded builds.
setup_stable_python() {
    awk -F- -v series="$1" '
        $1 == "cpython" && $2 ~ /^3\.[0-9]+\.[0-9]+$/ {
            split($2,v,/[.]/)
            if (series != "latest" && ("3." v[2]) != series) next
            if (!best || v[2]+0 > minor || (v[2]+0 == minor && v[3]+0 > patch)) {
                best=$2; minor=v[2]+0; patch=v[3]+0
            }
        }
        END { if (!best) exit 1; print best }
    '
}

setup_python() {
    local series=$1 resolved
    local line='export PATH="$HOME/.local/bin:$PATH"'
    if [[ ! -s "$scratch/versions" ]]; then
        uv python list --no-config --color never --only-downloads --all-versions > "$scratch/uv-index" &&
            mv "$scratch/uv-index" "$scratch/versions" || return 1
    fi
    resolved=$(setup_stable_python "$series" < "$scratch/versions") || {
        printf 'uv has no stable CPython match for %s.\n' "$series" >&2
        return 1
    }
    if [[ -f "$scratch/python-$resolved" ]]; then return 10; fi
    if [[ -x "$HOME/.local/share/uv/python/cpython-$resolved-macos-aarch64-none/bin/python3" ]]; then
        return 10
    fi
    local executable="$HOME/.local/bin/python${resolved%.*}"
    if [[ -e "$executable" || -L "$executable" ]]; then
        printf '  Keeping an existing Python executable or link.\n'
        return 11
    fi
    printf '  Resolved %s to CPython %s.\n' "$series" "$resolved"
    if [[ -f "$scratch/python-default" || -e "$HOME/.local/bin/python" || -L "$HOME/.local/bin/python" ||
          -e "$HOME/.local/bin/python3" || -L "$HOME/.local/bin/python3" ]]; then
        uv python install --no-config "$resolved" || return 1
    else
        uv python install --no-config --default "$resolved" && touch "$scratch/python-default" || return 1
    fi
    # uv may have been present before setup, so no profile hook was created.
    if [[ ":${login_path:-}:" != *":$HOME/.local/bin:"* ]] &&
        ! setup_has_hook "$HOME/.zprofile" "$line"; then
        setup_remind "Add to ~/.zprofile if needed  ·  $line"
    fi
    touch "$scratch/python-$resolved"
}

setup_git_ignore() {
    if git config --global --get core.excludesFile >/dev/null; then
        printf '  Keeping the configured global excludes file.\n'
        return 0
    fi
    # Git reads this path by default when core.excludesFile is unset.
    setup_create "${XDG_CONFIG_HOME:-$HOME/.config}/git/ignore" <<'IGNORE'
.DS_Store
Desktop.ini
._*
Thumbs.db
.Spotlight-V100
.Trashes
node_modules/
venv/
*.pyc
*.out
.sass-cache/
IGNORE
}

setup_store() {
    local bundle=$1 number=$2
    if [[ -d "/Applications/$bundle" || -d "$HOME/Applications/$bundle" ]]; then
        printf '  Already installed.\n'
        return 0
    fi
    printf '  Getting %s from the App Store. Sign in if prompted.\n' "$bundle"
    if mas get "$number"; then return 0; fi
    printf '  Check App Store sign-in or install %s at https://apps.apple.com/app/id%s\n' "$bundle" "$number"
    return 1
}

setup_task() {
    local reply
    case "$1" in
        dock) setup_apply_dock ;;
        omz|plugin-*|prompt) setup_shell_task "$1" ;;
        nvm) setup_nvm ;;
        python-latest) setup_python latest ;;
        python-3*) setup_python "3.${1#python-3}" ;;
        code-dir) mkdir -p "$HOME/Code" ;;
        git-ignore) setup_git_ignore ;;
        git-identity) setup_identity ;;
        gh-login)
            if gh auth status --hostname github.com >/dev/null 2>&1; then
                printf '  Already signed in to GitHub.\n'
                return 0
            fi
            setup_dimensions
            setup_options 2 'Do this later|later' 'Sign in to GitHub in a browser|login'
            if [[ "$choice" == login ]]; then
                gh auth login --hostname github.com --web --git-protocol https
            else
                deferred=1
                setup_remind 'Run gh auth login when ready.'
            fi ;;
        amphetamine) setup_store Amphetamine.app 937984704 ;;
        xcode) setup_store Xcode.app 497799835 ;;
        *) printf 'Unsupported task %s\n' "$1" >&2; return 1 ;;
    esac
}

# Use one source line and per-feature markers so later selections keep their order.
setup_shell_enable() {
    local root="$HOME/.config/mac-setup"
    setup_create "$root/init.zsh" <<'ZSH' || return 1
_mac_setup_enabled="$HOME/.config/mac-setup/enabled"
_mac_setup_plugins="$HOME/.oh-my-zsh/custom/plugins"
if [[ -f "$_mac_setup_enabled/omz" && -r "$HOME/.oh-my-zsh/oh-my-zsh.sh" ]] && (( ! $+functions[omz] )); then
    export ZSH="$HOME/.oh-my-zsh"
    ZSH_THEME=""
    typeset -gaU plugins
    for _mac_setup_plugin in git macos z terraform; do
        [[ -f "$_mac_setup_enabled/plugin-$_mac_setup_plugin" ]] && plugins+=("$_mac_setup_plugin")
    done
    unset _mac_setup_plugin
    if [[ -f "$_mac_setup_enabled/plugin-suggest" && -r "$_mac_setup_plugins/zsh-autosuggestions/zsh-autosuggestions.plugin.zsh" ]]; then
        plugins+=(zsh-autosuggestions)
    fi
    # Oh My Zsh runs compinit. Register extra completion functions before it starts.
    if [[ -f "$_mac_setup_enabled/plugin-complete" && -d "$_mac_setup_plugins/zsh-completions/src" ]]; then
        fpath+=("$_mac_setup_plugins/zsh-completions/src")
    fi
    source "$ZSH/oh-my-zsh.sh"
fi
if [[ -f "$_mac_setup_enabled/nvm" && -s "$HOME/.nvm/nvm.sh" ]] && (( ! $+functions[nvm] )); then
    export NVM_DIR="$HOME/.nvm"
    source "$NVM_DIR/nvm.sh"
    [[ -s "$NVM_DIR/bash_completion" ]] && source "$NVM_DIR/bash_completion"
fi
if [[ -f "$_mac_setup_enabled/prompt" ]] && (( $+commands[starship] && ! $+functions[prompt_starship_precmd] )); then
    eval "$(starship init zsh)"
fi
if [[ -f "$_mac_setup_enabled/plugin-highlight" && -r "$_mac_setup_plugins/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh" ]]; then
    source "$_mac_setup_plugins/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh"
fi
unset _mac_setup_enabled _mac_setup_plugins
ZSH
    setup_hook "$HOME/.zshrc" '[[ -r "$HOME/.config/mac-setup/init.zsh" ]] && source "$HOME/.config/mac-setup/init.zsh"' &&
        setup_create "$root/enabled/$1" </dev/null
}

setup_enable_nvm() {
    setup_shell_enable nvm
}

setup_shell_task() {
    local custom="$HOME/.oh-my-zsh/custom/plugins"
    case "$1" in
        omz)
            if [[ -f "$HOME/.zshrc" ]] && grep -Eq '^[[:space:]]*(source|[.])[[:space:]].*oh-my-zsh[.]sh' "$HOME/.zshrc"; then
                printf 'Your .zshrc already loads Oh My Zsh. Keep its plugins or integrate the new ones manually.\n' >&2
                return 1
            fi
            setup_checkout ohmyzsh/ohmyzsh aa66aabd6b64e90c66d9e177bcd0d8e01c0201a5 \
                "$HOME/.oh-my-zsh" oh-my-zsh.sh || return 1 ;;
        plugin-git|plugin-macos|plugin-z|plugin-terraform) ;;
        plugin-suggest)
            setup_checkout zsh-users/zsh-autosuggestions 85919cd1ffa7d2d5412f6d3fe437ebdbeeec4fc5 \
                "$custom/zsh-autosuggestions" zsh-autosuggestions.plugin.zsh || return 1 ;;
        plugin-complete)
            setup_checkout zsh-users/zsh-completions 679bff94cdb7ff19cdc97b13dafdc1d57ff9fcca \
                "$custom/zsh-completions" zsh-completions.plugin.zsh || return 1 ;;
        plugin-highlight)
            setup_checkout zsh-users/zsh-syntax-highlighting 018091c7374aaa1ff5dd352e9c180fbe3dcdab28 \
                "$custom/zsh-syntax-highlighting" zsh-syntax-highlighting.zsh || return 1 ;;
        prompt)
            setup_create "$HOME/.config/starship.toml" <<'TOML' || return 1
add_newline = false
format = '$directory( $git_branch$python$nodejs$ruby$golang$rust$java$dotnet$php$deno$bun$elixir) $character'

[directory]
format = '[$path]($style)'
truncation_length = 0
truncate_to_repo = false

[character]
success_symbol = '[>](bold green)'
error_symbol = '[>](bold red)'
vimcmd_symbol = '[>](bold green)'

[git_branch]
symbol = 'git '
format = '\[[$symbol$branch]($style)\]'
[python]
format = '\[[${symbol}${pyenv_prefix}(${version})(\($virtualenv\))]($style)\]'
[nodejs]
symbol = 'node '
format = '\[[$symbol($version)]($style)\]'
[ruby]
format = '\[[$symbol($version)]($style)\]'
[golang]
format = '\[[$symbol($version)]($style)\]'
[rust]
format = '\[[$symbol($version)]($style)\]'
[java]
format = '\[[$symbol($version)]($style)\]'
[dotnet]
format = '\[[$symbol($version)(🎯 $tfm)]($style)\]'
[php]
format = '\[[$symbol($version)]($style)\]'
[deno]
format = '\[[$symbol($version)]($style)\]'
[bun]
format = '\[[$symbol($version)]($style)\]'
[elixir]
format = '\[[$symbol($version \(OTP $otp_version\))]($style)\]'
TOML
            ;;
        *) return 1 ;;
    esac
    setup_shell_enable "$1"
}

# Keep this as the final, complete command. A truncated pipe cannot start setup.
if [[ -z "${BASH_SOURCE[0]:-}" || "${BASH_SOURCE[0]}" == "$0" ]]; then
    setup_main "$@"
    exit $?
fi

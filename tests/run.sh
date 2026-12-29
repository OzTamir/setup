#!/bin/bash
# Offline tests. Only write in a temporary home. Never call the real apply path.
set -eo pipefail
cd "$(dirname "$0")/.."
root=$PWD
tmp=$(mktemp -d "${TMPDIR:-/tmp}/mac-setup-test.XXXXXXXX")
trap 'rm -rf -- "$tmp"' EXIT
export HOME="$tmp/blank home" PATH=/usr/bin:/bin:/usr/sbin:/sbin
mkdir -p "$HOME"
fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
pass() { printf 'ok  %s\n' "$*"; }

/bin/bash -n install.sh
/bin/bash install.sh --list > "$tmp/catalog"
awk -F '\t' 'NF != 6 || $4 !~ /^[01]$/ || $2 !~ /^[a-z0-9+-]+$/ || seen[$2]++ {exit 1}
    END {if (NR < 10) exit 1}' "$tmp/catalog" || fail "invalid catalog"
pass 'syntax and unique catalog IDs'

cat install.sh | MAC_SETUP_GUM_ARCHIVE="$tmp/nonexistent.tar.gz" /bin/bash -s -- --dry-run > "$tmp/defaults"
grep -q 'Dark appearance' "$tmp/defaults"
! grep -q 'Show hidden files' "$tmp/defaults" || fail "optional tweak selected"
grep -q 'Dry run' "$tmp/defaults"
if /bin/bash install.sh --only no-such-group --dry-run > /dev/null 2>&1; then fail 'unknown group'; fi
if /bin/bash install.sh --only 'a[$(touch BAD)]' --dry-run > /dev/null 2>&1; then fail 'bad ID'; fi
/bin/bash install.sh --only pref-period --dry-run > "$tmp/one"
grep -q 'double-space' "$tmp/one"
if grep -Eq 'Homebrew|Dark appearance' "$tmp/one"; then fail 'extra prerequisites'; fi
[[ -z "$(ls -A "$HOME")" ]] || fail 'preview changed home'
pass 'piped preview, defaults, bad input and isolated selection'

# shellcheck source=../install.sh
source "$root/install.sh"
scratch="$tmp"; accent=''; warn=''; muted=''; bold=''; plain=''; in_screen=0
brew_bin="$tmp/prefix/bin/brew"
unset GIT_CONFIG_GLOBAL XDG_CONFIG_HOME
stages=(Dev Shell Apps Creative System)
expect_status() {
    local want=$1 got=0; shift
    "$@" || got=$?
    [[ $got == "$want" ]] || fail "$1 expected status $want, got $got"
}

group_count=0; item_count=0
setup_catalog
for ((t=0; t<item_count; t++)); do picked[t]=1; done
setup_resolve
[[ $selected_count -eq $item_count ]]
pass 'all dependencies are defined and ordered'

(
    setup_probe_preference() { return 0; }
    defaults() { printf '%s\n' "$*" >> "$tmp/prefs"; }
    for ((t=0; t<item_count; t++)); do
        case "${id[t]}" in pref-*) setup_apply_preference "${id[t]}" ;; esac
    done
    grep -q 'show-recents -bool false' "$tmp/prefs"
    grep -q 'com.apple.swipescrolldirection -bool false' "$tmp/prefs"
    [[ -d "$HOME/Screenshots" ]]
    setup_probe_preference() { [[ $2 == EnableTopTilingByEdgeDrag ]] && return 11; return 0; }
    defaults() { fail 'partial group overwritten'; }
    expect_status 11 setup_apply_preference pref-tiling
    setup_probe_preference() { return 10; }
    expect_status 10 setup_apply_preference pref-dark
    setup_probe_preference() { return 0; }
    defaults() { return 1; }
    if setup_apply_preference pref-tiling; then fail 'defaults failure masked'; fi
)
pass 'preferences and error handling with mocked defaults'

# Check the script stays inert if the final compound command is truncated.
sed '$d' install.sh > "$tmp/incomplete"
if /bin/bash "$tmp/incomplete" --dry-run > "$tmp/cut" 2>/dev/null; then fail 'missing guard'; fi
[[ ! -s "$tmp/cut" ]]
pass 'interrupted stream'

(
    HOME="$tmp/explanations only"
    group_count=0; item_count=0
    setup_catalog
    setup_probe_preference() { return 0; }
    mkdir() {
        [[ $# == 1 && $1 == "$HOME/Screenshots" ]] || fail 'unexpected folder'
        printf '%s\n' 'mkdir "$HOME/Screenshots"'
    }
    defaults() {
        if [[ $3 == location ]]; then
            [[ $5 == "$HOME/Screenshots" ]] || fail 'wrong screenshot location'
            set -- "$1" "$2" "$3" "$4" '"$HOME/Screenshots"'
        fi
        printf 'defaults %s\n' "$*"
    }
    for ((i=0; i<item_count; i++)); do
        key=${id[i]}
        about=''; action=''; note=''
        setup_explain "$i" || fail "no explanation for $key"
        [[ -n $about && -n $action && -n $note && $action != *"$HOME"* ]] || fail "incomplete or private explanation for $key"
        case "${kind[i]}:$key" in
            formula:*|cask:*) expected="brew install --${kind[i]} $key" ;;
            task:pref-*) expected=$(setup_apply_preference "$key") ;;
            task:amphetamine) expected='mas get 937984704' ;;
            task:xcode) expected='mas get 497799835' ;;
            task:gh-login) expected='gh auth login --hostname github.com --web --git-protocol https' ;;
            task:code-dir) expected='mkdir -p "$HOME/Code"' ;;
            *) continue ;;
        esac
        [[ $action == "$expected" ]] || fail "command mismatch for $key"
    done
    expect_status 1 setup_explain "$item_count"
    expect_status 1 setup_explain 'not-an-index'
    help_text=$(setup_main --explain pnpm)
    [[ $help_text == *'brew install --formula pnpm'* && $help_text == *'Requires nvm'* ]] ||
        fail 'missing command or dependency in --explain'
    expect_status 2 setup_main --explain unknown-item 2>/dev/null
    id[0]=unknown-catalog-id
    expect_status 1 setup_explain 0
)
pass 'explanations for every item, command parity, privacy and unknown IDs'

(
    group_count=0; item_count=0
    setup_catalog
    setup_check_item() {
        case "${id[$1]}" in
            "$tool") return "$tool_status" ;;
            "$request") return 0 ;;
            *) fail "unrelated dependency ${id[$1]} for $request" ;;
        esac
    }
    for request in gh-login python-314; do
        if [[ $request == gh-login ]]; then tool=gh; else tool=uv; fi
        setup_only "$request"
        for tool_status in 0 10; do
            setup_resolve
            setup_scan
            summary=''
            for ((i=0; i<item_count; i++)); do
                if (( active[i] )); then summary+=" ${id[i]}:${plan[i]}:${picked[i]}"; fi
            done
            if (( tool_status == 10 )); then
                [[ $summary == " $tool:present:0 $request:new:1" && $ready == 1 && $present == 1 &&
                   $need_brew == 0 && $need_clt == 0 ]] || fail "$request reinstalls an existing $tool"
            else
                [[ $summary == " $tool:new:0 $request:new:1" && $ready == 2 && $present == 0 &&
                   $need_brew == 1 && $need_clt == 1 ]] || fail "$request missing dependency $tool"
            fi
        done
    done
)
pass 'scoped GitHub login and Python 3.14 with missing or existing gh and uv'

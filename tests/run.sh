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
setup_dimensions() { rows=24; cols=80; }
setup_options() { choice=get; }
setup_input() { reply=''; }
setup_gate() { return 0; }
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
    group_count=0; item_count=0
    setup_group dev First
    setup_item test-a formula 0 'Dependency'
    setup_item test-b task 1 'Selected' '' test-a
    setup_item test-c task 1 'Independent'
    picked=(0 1 1)
    setup_check_item() { return 0; }
    setup_resolve
    setup_scan
    [[ "${active[*]}" == '1 1 1' && "${picked[*]}" == '0 1 1' && $need_brew == 1 ]]
    setup_requirements() { return 0; }
    setup_options() { choice=skip; }
    setup_run_item() { echo "$1" >> "$tmp/ran"; [[ $1 != 0 ]]; }
    if setup_apply > "$tmp/result" 2>&1; then fail 'missing failure'; fi
    [[ $(cat "$tmp/ran") == $'0\n2' ]]
    grep -q -- '--only test-a,test-b' "$tmp/result"
    setup_check_item() { if [[ $1 == 1 ]]; then return 10; fi; return 0; }
    setup_resolve
    setup_scan
    [[ "${active[*]}" == '0 1 1' && $need_brew == 0 ]]
)
pass 'pruned dependencies, skip independent failures and retry IDs'

(
    # Skip a failed prerequisite and then a failed item. Neither choice may
    # carry over to another stage, and Git identity must wait for downloads.
    setup_only code-dir,omz,notion,vlc,pref-dark,git-identity
    setup_check_item() { return 0; }
    setup_resolve; setup_scan
    gates=0; checks=''; ran=''
    setup_gate() {
        gates=$((gates+1))
        [[ $need_brew == 1 && -z "$checks" ]] || fail 'expected one full-plan approval before any changes'
    }
    setup_requirements() {
        checks+="$stage"
        [[ $stage != 1 ]]
    }
    setup_options() { choice=skip; }
    setup_run_item() {
        ran+=" ${id[$1]}"
        [[ ${id[$1]} != notion ]]
    }
    expect_status 1 setup_apply > "$tmp/stages"
    [[ $gates == 1 && $checks == 01234 && $ran == ' code-dir notion vlc pref-dark git-identity' ]]
    grep -q -- '--only omz,notion' "$tmp/stages"
)
pass 'one approval, independent recovery across stages and late Git identity'

(
    # Exercise the recovery prompt and retry loop with one failed folder creation.
    HOME="$tmp/recovery"; mkdir "$HOME"
    setup_only code-dir
    setup_resolve
    setup_scan
    attempts=0; prompts=0
    mkdir() {
        [[ $* == "-p $HOME/Code" ]] || fail 'unexpected recovery target'
        attempts=$((attempts+1))
        if (( attempts == 1 )); then return 73; fi
        /bin/mkdir "$@"
    }
    setup_options() {
        prompts=$((prompts+1))
        [[ $prompts == 1 && $* == *'|retry'* ]] || fail 'unexpected recovery prompt'
        choice=retry
    }
    setup_apply > "$tmp/recovery-result"
    [[ $attempts == 2 && $prompts == 1 && -d "$HOME/Code" ]]
    grep -q 'exit 73' "$tmp/recovery-result"
)
pass 'retry a failed step through the recovery prompt'

todo=()
printf 'keep me\n' > "$HOME/.zshrc"
setup_hook "$HOME/.zshrc" 'extra setup'
setup_hook "$HOME/.zshrc" 'extra setup'
[[ $(cat "$HOME/.zshrc") == 'keep me' && ${#todo[@]} == 1 ]]
ln -s "$HOME/.zshrc" "$HOME/.zprofile"
setup_hook "$HOME/.zprofile" 'bad line'
[[ $(cat "$HOME/.zshrc") == 'keep me' ]]
ln -s "$tmp" "$HOME/linked"
expect_status 11 setup_create "$HOME/linked/unsafe" <<< 'avoid'
[[ ! -e "$tmp/unsafe" ]]
setup_create "$HOME/.config/test-file" <<< 'original'
setup_create "$HOME/.config/test-file" <<< 'original'
if setup_create "$HOME/.config/test-file" <<< 'other' 2>/dev/null; then fail 'overwrote a file'; fi
[[ $(cat "$HOME/.config/test-file") == original ]]
pass 'existing files, symlinks, linked directories and conflicting templates'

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

(
    brew_bin="$tmp/mock/bin/brew"; mkdir -p "$tmp/mock/bin"
    export HOMEBREW_ASK=1
    unset HOMEBREW_NO_ASK
    cat > "$brew_bin" <<'FAKE'
#!/bin/bash
echo "$* ask=${HOMEBREW_ASK-unset} no_ask=${HOMEBREW_NO_ASK-unset}" >> "$HOME/brew-log"
case "$1" in
    list) [[ $3 == present ]] ;;
    install) [[ $HOMEBREW_NO_INSTALL_CLEANUP == 1 && $HOMEBREW_NO_INSTALLED_DEPENDENTS_CHECK == 1 ]] ;;
    *) exit 1 ;;
esac
FAKE
    chmod +x "$brew_bin"
    mkdir -p "$HOME/Applications/Example.app"
    setup_brew_package present formula ''
    expect_status 11 setup_check_package example cask Example.app
    mkdir -p "$HOME/Applications/Example.app/Contents/MacOS"
    touch "$HOME/Applications/Example.app/Contents/Info.plist"
    cp "$brew_bin" "$HOME/Applications/Example.app/Contents/MacOS/Fake"
    expect_status 10 setup_brew_package example cask Example.app
    mkdir -p "$tmp/mock/Cellar/fixture/1.0"
    touch "$tmp/mock/Cellar/fixture/1.0/INSTALL_RECEIPT.json"
    expect_status 10 setup_check_package fixture formula ''
    ln -s /absent "$HOME/Applications/Dangling.app"
    expect_status 11 setup_check_app Dangling.app
    setup_brew_package missing cask Missing.app
    setup_brew_package test-formula formula ''
    setup_brew_package orca cask FixtureOrca.app
    [[ "$HOMEBREW_ASK" == 1 && -z "${HOMEBREW_NO_ASK+x}" ]]
    diff -u "$HOME/brew-log" - <<'EXPECTED'
list --formula present ask=1 no_ask=unset
list --cask missing ask=1 no_ask=unset
install --cask missing ask=unset no_ask=1
list --formula test-formula ask=1 no_ask=unset
install --formula test-formula ask=unset no_ask=1
list --cask stablyai/orca/orca ask=1 no_ask=unset
install --cask stablyai/orca/orca ask=unset no_ask=1
EXPECTED
)
pass 'skip installed packages and scope automatic dependency approval to installs'

(
    brew_bin="$tmp/orca/bin/brew"
    bundle=FixtureOrca.app
    contents="$HOME/Applications/$bundle/Contents"
    mkdir -p "$contents/MacOS"
    cp /usr/bin/true "$contents/MacOS/Orca"
    /usr/bin/plutil -create xml1 "$contents/Info.plist"
    /usr/bin/plutil -insert CFBundleIdentifier -string org.example.other "$contents/Info.plist"
    expect_status 11 setup_check_package orca cask "$bundle"
    /usr/bin/plutil -replace CFBundleIdentifier -string com.stablyai.orca "$contents/Info.plist"
    expect_status 10 setup_check_package orca cask "$bundle"
    for token in orca@rc orca; do
        brew_bin="$tmp/receipt-$token/bin/brew"
        rack="$tmp/receipt-$token/Caskroom/$token/.metadata"
        mkdir -p "$rack"
        touch "$rack/INSTALL_RECEIPT.json"
        expect_status 11 setup_check_package orca cask MissingOrca.app
    done
)
pass 'distinguish StablyAI Orca from unrelated apps and protect conflicting casks'

(
    export HOME="$tmp/clean mac" XDG_CONFIG_HOME="$tmp/clean mac/.config"
    mkdir -p "$HOME"
    cd "$HOME"
    scratch="$tmp/mock-install"; mkdir "$scratch"
    backup=''
    # Don't read any real Git files, preferences, Keychain or account state.
    setup_requirements() { setup_profile 'eval "$(/opt/homebrew/bin/brew shellenv zsh)"'; }
    setup_check_package() { return 0; }
    setup_check_app() { return 0; }
    setup_probe_preference() { return 0; }
    setup_store() { return 0; }
    setup_brew_package() { printf '%s\n' "$1" >> "$tmp/packages"; }
    setup_options() { choice=later; }
    gh() { return 1; }
    git() { [[ "$*" == 'config --global --get '* ]] && return 1; return 91; }
    defaults() { echo "$*" >> "$tmp/mock-prefs"; }
    mas() { [[ $1 == get && ( $2 == 937984704 || $2 == 497799835 ) ]]; }
    setup_checkout() {
        mkdir -p "$3" || return 1
        if [[ $1 == nvm-sh/nvm ]]; then
            mkdir -p "$3/versions/node/v1/bin"; touch "$3/versions/node/v1/bin/node"; chmod +x "$3/versions/node/v1/bin/node"
            cat > "$3/nvm.sh" <<'STUB'
nvm() {
    case "$*" in
        'install --lts'|'alias default lts/*') return 0 ;;
        *) return 1 ;;
    esac
}
node() { [[ $1 == --version ]]; }
STUB
        else
            touch "$3/$4"
        fi
    }
    uv() {
        if [[ $2 == list ]]; then
            printf '%s\n' cpython-3.12.8-macos-arm64 cpython-3.17.0rc1-macos-arm64 \
                cpython-3.15.1-macos-arm64 cpython-3.15.10-macos-arm64 \
                cpython-3.15.9-macos-arm64 cpython-3.16.1+freethreaded-macos-arm64 pypy-3.18.0-macos-arm64
        elif [[ $2 == install ]]; then echo "$*" >> "$tmp/python-installs"
        else return 1
        fi
    }
    group_count=0; item_count=0
    setup_catalog
    setup_resolve
    setup_scan
    setup_apply > "$tmp/first-run"
    [[ -d "$HOME/Code" && -f "$HOME/.config/git/ignore" ]]
    [[ -e "$HOME/.config/mac-setup/enabled/plugin-complete" ]]
    [[ -e "$HOME/.config/mac-setup/enabled/nvm" ]]
    [[ -f "$HOME/.config/starship.toml" && ! -e "$HOME/.local/bin/npx" ]]
    /bin/zsh -n "$HOME/.config/mac-setup/init.zsh"
    [[ $(grep -cx notion "$tmp/packages") == 1 ]]
    [[ $(cat "$tmp/python-installs") == 'python install --no-config --default 3.15.10' ]]
    expect_status 10 setup_task python-315
    setup_task python-312
    [[ $(cat "$tmp/python-installs") == $'python install --no-config --default 3.15.10\npython install --no-config 3.12.8' ]]
    cp "$HOME/.zshrc" "$tmp/rc"
    cp "$HOME/.zprofile" "$tmp/profile"
    scratch="$tmp/mock-second"; mkdir "$scratch"
    setup_resolve; setup_scan
    setup_apply > "$tmp/second-run"
    cmp "$HOME/.zshrc" "$tmp/rc"
    cmp "$HOME/.zprofile" "$tmp/profile"
    [[ $(grep -c 'local/bin' "$HOME/.zprofile") == 1 ]]
)
pass 'mocked default installation twice, shell wiring and stable Python resolution'

(
    todo=()
    setup_options() { fail 'second confirmation for approved App Store app'; }
    mas() { echo "$*" >> "$tmp/mas"; [[ $2 == 12345 ]]; }
    setup_store MissingFixture.app 12345
    expect_status 1 setup_store OtherFixture.app 54321 > "$tmp/store-failure"
    [[ $(cat "$tmp/mas") == $'get 12345\nget 54321' ]]
    grep -q 'Check App Store sign-in.*id54321' "$tmp/store-failure"
    setup_profile 'test link' 2>/dev/null
    setup_profile 'test link' 2>/dev/null
    [[ ${#todo[@]} == 1 ]]
    [[ $(cat "$HOME/.zshrc") != *'test link'* ]]
)
pass 'approved App Store installs, sign-in failure and profile follow-ups'

(
    todo=()
    HOME="$tmp/linked-profile"; mkdir "$HOME"
    line='export PATH="$HOME/.local/bin:$PATH"'
    printf '%s\n' "$line" > "$HOME/managed"
    ln -s managed "$HOME/.zprofile"
    setup_has_hook "$HOME/managed" "$line"
    expect_status 1 setup_has_hook "$HOME/.zprofile" "$line"
    setup_hook "$HOME/.zprofile" "$line"
    [[ ${#todo[@]} == 1 && -L "$HOME/.zprofile" && $(cat "$HOME/managed") == "$line" ]]
)
pass 'check hooks only in regular, unlinked shell profiles'

(
    printf '%s\n' cpython-3.12.9-macos-aarch64-none > "$scratch/versions"
    HOME="$tmp/existing-uv"; todo=(); login_path=/usr/bin:/bin
    mkdir -p "$HOME/.local/bin"
    ln -s /missing-fixture "$HOME/.local/bin/python3"
    uv() { echo "$*" >> "$tmp/uv-retry"; }
    setup_python 3.12
    [[ $(cat "$tmp/uv-retry") == 'python install --no-config 3.12.9' ]]
    [[ ! -e "$HOME/.zprofile" && ${todo[0]} == *'.local/bin'* ]]
    if setup_stable_python latest <<< 'cpython-3.21.0b1-macos-aarch64-none'; then fail 'prerelease selected'; fi
)
pass 'existing Python links retained and preview builds excluded'

# Check the script stays inert if the final compound command is truncated.
sed '$d' install.sh > "$tmp/incomplete"
if /bin/bash "$tmp/incomplete" --dry-run > "$tmp/cut" 2>/dev/null; then fail 'missing guard'; fi
[[ ! -s "$tmp/cut" ]]
pass 'interrupted stream'

(
    # Offline bootstrap test with a corrupt archive. Never execute the payload.
    printf 'invalid content\n' > "$tmp/invalid.tar.gz"
    export MAC_SETUP_GUM_ARCHIVE="$tmp/invalid.tar.gz"
    expect_status 1 setup_bootstrap_gum --offline 2>"$tmp/verification"
    grep -q 'checksum mismatch' "$tmp/verification"
    [[ -z "$gum_bin" ]]
)
pass 'refused a corrupt Gum archive'

(
    setup_only git-identity,git-ignore,prompt,python-latest,gh-login
    mkdir -p "$HOME/.config/gh"
    printf 'prior Git settings\n' > "$HOME/.gitconfig"
    printf 'prior prompt\n' > "$HOME/.config/starship.toml"
    export UV_PYTHON_INSTALL_DIR="$tmp/elsewhere"
    setup_resolve
    setup_scan
    [[ $preserved == 5 && $ready == 0 && $need_brew == 0 ]]
    setup_gate() { fail 'approval for preserved files'; }
    setup_requirements() { fail 'unexpected prerequisite install'; }
    setup_run_item() { fail 'unexpected writes'; }
    setup_apply > "$tmp/conflicts"
    [[ $(cat "$HOME/.gitconfig") == 'prior Git settings' ]]
    [[ $(cat "$HOME/.config/starship.toml") == 'prior prompt' ]]
)
pass 'existing Git, prompt, redirected Python and account files left alone'

(
    setup_only code-dir
    setup_resolve
    setup_scan
    [[ $ready == 1 ]]
    mkdir "$HOME/Code"
    setup_requirements() { return 0; }
    setup_run_item() { fail 'stale plan was applied'; }
    setup_apply > "$tmp/race"
    grep -q '1 already present' "$tmp/race"
)
pass 'rechecked for changes between review and install'

(
    export HOME="$tmp/retry"
    scratch="$tmp/download"; mkdir -p "$HOME" "$scratch"
    setup_checkout() {
        mkdir -p "$3"
        cat > "$3/nvm.sh" <<'STUB'
nvm() {
    if [[ $1 == install && ! -f "$scratch/network-ready" ]]; then return 1; fi
    return 0
}
node() { return 0; }
STUB
    }
    expect_status 1 setup_nvm
    [[ ! -e "$HOME/.nvm" && ! -e "$HOME/.zshrc" ]]
    touch "$scratch/network-ready"
    setup_nvm
    [[ -f "$HOME/.nvm/nvm.sh" && -f "$HOME/.zshrc" ]]
    expect_status 11 setup_nvm
)
pass 'failed Node download leaves a clean retry path'

(
    # Drive the actual welcome, checklist and review handlers without a TTY.
    only=''; resume_review=0; group_count=0; item_count=0
    setup_check_item() { if [[ ${kind[$1]} == manual ]]; then return 12; fi; return 0; }
    setup_catalog
    initial=("${picked[@]}")
    ui_start() {
        nav_view=$1; frame=''; vx=0; vy=0
        vw=$nav_width; vh=30; first=5; last=27; foot=29
    }
    ui_show() {
        local view idx
        (( nav_pos < ${#nav_keys[@]} )) || fail "unexpected screen after $trace"
        case "$nav_view" in
            0) view=W ;;
            1)
                view=$b
                [[ $number == "$((page+1))" && $frame == *"$number / $total"* ]] || fail 'wrong page counter'
                for idx in "${visible[@]}"; do
                    [[ -z $only || ${initial[idx]} == 1 ]] || fail "out-of-scope item ${id[idx]}"
                done ;;
            2) view=R ;;
            *) fail "unexpected wizard view $nav_view" ;;
        esac
        if [[ $view != "$previous" ]]; then trace+=" $view"; previous=$view; fi
        key=${nav_keys[nav_pos]}; nav_pos=$((nav_pos+1))
        case "$key" in
            focus-git)
                [[ $frame == *'brew install --formula git'* ]] || fail 'missing focused Git command'
                key=down ;;
            focus-gh)
                [[ $frame == *'brew install --formula gh'* && $frame != *'brew install --formula git'* ]] ||
                    fail 'description did not follow focus'
                key=space ;;
            verify-fold)
                [[ $frame == *'Git  ▸  1/2'* && $frame != *'Global Git ignore file'* ]] ||
                    fail 'fold lost choices or still shows children'
                key=tab ;;
        esac
    }
    navigate() {
        local expected=$1 previous='' trace='' nav_pos=0 nav_view
        local -a nav_keys
        shift; nav_keys=("$@")
        expect_status 0 setup_plan
        [[ $trace == "$expected" && $nav_pos == "${#nav_keys[@]}" ]] || fail "wizard path:$trace"
    }

    nav_width=96
    navigate ' W 0 1 0 1 2 3 4 5 6 R 6 R 1 R' \
        enter focus-git down down focus-gh enter back enter enter enter enter enter enter enter \
        back enter down e enter enter
    [[ ${id[1]} == gh && ${picked[1]} == 0 ]] || fail 'Back lost a selection'

    only=git,git-identity,git-ignore,omz
    setup_only "$only"; initial=("${picked[@]}")
    navigate ' W 0 2 0 2 R 0 R' enter down space tab enter back enter enter e verify-fold enter enter
    [[ $ready == 3 && $selected_count == 3 ]] || fail 'review changed folded selections'
    for ((idx=0; idx<item_count; idx++)); do
        case "${id[idx]}" in
            git-identity) [[ ${plan[idx]} == off ]] || fail 'identity was restored unexpectedly' ;;
            git-ignore|git|omz) [[ ${plan[idx]} == new ]] || fail 'fold lost an item' ;;
        esac
    done

    # The checked CLI is still only implicit until the prompt is cleared.
    only=''; group_count=0; item_count=0
    setup_catalog; initial=("${picked[@]}")
    navigate ' W 0 1 2 3 4 5 6 R' enter enter enter end tab enter enter enter enter enter enter
    [[ ${picked[*]} == "${initial[*]}" ]] || fail 'fold changed default choices'
    setup_check_item() { if [[ ${id[$1]} == prompt ]]; then return 11; fi; return 0; }
    setup_resolve; setup_scan
    for ((idx=0; idx<item_count; idx++)); do
        if [[ ${id[idx]} == starship ]]; then
            [[ ${plan[idx]} == off ]] || fail 'protected prompt would install Starship'
        fi
    done

    # A group may span pages. Implicit tools must not add editable pages.
    nav_width=48
    only=dev,notion,xcode,pref-period
    setup_only "$only"; initial=("${picked[@]}")
    navigate ' W 0 1 3 6 R' enter enter enter enter enter enter
    [[ ${picked[*]} == "${initial[*]}" ]] || fail 'scoped selections changed'
    resume_review=1
    navigate ' R' enter
    resume_review=0
    nav_keys=(back); nav_pos=0
    expect_status 2 setup_plan
)
pass 'seven pages, focus, toggle, back, direct edit, scoped groups, resume and quit'

(
    only=''; resume_review=0; group_count=0; item_count=0
    setup_check_item() { if [[ ${kind[$1]} == manual ]]; then return 12; fi; return 0; }
    setup_catalog
    setup_welcome() { choice=start; }
    setup_category() { choice=next; }
    setup_review() { setup_review_data; review_count=$total; choice=continue; }
    initial=("${picked[@]}")
    expect_status 0 setup_plan
    [[ $review_count == 7 && ${entries[0]} == 'Git, Ask for Git name and email, Global Git ignore file, GitHub CLI, Sign in to GitHub,'* ]]
    [[ ${entries[6]} != *'Show hidden files'* && ${names[7]} == 'Required tools' ]]
    [[ ${entries[7]} == 'Starship CLI, Mac App Store CLI' && ${entries[8]} == 'Apple Command Line Tools, Homebrew' ]]

    setup_check_item() {
        case "${id[$1]}" in
            git) return 10 ;;
            pref-period) return 11 ;;
            home-end) return 12 ;;
            *) return 0 ;;
        esac
    }
    only=git,gh,notion,pref-period,home-end
    setup_only "$only"; initial=("${picked[@]}")
    expect_status 0 setup_plan
    [[ $review_count == 3 && $ready == 2 && ${entries[0]} == 'GitHub CLI' && ${entries[1]} == Notion ]]
    [[ ${entries[2]} == 'Nothing to set up' && -z ${entries[3]:-} && ${names[4]} == 'If missing' ]]
    [[ ${names[5]} == 'Already present' && ${entries[5]} == Git ]]
    [[ ${names[6]} == 'Left unchanged' && ${entries[6]} == 'No double-space period' ]]
    [[ ${names[7]} == Reminders && ${entries[7]} == 'Home and End keys' ]]

    only=git,pref-period,home-end
    setup_only "$only"; initial=("${picked[@]}")
    expect_status 0 setup_plan
    [[ $ready == 0 && $review_count == 2 && -z ${names[2]:-} && -z ${names[3]:-} ]] ||
        fail 'protected or present items requested new tools'
)
pass 'review separates pending work, dependencies, existing items, protected settings and reminders'

(
    # Use the reviewed snapshot even for a child selected without its parent.
    dry=1; group_count=0; item_count=0
    setup_catalog
    only=python-314,git,pref-period,home-end
    setup_only "$only"; initial=("${picked[@]}")
    setup_check_item() {
        case "${id[$1]}" in
            git) return 10 ;;
            pref-period) return 11 ;;
            home-end) return 12 ;;
            *) return 0 ;;
        esac
    }
    setup_resolve; setup_scan
    setup_check_item() { fail 'plan rechecked the Mac'; }
    for cols in 40 80 120; do
        report=$(setup_dry_summary)
        [[ $report == *'Would set up  ·  2'*'Python 3.14'*'Required tools'*'uv'*'If missing'*'Homebrew'* ]]
        [[ $report == *'Already present'*'Git'*'Left unchanged'*'No double-space period'*'Reminders'*'Home and End keys'* ]]
        [[ $report != *'Python 3.15'* && $report != *'Nothing to set up'* ]]
    done
    for ((i=0; i<item_count; i++)); do picked[i]=0; done
    setup_resolve; setup_scan
    report=$(setup_dry_summary)
    [[ $report == *'Nothing selected.'*'No changes made.'* && $report != *'Homebrew'* ]]
)
pass 'dry-run report retains prerequisites, skips, protected items, reminders and empty choices'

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
            cask:orca) expected='brew install --cask stablyai/orca/orca' ;;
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
    # Compare the explanation against the actual cask dispatch, without Homebrew.
    group_count=0; item_count=0
    setup_catalog
    brew_bin="$tmp/editor-brew/bin/brew"
    mkdir -p "${brew_bin%/*}"
    cat > "$brew_bin" <<'BREW'
#!/bin/bash
if [[ $1 == list ]]; then exit 1; fi
printf 'brew %s\n' "$*"
BREW
    chmod +x "$brew_bin"
    legacy_status=0
    setup_check_app() {
        if [[ $1 == Cursor.app ]]; then return "$legacy_status"; fi
        [[ $1 == "$fixture_app" ]] || fail "unexpected bundle $1"
        return "$app_status"
    }
    checked=0
    for ((i=0; i<item_count; i++)); do
        case "${id[i]}" in
            grok-build-app) fixture_app='Grok Build.app'; grok_index=$i ;;
            sublime-text) fixture_app='Sublime Text.app' ;;
            visual-studio-code) fixture_app='Visual Studio Code.app' ;;
            vlc) fixture_app=VLC.app ;;
            openscreen) fixture_app=Openscreen.app ;;
            chatgpt) fixture_app=ChatGPT.app ;;
            orca) fixture_app=Orca.app ;;
            *) continue ;;
        esac
        [[ ${kind[i]} == cask && ${picked[i]} == 1 && ${app[i]} == "$fixture_app" ]] ||
            fail "unexpected cask defaults for ${id[i]}"
        setup_explain "$i"
        app_status=0
        dispatched=$(setup_run_item "$i")
        [[ -n $about && -n $note && $action == "$dispatched" ]] ||
            fail "incorrect install explanation for ${id[i]}"
        app_status=10
        expect_status 10 setup_check_item "$i"
        expect_status 10 setup_brew_package "${id[i]}" cask "$fixture_app"
        checked=$((checked+1))
    done
    [[ $checked == 7 ]] || fail 'missing editor, media or AI cask'
    setup_only cursor
    setup_resolve
    [[ $selected_count == 1 && ${picked[grok_index]} == 1 ]] || fail 'cursor selector alias'
    fixture_app='Grok Build.app'; app_status=0; legacy_status=10
    expect_status 10 setup_check_item "$grok_index"
    expect_status 10 setup_brew_package grok-build-app cask "$fixture_app"

    # The app may be missing while an existing or broken CLI link still needs protection.
    legacy_status=0
    brew_bin="$tmp/link-check/bin/brew"
    mkdir -p "$tmp/link-check/bin"
    for link in cursor grok-build subl code code-tunnel vlc openscreen orca obsidian betterdisplaycli blender; do
        case "$link" in
            cursor|grok-build) cask=grok-build-app; fixture_app='Grok Build.app' ;;
            subl) cask=sublime-text; fixture_app='Sublime Text.app' ;;
            code|code-tunnel) cask=visual-studio-code; fixture_app='Visual Studio Code.app' ;;
            vlc) cask=vlc; fixture_app=VLC.app ;;
            openscreen) cask=openscreen; fixture_app=Openscreen.app ;;
            orca) cask=orca; fixture_app=Orca.app ;;
            obsidian) cask=obsidian; fixture_app=Obsidian.app ;;
            betterdisplaycli) cask=betterdisplay; fixture_app=BetterDisplay.app ;;
            blender) cask=blender; fixture_app=Blender.app ;;
        esac
        expect_status 0 setup_check_package "$cask" cask "$fixture_app"
        ln -s /missing-fixture "$tmp/link-check/bin/$link"
        expect_status 11 setup_check_package "$cask" cask "$fixture_app"
        unlink "$tmp/link-check/bin/$link"
    done
)
pass 'editor defaults, Homebrew commands, standalone apps, legacy Cursor and cask launcher conflicts'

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

(
    group_count=0; item_count=0
    setup_catalog
    setup_check_item() { return 0; }
    for only in git-identity git-ignore; do
        setup_only "$only"; initial=("${picked[@]}")
        setup_resolve; setup_scan
        setup_route; setup_review_data
        [[ $ready == 1 && $need_brew == 0 && $total == 1 && ${entries[0]} != 'Nothing to set up' ]] ||
            fail "$only requires an unrelated Git installation"
    done
)
pass 'Git settings remain independently selectable without Homebrew Git'

(
    HOME="$tmp/identity"; mkdir "$HOME"
    attempt=1
    setup_input() {
        reply=''
        if [[ $attempt == 1 ]]; then reply=discard
        elif [[ $1 == 'Git email '* ]]; then reply=keep; fi
    }
    git() {
        [[ $1 == config && $2 == --file ]] || fail 'unexpected git command'
        if [[ $4 == user.email && $attempt == 1 ]]; then return 1; fi
        printf '%s=%s\n' "$4" "$5" >> "$3"
    }
    expect_status 1 setup_identity
    [[ ! -e "$HOME/.gitconfig" ]]
    attempt=2
    setup_identity
    [[ $(cat "$HOME/.gitconfig") == user.email=keep ]] || fail 'reused a skipped field'
)
pass 'retrying Git identity discards answers from a failed attempt'

(
    unset NONINTERACTIVE HOMEBREW_NO_SUDO SUDO_ASKPASS
    export INTERACTIVE=1 CI=1
    log="$tmp/bootstrap-log"
    setup_brew_sudo() {
        echo "$*" >> "$log"
        case "$*" in
            '-n -v') [[ $auth == cached ]] ;;
            -v) [[ $auth != cancelled ]] ;;
            -k) return 0 ;;
            *) exit 90 ;;
        esac
    }
    cat > "$tmp/bootstrap" <<'BOOTSTRAP'
[[ $NONINTERACTIVE == 1 && -z $INTERACTIVE && -z $CI ]] || exit 91
echo install >> "$0-log"
exit "$result"
BOOTSTRAP
    export result=0
    auth=fresh
    setup_run_brew_installer "$tmp/bootstrap"
    [[ $(cat "$log") == $'-n -v\n-v\ninstall\n-k' ]]
    [[ -z ${NONINTERACTIVE+x} && $INTERACTIVE == 1 && $CI == 1 ]]
    : > "$log"; auth=cached
    setup_run_brew_installer "$tmp/bootstrap"
    [[ $(cat "$log") == $'-n -v\ninstall' ]]
    : > "$log"; auth=cancelled
    expect_status 1 setup_run_brew_installer "$tmp/bootstrap"
    [[ $(cat "$log") == $'-n -v\n-v' ]]
    : > "$log"; auth=fresh; result=73
    expect_status 73 setup_run_brew_installer "$tmp/bootstrap"
    [[ $(cat "$log") == $'-n -v\n-v\ninstall\n-k' ]]
)
pass 'unattended Homebrew bootstrap, cancelled authentication and sudo cleanup'

(
    HOME="$tmp/brew-home"; mkdir "$HOME"
    need_brew=1; need_clt=0
    brew_bin="$tmp/partial/bin/brew"
    setup_fetch_brew() { fail 'attempted to replace a Homebrew installation'; }
    mkdir -p "$tmp/partial/bin"
    expect_status 1 setup_requirements 2>/dev/null
    printf '#!/bin/sh\nexit 1\n' > "$brew_bin"; chmod +x "$brew_bin"
    expect_status 1 setup_requirements
    [[ ! -e "$HOME/.zprofile" ]] || fail 'added shell hooks for a broken brew'
    printf '#!/bin/sh\nexit 0\n' > "$brew_bin"
    ln -s "$tmp/partial" "$tmp/alias"
    brew_bin="$tmp/alias/bin/brew"
    expect_status 1 setup_requirements 2>/dev/null
    brew_bin="$tmp/fresh/bin/brew"
    setup_fetch_brew() { mkdir -p "$tmp/fresh/bin"; cp "$tmp/partial/bin/brew" "$brew_bin"; }
    setup_requirements
    grep -q 'brew shellenv' "$HOME/.zprofile"
)
pass 'protect partial Homebrew installations and verify brew before creating shell hooks'

(
    setup_only git-identity
    setup_check_item() { return 0; }
    setup_resolve; setup_scan
    setup_requirements() { choice=stop; return 1; }
    setup_recover() { fail 'stop prompted for a retry'; }
    setup_run_item() { fail 'ran an item after stop'; }
    expect_status 1 setup_apply > "$tmp/stop"
    grep -q -- '--only git-identity' "$tmp/stop"
)
pass 'stopping during prerequisites goes directly to the remaining work'

(
    setup_only xcode
    setup_gate() { fail 'approval for a reminder'; }
    setup_check_package() { [[ $1 == mas ]] || fail 'unexpected dependency'; }
    setup_check_app() { return "$app_status"; }
    sw_vers() { printf '%s\n' "$os"; }
    app_status=0
    for os in 15.7 26.5.1 unknown; do
        setup_resolve; setup_scan
        [[ $manual == 1 && $ready == 0 && $need_brew == 0 && $need_clt == 0 ]]
        dry=1; setup_preview > "$tmp/xcode-plan"
        grep -q 'requires macOS 26.6' "$tmp/xcode-plan"
        setup_apply > "$tmp/xcode-reminder"
        grep -q 'developer.apple.com/download' "$tmp/xcode-reminder"
    done
    for os in 26.6 26.6.1 26.10 27.0; do
        setup_resolve; setup_scan
        [[ $manual == 0 && $ready == 2 && $need_brew == 1 ]]
    done
    app_status=10; os=15.7
    setup_resolve; setup_scan
    [[ $manual == 0 && $present == 1 && $need_brew == 0 ]]
)
pass 'offer compatible Xcode releases without pulling in mas on older macOS'

(
    # An isolated app inventory, including an uninstalled selection, a
    # protected app and an invalid file name. No user Dock reads or writes.
    group_count=0; item_count=0; dock_restore=''
    setup_group media Media
    setup_item sound cask 1 'Sound' 'Sound.app'
    setup_item blocked cask 1 'Blocked' 'Blocked.app'
    setup_item other cask 0 'Other' 'Other.app'
    setup_preferences_catalog
    dock_dirs=("$tmp/Picker Apps")
    for name in 'Pin One' 'Pin Two' $'Bad\nTitle' $'\033[2J' 'Finder'; do
        p="${dock_dirs[0]}/$name.app/Contents"
        mkdir -p "$p/MacOS"; touch "$p/Info.plist" "$p/MacOS/app"; chmod +x "$p/MacOS/app"
    done
    dock_defaults=('Pin One' 'Pin Two' 'Missing'); dock_apps=("${dock_defaults[@]}")
    setup_check_item() { if [[ ${id[$1]} == blocked ]]; then return 11; fi; return 0; }
    [[ $(setup_dock_names | LC_ALL=C sort -u) == $'Blocked\nMissing\nOther\nPin One\nPin Two\nSound' ]]
    ui_start() { frame=''; vx=0; vy=0; vw=76; vh=24; first=5; last=20; foot=23; }
    ui_show() {
        (( step < ${#presses[@]} )) || fail 'unexpected Dock screen'
        key=${presses[step]}; step=$((step+1))
        case "$key" in
            check-picker)
                [[ "$count" == 2 && "$frame" == *Sound* && "$frame" == *Selected* &&
                   "$frame" == *'Pin One'* ]] || fail 'wrong Dock candidates'
                key=s ;;
            check-empty) [[ "$frame" == *'No matching'* ]] || fail 'non-literal Dock search'; key=$'\177' ;;
            check-missing) [[ "$frame" == *'Add or replace'* ]] || fail 'accepted all missing pins'; key=0 ;;
        esac
    }
    edit() {
        local step=0
        local -a presses
        presses=("$@")
        ui_dock_editor || fail 'unexpected Dock cancel'
        [[ "$step" == "${#presses[@]}" ]] || fail 'Dock editor exited early'
    }
    edit right d home d enter check-missing enter
    [[ "${dock_apps[*]}" == "${dock_defaults[*]}" ]]
    edit d a check-picker '*' check-empty o u n d enter left enter
    [[ "${dock_apps[*]}" == 'Sound Pin Two Missing' ]]
    plan[0]=new
    setup_dock_target check
    [[ "$dock_text" == 'Sound → Pin Two → Applications (grid)' ]]
    setup_dock_target apply
    [[ "$dock_text" == 'Pin Two → Applications (grid)' ]]
    dock_apps=('Sound' 'Missing')
    expect_status 11 setup_dock_target apply
)
pass 'Dock editor inventory, literal filtering, missing pins, reset and final bundle checks'

(
    # Use a temporary preferences domain for the native macOS round trip.
    HOME="$tmp/dock home"; mkdir "$HOME"
    scratch="$tmp/dock-stage"; mkdir "$scratch"
    local_prefs="$tmp/fixture-dock"
    setup_dock_native() {
        [[ "$local_prefs" == "$tmp/fixture-dock" && "$tmp" == /* ]] || exit 97
        setup_dock_js | /usr/bin/osascript -l JavaScript - "$local_prefs" "$@"
    }
    restarted=0; deferred=0; todo=()
    setup_restart_dock() { restarted=$((restarted+1)); }
    setup_input() { reply=$answer; }
    group_count=0; item_count=0
    setup_catalog
    [[ "${dock_apps[*]}" == 'Apps Mimestream Google Chrome Photos ChatGPT Rex Spotify Obsidian' ]]
    for ((i=0; i<item_count; i++)); do
        if [[ ${id[i]} == dock ]]; then
            [[ ${picked[i]} == 0 && ${phase[group[i]]} == 4 ]] || fail 'Dock replacement must be opt-in and run last'
        fi
    done
    setup_only dock; setup_resolve
    expect_status 11 setup_check_dock
    cat > "$local_prefs.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>persistent-apps</key><array>
<dict><key>tile-type</key><string>spacer-tile</string><key>tile-data</key><dict><key>book</key><data>AQID</data></dict></dict>
</array>
<key>persistent-others</key><array/>
<key>keep-this</key><string>preserved</string>
</dict></plist>
PLIST
    dock_apps=(Photos 'Fixture Player' 'Missing Fixture')
    fixture="$HOME/Applications/Fixture Player.app/Contents"
    mkdir -p "$fixture/MacOS"; touch "$fixture/Info.plist" "$fixture/MacOS/player"
    chmod +x "$fixture/MacOS/player"
    setup_scan
    [[ $ready == 1 && $need_brew == 0 && $need_clt == 0 ]]
    [[ "$dock_summary" == 'Photos → Fixture Player → Applications (grid)' ]]
    cp "$local_prefs.plist" "$tmp/unchanged"
    answer=''
    setup_task dock > "$tmp/decline"
    [[ $deferred == 1 && $restarted == 0 && ! -e "$HOME/.config" ]]
    cmp "$local_prefs.plist" "$tmp/unchanged"
    answer=dock; deferred=0; todo=()
    setup_task dock > "$tmp/applied"
    [[ $restarted == 1 && $deferred == 0 ]]
    expect_status 10 setup_check_dock
    expect_status 10 setup_task dock
    [[ $restarted == 1 ]]
    plist_value() { /usr/bin/plutil -extract "$1" raw "$local_prefs.plist"; }
    [[ $(plist_value persistent-apps.0.tile-data.file-data._CFURLString) == 'file:///System/Applications/Photos.app/' ]]
    [[ $(plist_value persistent-apps.1.tile-data.file-data._CFURLString) == *'Fixture%20Player.app/' ]]
    [[ $(plist_value persistent-others.0.tile-data.file-data._CFURLString) == 'file:///Applications/' ]]
    [[ $(plist_value persistent-others.0.tile-data.arrangement) == 1 ]]
    [[ $(plist_value persistent-others.0.tile-data.displayas) == 1 ]]
    [[ $(plist_value persistent-others.0.tile-data.showas) == 2 ]]
    [[ $(plist_value keep-this) == preserved ]]
    dock_restore=${todo[0]##* }
    [[ $dock_restore =~ ^dock\.[a-zA-Z0-9]{8}$ ]]
    saved="$HOME/.config/mac-setup/dock-backups/$dock_restore/pins.plist"
    [[ $(stat -f %Lp "$saved") == 600 && $(/usr/bin/plutil -extract persistent-apps.0.tile-data.book raw "$saved") == AQID ]]
    expect_status 2 setup_main --restore-dock ../bad --dry-run 2>/dev/null
    setup_main --restore-dock "$dock_restore" --dry-run > "$tmp/restore-preview"
    grep -q "Restore apps and stacks from $dock_restore" "$tmp/restore-preview"
    (
        setup_requirements() { choice=stop; return 1; }
        setup_scan
        expect_status 1 setup_apply > "$tmp/paused-restore"
        grep -q -- "rerun with --restore-dock $dock_restore" "$tmp/paused-restore"
        if grep -q -- '--only dock' "$tmp/paused-restore"; then fail 'lost restore ID'; fi
    )
    setup_task dock > "$tmp/restored"
    [[ $restarted == 2 && $(plist_value persistent-apps.0.tile-type) == spacer-tile && $(plist_value keep-this) == preserved ]]
    [[ $(plist_value persistent-apps.0.tile-data.book) == AQID ]]
    dock_restore=''
    # A different bundle with the same name must not slip past confirmation.
    (
        dock_dirs=("$tmp/priority" "${dock_dirs[@]}")
        setup_input() {
            mkdir -p "${dock_dirs[0]}/Fixture Player.app"
            cp -R "$fixture" "${dock_dirs[0]}/Fixture Player.app/"
            reply=dock
        }
        expect_status 11 setup_task dock > "$tmp/changed-bundle"
        [[ $restarted == 2 && $(plist_value persistent-apps.0.tile-type) == spacer-tile ]]
    )
    # Pin changes between the prompt and approval must cancel the write.
    setup_input() {
        defaults write "$local_prefs" persistent-apps -array
        reply=dock
    }
    expect_status 11 setup_task dock > "$tmp/race"
    [[ $restarted == 2 && $(plist_value persistent-apps) == 0 ]]
    defaults write "$local_prefs" contents-immutable -bool true
    expect_status 11 setup_check_dock
)
pass 'Dock opt-in, order, stack options, missing apps, backup, undo, concurrent edits and locked settings'

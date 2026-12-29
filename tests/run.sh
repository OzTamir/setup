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

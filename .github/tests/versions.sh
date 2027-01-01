#!/bin/bash
# Tests the versions swizzin looks up instead of pinning: Python (pyenv), Node.js LTS, kepubify, mktorrent, unrar
# and ltConfig, against the real sources. Needs root (pyenv goes to /opt/pyenv, as swizzin installs it)
set -uo pipefail

repo=$(cd "$(dirname "$0")/../.." && pwd)
fails=0
pass() { echo "PASS: $*"; }
fail() {
    echo "FAIL: $*"
    fails=$((fails + 1))
}
check() { # check <description> <command...>
    local d=$1
    shift
    if "$@"; then pass "$d"; else fail "$d"; fi
}

export log=/tmp/swizzin-ci-versions.log
echo_error() { echo "ERR: $*" >&2; }
echo_warn() { echo "WARN: $*" >&2; }
echo_info() { :; }
echo_log_only() { :; }
echo_progress_start() { :; }
echo_progress_done() { :; }

echo "== Python (pyenv)"
[[ -x /opt/pyenv/bin/pyenv ]] || git clone -q --depth 1 https://github.com/pyenv/pyenv.git /opt/pyenv
#shellcheck source=sources/functions/pyenv
. "$repo/sources/functions/pyenv"
newest_311=$(/opt/pyenv/bin/pyenv install --list | grep -E '^\s*3\.11\.[0-9]+\s*$' | tr -d ' ' | sort -V | tail -n1)
check "3.11 resolves to pyenv's newest 3.11 release ($newest_311)" test "$(pyenv_resolve_version 3.11)" == "$newest_311"
check "3.8 resolves to 3.8.20, the last 3.8 release" test "$(pyenv_resolve_version 3.8)" == 3.8.20
check "an exact version is kept" test "$(pyenv_resolve_version 3.11.3)" == 3.11.3
check "no dev or pre-releases" eval "[[ \$(pyenv_resolve_version 3.12) =~ ^3\\.12\\.[0-9]+$ ]]"
(pyenv_resolve_version 2.9) >/dev/null 2>&1
check "a minor version pyenv doesn't have is refused" test $? -ne 0
(pyenv_create_venv 2.9 /tmp/ci-venv) >/dev/null 2>&1
check "pyenv_create_venv stops when the version can't be resolved" test $? -ne 0

echo "== Node.js"
#shellcheck source=sources/functions/npm
. "$repo/sources/functions/npm"
lts=$(node_lts_major)
newest_lts=$(curl -fsSL https://nodejs.org/dist/index.json | jq -r '[.[] | select(.lts != false)][0].version' | grep -oP '^v\K[0-9]+')
check "the LTS major is a number ($lts)" eval "[[ '$lts' =~ ^[0-9]+$ ]]"
check "it is the newest LTS, or the one before if NodeSource lacks it ($newest_lts)" eval "((lts == newest_lts || lts == newest_lts - 2))"
check "NodeSource has a repository for it" curl -fsSL -o /dev/null "https://deb.nodesource.com/node_${lts}.x/dists/nodistro/Release"
(
    curl() {
        if [[ $* == *"node_${newest_lts}.x"* ]]; then return 22; fi
        command curl "$@"
    }
    check "without NodeSource's newest, the LTS before it is used" test "$(node_lts_major)" == "$((newest_lts - 2))"
)

echo "== kepubify"
for asset in kepubify-linux-64bit kepubify-linux-arm64 kepubify-linux-arm kepubify-linux-32bit; do
    check "the latest release has $asset" curl -fsSL -o /dev/null -r 0-0 "https://github.com/pgaskin/kepubify/releases/latest/download/${asset}"
done

echo "== mktorrent"
tag=$(git ls-remote -t --refs https://github.com/Rudde/mktorrent.git | grep -oP 'refs/tags/\Kv[0-9.]+$' | sort -V | tail -n1)
check "a release tag is found ($tag)" test -n "$tag"
check "its source archive downloads" curl -fsSL -o /dev/null "https://github.com/Rudde/mktorrent/archive/refs/tags/${tag}.zip"

echo "== unrar"
unrarsrc=$(curl -fsSL https://www.rarlab.com/rar_add.htm | grep -oP 'unrarsrc-[0-9.]+\.tar\.gz' | sort -uV | tail -n1)
check "rarlab lists a source release ($unrarsrc)" test -n "$unrarsrc"
check "it downloads" curl -fsSL -o /dev/null "https://www.rarlab.com/rar/${unrarsrc}"

echo "== ltConfig"
ltcver=$(git ls-remote -t --refs https://github.com/ratanakvlun/deluge-ltconfig.git | grep -oP 'refs/tags/v\K2\.[0-9.]+$' | sort -V | tail -n1)
check "a 2.x release is found ($ltcver)" test -n "$ltcver"
check "its plugin downloads" curl -fsSL -o /dev/null "https://github.com/ratanakvlun/deluge-ltconfig/releases/download/v${ltcver}/ltConfig-${ltcver}.egg"

echo
if ((fails)); then
    echo "$fails test(s) failed"
    exit 1
fi
echo "All tests passed"

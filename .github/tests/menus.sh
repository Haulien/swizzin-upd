#!/bin/bash
# Tests the Deluge and Transmission install menus with a fake whiptail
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

export log=/tmp/swizzin-ci-menus.log
echo_error() { echo "ERR: $*"; }
echo_progress_start() { :; }
echo_log_only() { :; }
_os_codename() { echo bookworm; }

#shellcheck source=sources/functions/apt
. "$repo/sources/functions/apt"
get_candidate_version() { echo 2.0.3; }
#shellcheck source=sources/functions/deluge
. "$repo/sources/functions/deluge"
#shellcheck source=sources/functions/transmission
. "$repo/sources/functions/transmission"

# pick <function> <variable> <answer|cancel>: prints what the menu sets the variable to; fails if it stops
pick() {
    (
        answer=$3
        whiptail() {
            printf '%s\n' "$@" >/tmp/menu-shown
            [[ $answer == cancel ]] && return 1
            echo "$answer" >&2
        }
        lsb_release() { echo Ubuntu; }
        export -f lsb_release
        printf -v "$2" %s ""
        "$1" 2>/dev/null >/dev/null
        echo "${!2}"
    )
}

echo "== Repo placement"
place() { # place <repo version> <entry versions...>: prints the menu's tags after placing Repo
    local repo=$1 v items=() versions=()
    shift
    for v in "$@"; do
        items+=("$v" "")
        versions+=("$v")
    done
    menu_insert_repo items versions "$repo"
    for ((v = 0; v < ${#items[@]}; v += 2)); do printf '%s ' "${items[$v]}"; done
}
check "between older and newer releases" test "$(place 4.5.2 4.6.7 4.5.5 4.4.5)" == "4.6.7 4.5.5 Repo 4.4.5 "
check "an equal release goes above Repo" test "$(place 4.5.5 4.6.7 4.5.5 4.4.5)" == "4.6.7 4.5.5 Repo 4.4.5 "
check "newer than everything: first" test "$(place 6.0.1 5.3.2 4.3.9)" == "Repo 5.3.2 4.3.9 "
check "older than everything: last" test "$(place 4.1.2 5.3.2 4.3.9)" == "5.3.2 4.3.9 Repo "
check "no repo package: last" test "$(place '' 5.3.2 4.3.9)" == "5.3.2 4.3.9 Repo "
check "epoch and Debian revision ignored" test "$(place 1:0.9.8-1+b2 0.16.33 0.9.8)" == "0.16.33 0.9.8 Repo "
check "series compared with the repo's series" test "$(place 2.0.3 2.2 2.1 2.0)" == "2.2 2.1 2.0 Repo "

echo "== Deluge"
check "Deluge 2.2 sets 2.2.x" test "$(pick whiptail_deluge DELUGE_VERSION 'Deluge 2.2')" == 2.2.x
check "Repo sets repo" test "$(pick whiptail_deluge DELUGE_VERSION Repo)" == repo
check "the menu offers no Deluge 1.x" eval "! grep -q 'Deluge 1' /tmp/menu-shown"
order() { grep -xE "$1" /tmp/menu-shown | tr '\n' ' ' | sed 's/ $//'; }
pick whiptail_deluge DELUGE_VERSION Repo >/dev/null
check "Repo 2.0.3 sits after Deluge 2.0" test "$(order 'Deluge 2\..|Repo')" == "Deluge 2.2 Deluge 2.1 Deluge 2.0 Repo"
cp /tmp/menu-shown /tmp/menu-shown-deluge
check "the menu has Cancel (no --nocancel)" eval "! grep -qx -- --nocancel /tmp/menu-shown"
pick whiptail_deluge DELUGE_VERSION cancel >/dev/null
check "Cancel stops" test $? -ne 0
pick whiptail_deluge DELUGE_VERSION 'Deluge 9.9' >/dev/null
check "an unknown answer stops" test $? -ne 0
newest_deluge=$(deluge_series | head -n 1)
check "DELUGE_VERSION=latest builds the newest release (${newest_deluge#* })" test "$(
    DELUGE_VERSION=latest LIBTORRENT_VERSION= deluge_version_info >/dev/null 2>&1
    echo "${deluge_git_branch:-}"
)" == "deluge-${newest_deluge#* }"
(DELUGE_VERSION=1.3-stable LIBTORRENT_VERSION= deluge_version_info) >/dev/null 2>&1
check "DELUGE_VERSION=1.3-stable is refused" test $? -ne 0
check "DELUGE_VERSION=2.1.x builds deluge-2.1.1" test "$(
    DELUGE_VERSION=2.1.x LIBTORRENT_VERSION= deluge_version_info >/dev/null 2>&1
    echo "${deluge_git_branch:-}"
)" == deluge-2.1.1
check "DELUGE_VERSION=2.0.x builds its newest release, deluge-2.0.5" test "$(
    DELUGE_VERSION=2.0.x LIBTORRENT_VERSION= deluge_version_info >/dev/null 2>&1
    echo "${deluge_git_branch:-}"
)" == deluge-2.0.5
(DELUGE_VERSION=2.9.x LIBTORRENT_VERSION= deluge_version_info) >/dev/null 2>&1
check "a series with no release is refused" test $? -ne 0
check "the menu lists the series Deluge has released" eval "grep -qx 'Deluge 2.2' /tmp/menu-shown-deluge && grep -qx '(2.2.0)' /tmp/menu-shown-deluge"

echo "== Transmission (Ubuntu)"
check "PPA sets PPA" test "$(pick whiptail_transmission_source TRANSMISSION_SOURCE PPA)" == PPA
check "the menu has Cancel (no --nocancel)" eval "! grep -qx -- --nocancel /tmp/menu-shown"
pick whiptail_transmission_source TRANSMISSION_SOURCE cancel >/dev/null
check "Cancel stops" test $? -ne 0

echo
if ((fails)); then
    echo "$fails test(s) failed"
    exit 1
fi
echo "All tests passed"

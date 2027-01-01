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
get_candidate_version() { echo 2.0.3; }
_os_codename() { echo bookworm; }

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

echo "== Deluge"
check "Deluge 2.2 sets 2.2.x" test "$(pick whiptail_deluge DELUGE_VERSION 'Deluge 2.2')" == 2.2.x
check "Repo sets repo" test "$(pick whiptail_deluge DELUGE_VERSION Repo)" == repo
check "the menu offers no Deluge 1.x" eval "! grep -q 'Deluge 1' /tmp/menu-shown"
check "the menu has Cancel (no --nocancel)" eval "! grep -qx -- --nocancel /tmp/menu-shown"
pick whiptail_deluge DELUGE_VERSION cancel >/dev/null
check "Cancel stops" test $? -ne 0
pick whiptail_deluge DELUGE_VERSION 'Deluge 9.9' >/dev/null
check "an unknown answer stops" test $? -ne 0
(DELUGE_VERSION=1.3-stable LIBTORRENT_VERSION= deluge_version_info) >/dev/null 2>&1
check "DELUGE_VERSION=1.3-stable is refused" test $? -ne 0
(DELUGE_VERSION=2.1.x LIBTORRENT_VERSION= deluge_version_info) >/dev/null 2>&1
check "DELUGE_VERSION=2.1.x is accepted" test $? -eq 0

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

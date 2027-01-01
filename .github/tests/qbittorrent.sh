#!/bin/bash
# Tests qBittorrent's version list from GitHub and the build requirements read from each release's source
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

export log=/tmp/swizzin-ci-qbittorrent.log
echo_error() { echo "ERR: $*"; }
echo_warn() { echo "WARN: $*"; }
echo_info() { echo "INFO: $*"; }
echo_log_only() { :; }

#shellcheck source=sources/functions/apt
. "$repo/sources/functions/apt"
#shellcheck source=sources/functions/qbittorrent
. "$repo/sources/functions/qbittorrent"

echo "== Releases and series"
releases=$(qbittorrent_releases)
check "GitHub lists qBittorrent releases" test -n "$releases"
check "releases include 4.6.7 and 5.3.2" eval "grep -qx 4.6.7 <<< \"\$releases\" && grep -qx 5.3.2 <<< \"\$releases\""
check "releases are newest first" test "$(head -n1 <<<"$releases")" == "$(sort -V <<<"$releases" | tail -n1)"
check "no betas or release candidates" eval "! grep -qiE 'beta|rc' <<< \"\$releases\""

series=$(qbittorrent_series "$releases" 4.3)
newest=$(head -n1 <<<"$releases")
check "newest series comes first with its newest release" test "$(head -n1 <<<"$series")" == "${newest%.*} $newest"
check "series 5.2 offers 5.2.4" grep -qx '5.2 5.2.4' <<<"$series"
check "series from 4.3 include 4.3 but not 4.2" eval "grep -q '^4\.3 ' <<< \"\$series\" && ! grep -q '^4\.2 ' <<< \"\$series\""
old_systems=$(qbittorrent_series "$releases" 4.1 4.6)
check "series 4.1 to 4.6 stop at 4.6" test "$(head -n1 <<<"$old_systems" | cut -d' ' -f1)" == 4.6
check "series 4.1 to 4.6 start at 4.1 (the helper itself has no floor)" test "$(tail -n1 <<<"$old_systems" | cut -d' ' -f1)" == 4.1

echo "== Requirements read from the source"
# expect <version> <qt6> <libtorrent 1.2> <libtorrent 2.0> <c++ standard>, from each release's CMake files
expect() {
    if qbittorrent_read_requirements "$1" &&
        [[ "$qbt_min_qt6 $qbt_min_libtorrent1 $qbt_min_libtorrent2 $qbt_cxx_standard" == "$2 $3 $4 $5" ]]; then
        pass "$1 needs Qt $2, libtorrent $3 / $4, C++$5"
    else
        fail "$1 needs Qt $2, libtorrent $3 / $4, C++$5 (read: ${qbt_min_qt6:-?} ${qbt_min_libtorrent1:-?} ${qbt_min_libtorrent2:-?} ${qbt_cxx_standard:-?})"
    fi
}
expect 4.4.5 6.2 1.2.14 2.0.4 17
expect 4.6.7 6.2 1.2.19 2.0.9 17
expect 5.0.5 6.5.0 1.2.19 2.0.10 20
expect 5.2.4 6.6.0 1.2.19 2.0.10 20
expect 5.3.2 6.6.0 1.2.19 2.0.10 20
while read -r s latest; do
    check "requirements of $latest ($s series) can be read" qbittorrent_read_requirements "$latest"
done < <(qbittorrent_series "$releases" 4.4)

echo "== Build settings"
settings() { # settings <QBITTORRENT_VERSION> [LIBTORRENT_VERSION]: prints what qbittorrent_version_info sets
    (
        QBITTORRENT_VERSION=$1 LIBTORRENT_VERSION=${2:-}
        qbittorrent_version_info >/dev/null
        echo "$QBITTORRENT_VERSION $build_type $libtorrent_branch $libtorrent_minimum_version ${qt_minimum_version:-} $stdcver"
    )
}
check "5.3.2 builds with CMake, RC_1_2, Qt 6.6.0, C++20" test "$(settings 5.3.2)" == "5.3.2 cmake RC_1_2 1.2.19 6.6.0 c++20"
check "5.3.2 with RC_2_0 needs libtorrent 2.0.10" test "$(settings 5.3.2 RC_2_0)" == "5.3.2 cmake RC_2_0 2.0.10 6.6.0 c++20"
check "4.6.7 keeps swizzin's Qt 6.4 floor" test "$(settings 4.6.7)" == "4.6.7 cmake RC_1_2 1.2.19 6.4 c++17"
check "5.1.4 keeps swizzin's libtorrent 1.2.20 floor" test "$(settings 5.1.4)" == "5.1.4 cmake RC_1_2 1.2.20 6.5.0 c++20"
check "4.3.2 still builds with autotools" test "$(settings 4.3.2 | cut -d' ' -f2,3)" == "autotools RC_1_2"
check "4.3.2 needs libtorrent 1.2.12 (certificate validation)" test "$(settings 4.3.2 | cut -d' ' -f4)" == 1.2.12
check "4.3.9 needs libtorrent 1.2.12 (certificate validation)" test "$(settings 4.3.9 | cut -d' ' -f4)" == 1.2.12
check "4.4.5 keeps its own libtorrent 1.2.14" test "$(settings 4.4.5 | cut -d' ' -f4)" == 1.2.14
check "series 5.2 means its newest release" test "$(settings 5.2 | cut -d' ' -f1)" == 5.2.4
check "latest means the newest release" test "$(settings latest | cut -d' ' -f1)" == "$newest"
for v in 4.2.5 4.1.9.1 4.0.3; do
    (QBITTORRENT_VERSION=$v qbittorrent_version_info) >/dev/null 2>&1
    check "$v is refused" test $? -ne 0
done
(QBITTORRENT_VERSION=5.3.2 LIBTORRENT_VERSION=RC_9_9 qbittorrent_version_info) >/dev/null 2>&1
check "an unknown libtorrent branch is refused" test $? -ne 0

echo "== Menu"
# A fake whiptail: the menu answers MENU, the input box INPUT; MENU_SHOWN keeps the menu's entries
menu() { # menu <codename> <menu answer> [input answer]: prints the QBITTORRENT_VERSION the menu sets
    (
        codename=$1
        _os_codename() { echo "$codename"; }
        get_candidate_version() { echo 4.5.2; }
        whiptail() {
            if [[ " $* " == *" --menu "* ]]; then
                printf '%s\n' "$@" >/tmp/menu-shown
                echo "$MENU" >&2
            else
                echo "$INPUT" >&2
            fi
        }
        MENU=$2 INPUT=${3:-} QBITTORRENT_VERSION=''
        whiptail_qbittorrent 2>/dev/null
        echo "$QBITTORRENT_VERSION"
    )
}
check "bookworm: picking 5.2 sets 5.2.4" test "$(menu bookworm 5.2)" == 5.2.4
check "bookworm: the menu offers the newest series" grep -qx "${newest%.*}" /tmp/menu-shown
check "bookworm: the menu doesn't offer 4.2" eval "! grep -qx 4.2 /tmp/menu-shown"
check "bookworm: Repo 4.5.2 sits right after 4.5 (4.5.5)" test "$(grep -xE '4\.[0-9]|Repo' /tmp/menu-shown | tr '\n' ' ')" == "4.6 4.5 Repo 4.4 4.3 "
check "bookworm: Other is last" test "$(grep -xE '[0-9]+\.[0-9]+|Repo|Other' /tmp/menu-shown | tail -n1)" == Other
check "bookworm: Other with 5.1.2 sets 5.1.2" test "$(menu bookworm Other 5.1.2)" == 5.1.2
menu bookworm Other 5.9.99 >/dev/null
check "bookworm: Other with a made-up version is refused" test $? -ne 0
check "bookworm: Repo sets repo" test "$(menu bookworm Repo)" == repo
menu jammy Repo >/dev/null
check "jammy: the menu stops at 4.6" eval "grep -qx 4.6 /tmp/menu-shown && ! grep -qx 5.0 /tmp/menu-shown"
check "jammy: the menu starts at 4.3" eval "grep -qx 4.3 /tmp/menu-shown && ! grep -qx 4.2 /tmp/menu-shown"
menu jammy Other 4.2.5 >/dev/null
check "Other with 4.2.5 is refused" test $? -ne 0
(
    _os_codename() { echo bookworm; }
    get_candidate_version() { echo 4.5.2; }
    whiptail() { return 1; }
    QBITTORRENT_VERSION=''
    whiptail_qbittorrent >/dev/null 2>&1
)
check "Cancel stops" test $? -ne 0

echo
if ((fails)); then
    echo "$fails test(s) failed"
    exit 1
fi
echo "All tests passed"

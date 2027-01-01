#!/bin/bash
# Tests for the rTorrent version handling, the .rtorrent.rc conversion and the ruTorrent upgrade.
# Runs as root on a throwaway machine (the CI runner): it writes to /home/ci-swizzin and /tmp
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

export log=/tmp/swizzin-ci.log
echo_error() { echo "ERR: $*"; }
echo_warn() { echo "WARN: $*"; }
echo_info() { echo "INFO: $*"; }
echo_progress_start() { echo "... $*"; }
echo_progress_done() { echo "done: $*"; }
export -f echo_error echo_warn echo_info echo_progress_start echo_progress_done

#shellcheck source=sources/functions/apt
. "$repo/sources/functions/apt"
#shellcheck source=sources/functions/rtorrent
. "$repo/sources/functions/rtorrent"

echo "== Version detection"
check "0.16.29 is modern" _rtorrent_is_modern 0.16.29
check "0.15.5 is modern" _rtorrent_is_modern 0.15.5
check "0.10.0 is not modern" eval '! _rtorrent_is_modern 0.10.0'
check "0.9.8 is not modern" eval '! _rtorrent_is_modern 0.9.8'
check "junk is not modern" eval '! _rtorrent_is_modern junk'

versions=$(_rtorrent_github_versions)
check "GitHub lists rTorrent versions" test -n "$versions"
check "GitHub lists 0.16.29" grep -qx 0.16.29 <<<"$versions"
check "GitHub list is newest first" test "$(head -n1 <<<"$versions")" == "$(sort -V <<<"$versions" | tail -n1)"

(set_rtorrent_version 0.16.29 && [[ $rtorrentver == 0.16.29 && $libtorrentver == 0.16.29 ]]) >/dev/null
check "set_rtorrent_version 0.16.29" test $? -eq 0
(set_rtorrent_version v0.16.29 && [[ $rtorrentver == 0.16.29 ]]) >/dev/null
check "set_rtorrent_version accepts a v prefix" test $? -eq 0
(set_rtorrent_version 0.9.8 && [[ $rtorrentver == 0.9.8 && $libtorrentver == 0.13.8 ]]) >/dev/null
check "set_rtorrent_version 0.9.8 keeps its old libtorrent" test $? -eq 0
(set_rtorrent_version latest && [[ $rtorrentver == "$(_rtorrent_github_versions | head -n 1)" ]]) >/dev/null
check "set_rtorrent_version latest means the newest release" test $? -eq 0
(set_rtorrent_version 0.15.5 && [[ $rtorrentver == 0.15.5 && $libtorrentver == 0.15.5 ]]) >/dev/null
check "set_rtorrent_version 0.15.5 (typed under Other)" test $? -eq 0
(set_rtorrent_version 0.10.0 && [[ $rtorrentver == 0.10.0 && $libtorrentver == 0.14.0 ]]) >/dev/null
check "set_rtorrent_version 0.10.0 (typed under Other)" test $? -eq 0
(set_rtorrent_version 0.9.7) >/dev/null 2>&1
check "set_rtorrent_version refuses 0.9.7 (removed)" test $? -ne 0
(set_rtorrent_version 0.9.6) >/dev/null 2>&1
check "set_rtorrent_version refuses 0.9.6 (removed)" test $? -ne 0
(set_rtorrent_version 0.16.999) >/dev/null 2>&1
check "set_rtorrent_version rejects an untagged version" test $? -ne 0
(set_rtorrent_version junk) >/dev/null 2>&1
check "set_rtorrent_version rejects junk" test $? -ne 0

echo "== Menu"
rt_menu() { # rt_menu <menu answer> [input answer] [cancel]: prints the rtorrentver the menu sets
    (
        get_candidate_version() { echo 0.9.8-1; }
        whiptail() {
            case " $* " in
            *" --msgbox "*) return 0 ;;
            *" --menu "*) printf '%s\n' "$@" >/tmp/rt-menu-shown ;;
            esac
            [[ -n $CANCEL ]] && return 1
            [[ " $* " == *" --menu "* ]] && echo "$MENU" >&2 || echo "$INPUT" >&2
        }
        MENU=$1 INPUT=${2:-} CANCEL=${3:-} rtorrentver='' RTORRENT_VERSION=''
        whiptail_rtorrent 2>/dev/null
        echo "$rtorrentver"
    )
}
newest_rt=$(_rtorrent_github_versions | head -n1)
check "menu: picking the newest release sets it" test "$(rt_menu "$newest_rt")" == "$newest_rt"
check "menu offers 0.9.8, Other and Repo" eval "grep -qx 0.9.8 /tmp/rt-menu-shown && grep -qx Other /tmp/rt-menu-shown && grep -qx Repo /tmp/rt-menu-shown"
check "menu: Repo 0.9.8 sits after 0.9.8, then Other" test "$(grep -xE '0\.9\.8|Repo|Other' /tmp/rt-menu-shown | tr '\n' ' ')" == "0.9.8 Repo Other "
check "menu offers no 0.15, 0.10 or 0.9.6/0.9.7" eval "! grep -qE '^(0\.15\.|0\.10\.|0\.9\.[67]$)' /tmp/rt-menu-shown"
check "menu: Other with 0.15.5 sets 0.15.5" test "$(rt_menu Other 0.15.5)" == 0.15.5
check "menu: Other with 0.10.0 sets 0.10.0" test "$(rt_menu Other 0.10.0)" == 0.10.0
rt_menu Other 0.9.6 >/dev/null
check "menu: Other with 0.9.6 is refused" test $? -ne 0
rt_menu "" "" cancel >/dev/null
check "menu: Cancel stops" test $? -ne 0

echo "== .rtorrent.rc conversion"
u=ci-swizzin
rc=/home/$u/.rtorrent.rc
rm -rf "/home/$u"
mkdir -p "/home/$u"
# The config swizzin writes, taken from the installer
sed -n '/^# -- START HERE --/,/^# -- END HERE --/p' "$repo/scripts/install/rtorrent.sh" |
    sed "s/\${user}/$u/g; s/\$port-\$portend/40000-41500/" >/tmp/original.rc
cp /tmp/original.rc "$rc"
chmod 640 "$rc"

fakever=0.16.29
dpkg-query() { echo "$fakever"; }
rtorrent_rc_convert "$u" >/dev/null
check "0.16.29: backup made" test "$(find "/home/$u" -name '.rtorrent.rc.bak-*' | wc -l)" -eq 1
check "0.16.29: backup is the original" cmp -s /tmp/original.rc "$(find "/home/$u" -name '.rtorrent.rc.bak-*')"
check "0.16.29: permissions kept" test "$(stat -c %a "$rc")" == 640
check "0.16.29: new port commands" grep -q '^network.listen.port.range.set = 40000-41500$' "$rc"
check "0.16.29: new encryption command" grep -qx 'protocol.encryption.set = allow' "$rc"
check "0.16.29: no removed or renamed commands left" eval "! grep -qE '^(encoding\.add|encryption|trackers\.use_udp\.set|network\.port_)|schedule2|execute2' '$rc'"
check "0.16.29: other settings untouched" grep -q '^session.path.set = /home/ci-swizzin/.sessions/$' "$rc"

rtorrent_rc_convert "$u" >/dev/null
check "second run makes no new backup" test "$(find "/home/$u" -name '.rtorrent.rc.bak-*' | wc -l)" -eq 1

sleep 1
fakever=0.15.5
rtorrent_rc_convert "$u" >/dev/null
check "0.15.5: old port commands back" grep -q '^network.port_range.set = 40000-41500$' "$rc"
check "0.15.5: old encryption command back" grep -qx 'encryption = allow_incoming,try_outgoing,enable_retry' "$rc"
check "0.15.5: second backup made" test "$(find "/home/$u" -name '.rtorrent.rc.bak-*' | wc -l)" -eq 2

# Old names a user may have added: 0.16 only accepts them in deprecated mode
fakever=0.16.29
cat >"$rc" <<'RC'
bind = 203.0.113.9
ip = 203.0.113.5
dht = disable
max_memory_usage = 2G
proxy_address = 127.0.0.1:3128
network.http.max_open.set = 50
throttle.ip = slow,10.0.0.1
network.port_open.set = yes
encoding.add = UTF-8
RC
rtorrent_rc_convert "$u" nobackup >/dev/null
check "0.16.29: bind renamed" grep -qx 'network.bind_address.set = 203.0.113.9' "$rc"
check "0.16.29: ip renamed" grep -qx 'network.local_address.set = 203.0.113.5' "$rc"
check "0.16.29: dht renamed" grep -qx 'dht.mode.set = disable' "$rc"
check "0.16.29: max_memory_usage renamed" grep -qx 'pieces.memory.max.set = 2G' "$rc"
check "0.16.29: proxy_address renamed" grep -qx 'network.proxy.http.set = 127.0.0.1:3128' "$rc"
check "0.16.29: network.http.max_open renamed" grep -qx 'network.http.max_total_connections.set = 50' "$rc"
check "0.16.29: removed no-op commands dropped" eval "! grep -qE '^(throttle\.ip|network\.port_open|encoding\.add)' '$rc'"

# Wildcard bind addresses, in any spelling, are commented out on 0.16; real addresses are kept
binds_rc() {
    cat <<'RC'
bind = 0.0.0.0
bind=0
network.bind_address.set = ::
network.bind_address.set = [::]
network.bind_address.set = "0.0.0.0"
network.bind_address.set = '::0'
network.bind_address.set = 0:0:0:0:0:0:0:0
network.bind_address.set = 0000::
  network.bind_address.set   =   0.0
network.bind_address.set =
network.bind_address.set = 203.0.113.5
network.bind_address.set = 2001:db8::1
network.bind_address.set = 10.0.0.0
network.bind_address.set = 0:0:0:0:0:0:0:0:0
network.bind_address.set = :::
network.bind_address.set = myhost.example
network.bind_address.set = (cat,(system.env,BIND))
network.bind_address.ipv4.set = 0.0.0.0
RC
}
kept_binds='network.bind_address.set = 203.0.113.5
network.bind_address.set = 2001:db8::1
network.bind_address.set = 10.0.0.0
network.bind_address.set = 0:0:0:0:0:0:0:0:0
network.bind_address.set = :::
network.bind_address.set = myhost.example
network.bind_address.set = (cat,(system.env,BIND))
network.bind_address.ipv4.set = 0.0.0.0'
for awk_impl in mawk gawk; do
    command -v "$awk_impl" >/dev/null || continue
    binds_rc >"$rc"
    (
        awk() { command "$awk_impl" "$@"; }
        rtorrent_rc_convert "$u" nobackup >/dev/null
    )
    check "0.16.29 ($awk_impl): wildcard binds commented out" test "$(grep -c '^# network.bind_address.set\|^# bind\|^#   network' "$rc")" -eq 10
    check "0.16.29 ($awk_impl): real bind addresses kept" test "$(grep -v '^#' "$rc")" == "$kept_binds"
    check "0.16.29 ($awk_impl): second run changes nothing" eval "cp '$rc' /tmp/binds.once; (awk() { command $awk_impl \"\$@\"; }; rtorrent_rc_convert '$u' nobackup >/dev/null); cmp -s '$rc' /tmp/binds.once"
done
fakever=0.15.5
binds_rc >"$rc"
rtorrent_rc_convert "$u" nobackup >/dev/null
check "0.15.5: bind addresses left alone" test "$(grep -c '^#' "$rc")" -eq 0
fakever=0.16.29

cp /tmp/original.rc "$rc"
rtorrent_rc_convert "$u" nobackup >/dev/null
check "nobackup: no backup made" test "$(find "/home/$u" -name '.rtorrent.rc.bak-*' | wc -l)" -eq 2
rm -rf "/home/$u"
unset -f dpkg-query

echo "== ruTorrent upgrade"
release=$(git ls-remote --tags --refs https://github.com/novik/ruTorrent.git | awk '{sub("refs/tags/", ""); print $2 }' | grep -v beta | sort -Vr | head -n1)
older=$(git ls-remote --tags --refs https://github.com/novik/ruTorrent.git | awk '{sub("refs/tags/", ""); print $2 }' | grep -v beta | sort -Vr | sed -n 3p)
rut=/tmp/ci-rutorrent
rm -rf "$rut"
git -c advice.detachedHead=false clone -q --recurse-submodules --depth 1 -b "$older" https://github.com/Novik/ruTorrent.git "$rut"
for p in throttle _cloudflare dump extratio rpc geoip; do rm -rf "$rut/plugins/$p"; done
echo '<?php // swizzin config' >"$rut/conf/config.php"
mkdir -p "$rut/plugins/filemanager" "$rut/conf/users/$u"
touch "$rut/plugins/filemanager/keep" "$rut/conf/users/$u/keep"
mkdir -p /install
touch /install/.rutorrent.lock

# The upgrade script, pointed at the test copy and without the nginx step
sed -e "s#^rut=/srv/rutorrent#rut=$rut#" \
    -e 's#^bash /usr/local/bin/swizzin/nginx/rutorrent.sh#true#' \
    -e 's#^systemctl reload nginx#true#' \
    -e 's#chown -R www-data:www-data#true#' \
    "$repo/scripts/upgrade/rutorrent.sh" >/tmp/ci-upgrade-rutorrent.sh
bash /tmp/ci-upgrade-rutorrent.sh
check "ruTorrent $older updated to $release" test "$(git -C "$rut" describe --tags --exact-match)" == "$release"
check "ruTorrent config.php kept" grep -q 'swizzin config' "$rut/conf/config.php"
check "ruTorrent user settings kept" test -f "$rut/conf/users/$u/keep"
check "ruTorrent third-party plugin kept" test -f "$rut/plugins/filemanager/keep"
check "ruTorrent removed plugins stay removed" test -z "$(ls "$rut/plugins" | grep -xE 'throttle|_cloudflare|dump|extratio|rpc|geoip')"
check "ruTorrent second run says up to date" eval "bash /tmp/ci-upgrade-rutorrent.sh | grep -q 'already on $release'"
rm -rf "$rut"

echo
if ((fails)); then
    echo "$fails test(s) failed"
    exit 1
fi
echo "All tests passed"

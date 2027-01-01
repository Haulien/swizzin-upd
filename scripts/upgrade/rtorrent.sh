#!/bin/bash
# rtorrent upgrade/downgrade/reinstall script
# Author: liara

if [[ ! -f /install/.rtorrent.lock ]]; then
    echo_error "rTorrent doesn't appear to be installed. What do you hope to accomplish by running this script?"
    exit 1
fi

export DEBIAN_FRONTEND=noninteractive

#shellcheck source=sources/functions/rtorrent
. /etc/swizzin/sources/functions/rtorrent
#shellcheck source=sources/functions/curl
. /etc/swizzin/sources/functions/curl
whiptail_rtorrent

user=$(cut -d: -f1 < /root/.master.info)
rutorrent="/srv/rutorrent/"
users=($(cut -d: -f1 < /etc/htpasswd))

if [[ -n $noexec ]]; then
    mount -o remount,exec /tmp
    noexec=1
fi
isdeb=$(dpkg -l | grep rtorrent)
echo_progress_start "Removing old rTorrent binaries and libraries ... "
if [[ -z $isdeb ]]; then
    remove_rtorrent_legacy
else
    remove_rtorrent
fi
echo_progress_done

echo_progress_start "Checking rTorrent Dependencies ... "
depends_rtorrent
echo_progress_done
if [[ ! $rtorrentver == repo ]]; then
    configure_curl
    echo_progress_start "Building c-ares from source"
    build_cares
    echo_progress_done
    echo_progress_start "Building curl from source"
    build_curl
    echo_progress_done
    configure_rtorrent
    echo_progress_start "Building xmlrpc-c from source ... "
    build_xmlrpc-c
    echo_progress_done
    echo_progress_start "Building libtorrent from source ... "
    build_libtorrent_rakshasa
    echo_progress_done
    echo_progress_start "Building rtorrent from source ... "
    build_rtorrent
    echo_progress_done
else
    echo_progress_start "Installing rtorrent with apt-get ... "
    rtorrent_apt
    echo_progress_done
fi

if [[ -n $noexec ]]; then
    mount -o remount,noexec /tmp
fi

for u in "${users[@]}"; do
    if grep -q localhost /home/$u/.rtorrent.rc; then sed -i 's/localhost/127.0.0.1/g' /home/$u/.rtorrent.rc; fi
    rtorrent_rc_convert "$u"
    # The unit's KillMode=none leaves rtorrent running after a stop or restart, so the old version would keep its
    # session and ports and the new one would exit at once: ask it to save and quit, and make sure it has gone
    # (from 0.16 the process is named after its main thread, rtorrent-main)
    if systemctl is-active -q rtorrent@${u} || pgrep -u "$u" '^rtorrent(-main)?$' > /dev/null; then
        systemctl stop rtorrent@${u} >> $log 2>&1
        pkill -INT -u "$u" '^rtorrent(-main)?$'
        for _ in {1..30}; do
            pgrep -u "$u" '^rtorrent(-main)?$' > /dev/null || break
            sleep 1
        done
        pkill -KILL -u "$u" '^rtorrent(-main)?$' && echo_warn "rTorrent of $u did not quit within 30 seconds and was killed"
        systemctl start rtorrent@${u}
    fi
done

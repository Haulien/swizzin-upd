#!/bin/bash
# ruTorrent upgrade wrapper
# Author: liara
# Does not update from git remote at this time...

if [[ -d /srv/rutorrent ]] && [[ ! -f /install/.rutorrent.lock ]]; then
    touch /install/.rutorrent.lock
fi

if [[ ! -f /install/.rutorrent.lock ]]; then
    echo_error "ruTorrent doesn't appear to be installed. Script exiting."
    exit 1
fi

rut=/srv/rutorrent
if [[ -d $rut/.git ]]; then
    # Same pick as a fresh install: the newest non-beta tag, or RUTORRENT_VERSION if set
    release=${RUTORRENT_VERSION:-$(git ls-remote --tags --refs https://github.com/novik/ruTorrent.git | awk '{sub("refs/tags/", ""); print $2 }' | grep -v beta | sort -Vr | head -n1)}
    current=$(git -C "$rut" describe --tags --exact-match 2> /dev/null)
    if [[ -z $release ]]; then
        echo_warn "Could not read ruTorrent releases from GitHub, leaving the code as it is"
    elif [[ $release == "$current" ]]; then
        echo_info "ruTorrent is already on $release"
    else
        echo_progress_start "Updating ruTorrent ${current:-(unknown)} to $release"
        cp -a "$rut/conf/config.php" /tmp/rutorrent-config.php.bak
        git config --global --add safe.directory "$rut"
        git -C "$rut" fetch --depth 1 origin tag "$release" >> "$log" 2>&1 &&
            git -C "$rut" checkout -f "$release" >> "$log" 2>&1 &&
            git -C "$rut" submodule update --init --recursive --depth 1 >> "$log" 2>&1 || {
            echo_error "Failed to update ruTorrent, see $log"
            cp -a /tmp/rutorrent-config.php.bak "$rut/conf/config.php"
            exit 1
        }
        # Put back swizzin's config and drop the plugins a swizzin install removes
        cp -a /tmp/rutorrent-config.php.bak "$rut/conf/config.php"
        for p in throttle _cloudflare dump extratio rpc geoip; do rm -rf "$rut/plugins/$p"; done
        chown -R www-data:www-data "$rut"
        echo_progress_done "ruTorrent is now on $release"
    fi
fi

bash /usr/local/bin/swizzin/nginx/rutorrent.sh
systemctl reload nginx

#!/bin/bash

if [[ -f /install/.qbittorrent.lock ]]; then
    #Check systemd service for updates
    type=simple
    if [[ $(systemctl --version | awk 'NR==1 {print $2}') -ge 240 ]]; then
        unittype=exec
    fi
    if ! grep -q Type=$unittype /etc/systemd/system/qbittorrent@.service; then
        sed -i "s/Type=.*/Type=$unittype/g" /etc/systemd/system/qbittorrent@.service
        reloadsys=true
    fi
    if grep -q "qbittorrent-nox -d" /etc/systemd/system/qbittorrent@.service; then
        sed -i 's|/usr/bin/qbittorrent-nox -d|/usr/bin/qbittorrent-nox|g' /etc/systemd/system/qbittorrent@.service
        reloadsys=true
    fi
    if [[ $reloadsys == true ]]; then
        systemctl daemon-reload
        echo_info "qBittorrent systemd services have been updated. Please restart qBittorrent services at your convenience."
    fi
    #End systemd service updates
    #Check for proxy_cookie_path in nginx to prevent writing cookies to /
    if [[ -f /install/.nginx.lock ]]; then
        if ! grep -q proxy_cookie_path /etc/nginx/apps/qbittorrent.conf; then
            echo_progress_start "Updating qBittorrent nginx config"
            sed -r 's|(rewrite .*)|\1\n    proxy_cookie_path / "/qbittorrent/; Secure";|g' -i /etc/nginx/apps/qbittorrent.conf
            systemctl reload nginx
            echo_progress_done
        fi
        users=($(_get_user_list))
        for user in ${users[@]}; do
            if grep -q 'WebUI\\Address=\*' /home/${user}/.config/qBittorrent/qBittorrent.conf; then
                echo_warn "qBittorrent WebUI for ${user} is bound to all interfaces and can be accessed without the nginx proxy. The updater will not update this default for you in the event you want to keep it this way. You can fix this yourself in the qBittorrent WebUI: Settings > Web UI > Web User Interface > IP Address: 127.0.0.1. You can suppress this warning by changing your bind address to 0.0.0.0, though this may interfere with ipv6 access. Restart qBittorrent after making the change."
            fi
        done
    fi
    # swizzin links libtorrent into qBittorrent, so the one it was built with is the one it runs: libtorrent only
    # validates the HTTPS certificates of trackers and web seeds from 1.2.12 (1.1 never does)
    qbt_libtorrent=$(dpkg-query -W -f='${Version}' libtorrent-rasterbar 2> /dev/null)
    if [[ -n $qbt_libtorrent ]] && dpkg --compare-versions "$qbt_libtorrent" lt 1.2.12; then
        echo_warn "qBittorrent was built with libtorrent ${qbt_libtorrent}, which doesn't validate the HTTPS certificates of trackers and web seeds, so anyone between this server and a tracker can impersonate it.
Rebuild with a newer libtorrent: run 'box upgrade qbittorrent' and pick 4.2 or newer."
    fi
fi

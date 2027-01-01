#!/bin/bash
if [[ -f /install/.btsync.lock ]]; then
    if [[ ! -f /etc/systemd/system/resilio-sync.service ]]; then
        echo_progress_start "Installing Resilio Sync systemd service"
        active=$(systemctl is-active resilo-sync)
        if [[ $active == "active" ]]; then
            systemctl stop resilo-sync
        fi
        MASTER=$(cut -d: -f1 < /root/.master.info)
        cat > /etc/resilio-sync/config.json << RSCONF
{
    "listening_port" : 0,
    "storage_path" : "/home/${MASTER}/.config/resilio-sync/",
    "pid_file" : "/var/run/resilio-sync/sync.pid",

    "webui" :
    {
        "listen" : "127.0.0.1:8888"
    }
}
RSCONF
        cp -a /lib/systemd/system/resilio-sync.service /etc/systemd/system/
        sed -i "s/=rslsync/=${MASTER}/g" /etc/systemd/system/resilio-sync.service
        sed -i "s/rslsync:rslsync/${MASTER}:${MASTER}/g" /etc/systemd/system/resilio-sync.service
        systemctl daemon-reload
        if [[ $active == "active" ]]; then
            systemctl start resilio-sync
        fi
        echo_progress_done
    fi
    # Installs before this listened on the server's public address: the web UI asks its first visitor to choose the
    # login, and it is open to password guessing. Moving it would lock its owner out, so only say how
    if grep -qE '"listen"\s*:\s*"[^"]*:8888"' /etc/resilio-sync/config.json 2> /dev/null &&
        ! grep -qE '"listen"\s*:\s*"(127\.0\.0\.1|localhost|\[::1\]):8888"' /etc/resilio-sync/config.json; then
        echo_warn "Resilio Sync's web UI listens on a public address (port 8888), open to password guessing.
To make it reachable only through an SSH tunnel (ssh -L 8888:127.0.0.1:8888 you@this-server), run:
    sed -i -E 's/(\"listen\"\s*:\s*\")[^\"]*:8888/\\1127.0.0.1:8888/' /etc/resilio-sync/config.json && systemctl restart resilio-sync"
    fi
    if grep -q EULA /etc/resilio-sync/config.json > /dev/null 2>&1; then
        isActive=$(systemctl is-active resilio-sync)
        if [[ $isActive == "active" ]]; then
            systemctl stop resilio-sync
        fi
        sed -i '/EULA/d' /etc/resilio-sync/config.json
        if [[ $isActive == "active" ]]; then
            systemctl start resilio-sync
        fi
    fi
fi

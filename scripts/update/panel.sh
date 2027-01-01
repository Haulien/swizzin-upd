#! /bin/bash

if [[ -f /install/.panel.lock ]]; then
    #shellcheck source=sources/functions/utils
    . /etc/swizzin/sources/functions/utils
    #shellcheck source=sources/functions/pyenv
    . /etc/swizzin/sources/functions/pyenv
    if [[ ! -d /opt/swizzin ]]; then
        echo_progress_start "swizzifying the panel"
        rm_if_exists "/srv/panel"
        rm_if_exists "/etc/cron.d/set_interface"
        rm_if_exists "/etc/nginx/apps/panel.conf"

        bash /usr/local/bin/swizzin/install/panel.sh

        echo_progress_done "Panel has been swizzified"
    else
        if [[ -d /opt/swizzin/venv ]]; then
            echo_progress_start "Moving swizzin venv to /opt/.venv"
            mkdir -p /opt/.venv
            python3 -m venv /opt/.venv/swizzin
            rm -rf /opt/swizzin/venv
            mv /opt/swizzin/swizzin/* /opt/swizzin/swizzin/.git /opt/swizzin
            rm_if_exists "/opt/swizzin/swizzin"
            sed -i 's|ExecStart=.*|ExecStart=/opt/.venv/swizzin/bin/python swizzin.py|g' /etc/systemd/system/panel.service
            sed -i 's|WorkingDirectory=.*|WorkingDirectory=/opt/swizzin|g' /etc/systemd/system/panel.service
            systemctl daemon-reload
            echo_progress_done "venv moved"
        fi

        pyminver=3.6.0
        pyenv_version=$(/opt/.venv/swizzin/bin/python3 --version | awk '{print $2}')

        if dpkg --compare-versions ${pyenv_version} lt ${pyminver}; then
            rm_if_exists "/opt/.venv/swizzin"
            pyenv_install
            pyenv_install_version 3.8.6
            pyenv_create_venv 3.8.6 /opt/.venv/swizzin
            chown -R swizzin: /opt/.venv/swizzin
        fi

        chown -R swizzin: /opt/swizzin
        chown -R swizzin: /opt/.venv/swizzin
        # Handles its own prints FYI
        bash /usr/local/bin/swizzin/upgrade/panel.sh

    fi

    if ! grep -q SYSDCMNDS /etc/sudoers.d/panel; then
        echo_progress_start "Adding panel to sudoers"
        cat > /etc/sudoers.d/panel << EOSUD
#Defaults  env_keep -="HOME"
Defaults:swizzin !logfile
Defaults:swizzin !syslog
Defaults:swizzin !pam_session

Cmnd_Alias   CMNDS = /usr/bin/quota
Cmnd_Alias   SYSDCMNDS = /bin/systemctl start *, /bin/systemctl stop *, /bin/systemctl restart *, /bin/systemctl disable *, /bin/systemctl enable *

swizzin     ALL = (ALL) NOPASSWD: CMNDS, SYSDCMNDS
EOSUD
    fi

    # nginx used to strip the Origin header, so the panel's Socket.IO server accepted websocket handshakes opened
    # from any site. Pass it through, with X-Forwarded-Host keeping the port Socket.IO compares it with
    panelconf=/etc/nginx/apps/panel.conf
    if [[ -f $panelconf ]] && grep -qE '^\s*proxy_set_header\s+Origin\s+""\s*;' "$panelconf"; then
        echo_progress_start "Letting the panel refuse websockets opened from other sites"
        cp -a "$panelconf" /tmp/panel.conf.bak
        sed -i -E \
            -e '/^\s*proxy_set_header\s+Origin\s+""\s*;/d' \
            -e 's/^(\s*proxy_set_header\s+X-Forwarded-Host\s+)\$host\s*;/\1$http_host;/' \
            "$panelconf"
        if nginx -t >> "$log" 2>&1; then
            systemctl reload nginx
            echo_progress_done
        else
            cp -a /tmp/panel.conf.bak "$panelconf"
            echo_warn "nginx rejected the new panel config, so it was left as it was (see $log)"
        fi
        rm -f /tmp/panel.conf.bak
    fi

    if grep -q -E "swizzin.*/bin/sh" /etc/passwd; then
        echo_progress_start "Removing shell access for panel"
        usermod swizzin -s /usr/sbin/nologin
        echo_progress_done
    fi
fi

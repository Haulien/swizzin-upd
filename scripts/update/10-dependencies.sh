#!/bin/bash
# Ensures that dependencies are installed and corrects them if that is not the case.

if ! which add-apt-repository > /dev/null; then
    apt_install software-properties-common # Ubuntu may require universe/mutliverse enabled for certain packages so we must ensure repos are enabled before deps are attempted to installed
fi

if [[ $(_os_distro) == "ubuntu" ]]; then
    if [[ $(_os_codename) == "jammy" ]]; then
        if ! grep -s 'ubuntu-toolchain-r' /etc/apt/sources.list.d/ubuntu-toolchain-r-ubuntu-ppa-jammy.list 2> /dev/null | grep -q -v '^#'; then
            echo_info "Adding toolchain repo"
            add-apt-repository -y ppa:ubuntu-toolchain-r/ppa >> ${log} 2>&1
            trigger_apt_update=true
        fi
    fi
    listFile="/etc/apt/sources.list.d/ubuntu.sources"
    if [[ -f ${listFile} ]]; then
        components=(universe multiverse restricted)
        tmpFile=$(mktemp)
        cp "$listFile" "$tmpFile"
        for component in "${components[@]}"; do
            sed -i "/^Components:/ {
                /$component/! s/$/ $component/
            }" "$tmpFile"
        done

        if ! cmp -s "$listFile" "$tmpFile"; then
            trigger_apt_update=true
            mv "$tmpFile" "$listFile"
        else
            rm "$tmpFile"
        fi
    else
        if ! grep 'universe' /etc/apt/sources.list | grep -q -v '^#'; then
            echo_info "Enabling universe repo"
            add-apt-repository -y universe >> ${log} 2>&1
            trigger_apt_update=true
        fi
        if ! grep 'multiverse' /etc/apt/sources.list | grep -q -v '^#'; then
            echo_info "Enabling multiverse repo"
            add-apt-repository -y multiverse >> ${log} 2>&1
            trigger_apt_update=true
        fi
        if ! grep 'restricted' /etc/apt/sources.list | grep -q -v '^#'; then
            echo_info "Enabling restricted repo"
            add-apt-repository -y restricted >> ${log} 2>&1
            trigger_apt_update=true
        fi
    fi
elif [[ $(_os_distro) == "debian" ]]; then
    listFile="/etc/apt/sources.list.d/debian.sources"
    if [[ -f ${listFile} ]]; then
        components=(contrib non-free)
        tmpFile=$(mktemp)
        cp "$listFile" "$tmpFile"
        for component in "${components[@]}"; do
            sed -i "/^Components:/ {
            /$component/! s/$/ $component/
        }" "$tmpFile"
        done

        if ! cmp -s "$listFile" "$tmpFile"; then
            trigger_apt_update=true
            mv "$tmpFile" "$listFile"
        else
            rm "$tmpFile"
        fi
    else
        if ! grep contrib /etc/apt/sources.list | grep -q -v '^#'; then
            echo_info "Enabling contrib repo"
            apt-add-repository -y contrib >> ${log} 2>&1
            trigger_apt_update=true
        fi
        if ! grep -P '\bnon-free(\s|$)' /etc/apt/sources.list | grep -q -v '^#'; then
            echo_info "Enabling non-free repo"
            apt-add-repository -y non-free >> ${log} 2>&1
            trigger_apt_update=true
        fi
    fi
fi
if [[ $trigger_apt_update == "true" ]]; then
    apt_update
fi

#space-separated list of required GLOBAL SWIZZIN dependencies (NOT application specific ones)
dependencies="whiptail git sudo curl wget lsof rsyslog fail2ban apache2-utils vnstat tcl tcl-dev build-essential dirmngr apt-transport-https bc uuid-runtime jq net-tools gnupg2 cracklib-runtime unzip ccze cron"

apt_install "${dependencies[@]}"

# fail2ban bans with iptables by default, which Debian doesn't install since it moved to nftables: every ban failed
# ("iptables: not found") and nobody was blocked. Ban with nftables where iptables is missing
f2b_banaction=/etc/fail2ban/jail.d/00-swizzin-banaction.local
if [[ -d /etc/fail2ban/jail.d ]] && ! command -v iptables > /dev/null 2>&1 && [[ ! -f $f2b_banaction ]]; then
    command -v nft > /dev/null 2>&1 || apt_install nftables
    echo_progress_start "Making fail2ban ban with nftables"
    cat > "$f2b_banaction" << 'F2B'
# Written by swizzin: this system has no iptables, fail2ban's default
[DEFAULT]
banaction = nftables-multiport
banaction_allports = nftables-allports
F2B
    systemctl is-active -q fail2ban && { fail2ban-client reload >> "${log}" 2>&1 || systemctl restart fail2ban >> "${log}" 2>&1; }
    echo_progress_done
fi

# Without rsyslog, Debian 12 has no /var/log/auth.log and fail2ban's sshd jail stops it from starting. Now that
# rsyslog is installed, start a fail2ban that had failed, so the box isn't left without brute-force protection
if systemctl is-enabled -q fail2ban 2> /dev/null && ! systemctl is-active -q fail2ban; then
    echo_progress_start "Starting fail2ban"
    systemctl restart rsyslog >> "${log}" 2>&1
    if systemctl restart fail2ban >> "${log}" 2>&1 && sleep 2 && systemctl is-active -q fail2ban; then
        echo_progress_done "fail2ban is running"
    else
        echo_warn "fail2ban is enabled but won't start: check 'systemctl status fail2ban' and 'fail2ban-client -t'"
    fi
fi

#shellcheck source=sources/functions/gcc
. /etc/swizzin/sources/functions/gcc
GCC_Jammy_Upgrade

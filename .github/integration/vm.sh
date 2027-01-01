#!/bin/bash
# vm.sh <os> <command...>: boots a fresh virtual machine of <os> (debian-12 or ubuntu-24.04) from the distribution's
# cloud image, copies this checkout to /root/swizzin in it, and runs <command> there as root. The VM's /root/logs
# and console log are copied to ./vm-logs afterwards. Exits with the command's status.
# Runs on a GitHub Actions Ubuntu runner (it needs sudo, KVM and the space on /mnt)
set -uo pipefail

os=$1
shift
repo=$(cd "$(dirname "$0")/../.." && pwd)
work=${VM_WORK:-/mnt/vm}
port=2222
ssh_opts=(-i "$work/key" -p "$port" -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o ServerAliveInterval=30 -o ServerAliveCountMax=20)

case $os in
debian-12) image_url=https://cloud.debian.org/images/cloud/bookworm/latest/debian-12-genericcloud-amd64.qcow2 ;;
ubuntu-24.04) image_url=https://cloud-images.ubuntu.com/noble/current/noble-server-cloudimg-amd64.img ;;
*)
    echo "::error::Unknown OS $os"
    exit 2
    ;;
esac

vm_ssh() { ssh "${ssh_opts[@]}" root@127.0.0.1 "$@"; }

setup_host() {
    sudo mkdir -p "$work"
    sudo chown "$(id -u):$(id -g)" "$work"
    # KVM for the runner's user
    echo 'KERNEL=="kvm", GROUP="kvm", MODE="0666", OPTIONS+="static_node=kvm"' | sudo tee /etc/udev/rules.d/99-kvm4all.rules >/dev/null
    sudo udevadm control --reload-rules
    sudo udevadm trigger --name-match=kvm
    sudo apt-get -qq update
    sudo apt-get -qq install -y qemu-system-x86 qemu-utils cloud-image-utils >/dev/null
}

boot() {
    local base=$work/base-$os.img
    [[ -s $base ]] || curl -fsSL "$image_url" -o "$base"
    qemu-img create -q -f qcow2 -b "$base" -F qcow2 "$work/disk.qcow2" 60G

    rm -f "$work/key" "$work/key.pub"
    ssh-keygen -q -t ed25519 -N '' -f "$work/key"
    cat >"$work/user-data" <<EOF
#cloud-config
disable_root: false
users:
  - name: root
    ssh_authorized_keys:
      - $(cat "$work/key.pub")
ssh_pwauth: false
EOF
    printf 'instance-id: swizzin-ci\nlocal-hostname: swizzin-ci\n' >"$work/meta-data"
    cloud-localds "$work/seed.img" "$work/user-data" "$work/meta-data"

    # All of the runner's CPUs, and its memory but 2 GiB
    local mem
    mem=$(($(awk '/MemTotal/ {print int($2 / 1024)}' /proc/meminfo) - 2048))
    qemu-system-x86_64 -enable-kvm -cpu host -smp "$(nproc)" -m "$mem" \
        -drive file="$work/disk.qcow2",if=virtio -drive file="$work/seed.img",if=virtio,format=raw \
        -nic user,model=virtio,hostfwd=tcp:127.0.0.1:${port}-:22 \
        -display none -serial file:"$work/console.log" -daemonize -pidfile "$work/qemu.pid"

    local i
    for ((i = 0; i < 60; i++)); do
        vm_ssh true 2>/dev/null && return 0
        sleep 5
    done
    echo "::error::The $os VM didn't come up over SSH within 5 minutes"
    return 1
}

fetch_logs() {
    mkdir -p "$repo/vm-logs"
    cp "$work/console.log" "$repo/vm-logs/console.log" 2>/dev/null
    # Artifact names can't contain colons, which swizzin's test logs have (tests-2027.01.01-15:06:23.txt)
    vm_ssh 'tar czf - -C /root logs 2>/dev/null' 2>/dev/null | tar xzf - -C "$repo/vm-logs" --transform 's/:/-/g' 2>/dev/null
    return 0
}

setup_host || exit 1
boot || {
    fetch_logs
    exit 1
}
vm_ssh 'cloud-init status --wait > /dev/null 2>&1; mkdir -p /root/swizzin'
tar czf - -C "$repo" --exclude=./vm-logs . | vm_ssh 'tar xzf - -C /root/swizzin'
# -T: no terminal, as in an unattended install
vm_ssh -T "cd /root/swizzin && $*"
status=$?
fetch_logs
exit $status

#!/bin/bash
# Checks that the source patches swizzin ships still apply to the releases they are for
set -uo pipefail

repo=$(cd "$(dirname "$0")/../.." && pwd)
fails=0

# check_patch <description> <git url> <tag> <patch file>
check_patch() {
    local src
    src=$(mktemp -d)
    if git -c advice.detachedHead=false clone -q --depth 1 -b "$3" "$2" "$src" &&
        (cd "$src" && patch -p1 --dry-run < "$repo/$4" > /dev/null); then
        echo "PASS: $1"
    else
        echo "FAIL: $1"
        fails=$((fails + 1))
    fi
    rm -rf "$src"
}

check_patch "qBittorrent 4.6.7 SSL patch applies to release-4.6.7" \
    https://github.com/qbittorrent/qBittorrent.git release-4.6.7 \
    sources/patches/qbittorrent/qbittorrent-4.6.7-ssl-errors.patch
check_patch "libtorrent 0.15.3 resume patch applies to v0.15.3" \
    https://github.com/rakshasa/libtorrent.git v0.15.3 \
    sources/patches/rtorrent/libtorrent-0.15.3-resume-fix.patch

echo
if ((fails)); then
    echo "$fails patch(es) failed"
    exit 1
fi
echo "All patches apply"

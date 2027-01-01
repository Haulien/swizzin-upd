#!/bin/bash
# inside.sh <apps...>: runs as root inside the CI VM. Installs swizzin from this checkout with nginx, then each app
# in order with box install, then runs box test over everything installed. The target's settings (RTORRENT_VERSION
# and so on) come from the environment. An app with a file in answers/ gets it on standard input (its prompts).
# Exits non-zero if setup, any install or any test failed
set -uo pipefail

integration=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$integration/../.." && pwd)
export DEBIAN_FRONTEND=noninteractive
# No terminal here: swizzin sizes its messages with tput, which prints nothing useful without these
export TERM=xterm COLUMNS=160
failed=()

group() { echo "::group::$*"; }
endgroup() { echo "::endgroup::"; }

pass="Ci$(head -c 32 /dev/urandom | base64 | tr -dc 'A-Za-z0-9' | head -c 20)9"

group "setup.sh (nginx)"
cd "$repo" || exit 1
if ! bash setup.sh --local --unattend --user ci --pass "$pass" nginx </dev/null; then
    echo "::error::setup.sh failed"
    endgroup
    exit 1
fi
endgroup

box=/usr/local/bin/swizzin/box
for app in "$@"; do
    answers=/dev/null
    [[ -f $integration/answers/$app ]] && answers=$integration/answers/$app
    group "box install $app"
    if ! timeout 150m "$box" install "$app" <"$answers"; then
        echo "::error::box install $app failed"
        failed+=("install $app")
    fi
    endgroup
done

group "box test"
if ! "$box" test </dev/null 2>&1 | tee /tmp/box-test.txt; then
    # Each failing app's test says "<app> did not pass tests"
    while read -r app; do
        echo "::error::box test: $app did not pass"
    done < <(sed 's/\x1b\[[0-9;]*m//g' /tmp/box-test.txt | grep -oE '[A-Za-z0-9_.-]+ did not pass tests' | awk '{print $1}' | sort -u)
    failed+=("box test")
fi
endgroup

echo
echo "Installed apps: $(ls -A /install 2>/dev/null | sed -nE 's/^\.(.*)\.lock$/\1/p' | tr '\n' ' ')"
if ((${#failed[@]})); then
    echo "Failed: ${failed[*]}"
    exit 1
fi
echo "Everything installed and passed box test"

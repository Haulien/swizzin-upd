#!/bin/bash
# Tests the updater that sandboxes HTML, XML and SVG files in the download listings of existing installs.
# Needs nginx and openssl (both on the GitHub runner). Runs as root on a throwaway machine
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

export log=/tmp/swizzin-ci-nginx.log
echo_progress_start() { echo "... $*"; }
echo_progress_done() { echo "done: $*"; }
echo_warn() { echo "WARN: $*"; }
echo_info() { echo "INFO: $*"; }

tmp=$(mktemp -d)
apps=$tmp/apps
mkdir -p "$apps" "$tmp/logs"

# heredoc_conf <file in git> <revision> <config name> <heredoc tag>: the config a swizzin script writes, as it writes it
heredoc_conf() {
    git -C "$repo" show "$2:$1" |
        sed -n "/cat > \/etc\/nginx\/apps\/$3 << $4/,/^$4\$/p" | sed '1d;$d' | sed 's/\\\$/$/g'
}
write_listings() { # write_listings <revision>: the four listing configs as that revision writes them
    heredoc_conf sources/functions/rutorrent "$1" rindex.conf RIN > "$apps/rindex.conf"
    heredoc_conf scripts/nginx/deluge.sh "$1" dindex.conf DIN > "$apps/dindex.conf"
    heredoc_conf scripts/nginx/qbittorrent.sh "$1" qbtindex.conf DIN > "$apps/qbtindex.conf"
    heredoc_conf scripts/nginx/transmission.sh "$1" tmsindex.conf DIN > "$apps/tmsindex.conf"
}

# The listings include the fancyindex snippet and read /etc/htpasswd
mkdir -p /etc/nginx/snippets
[[ -f /etc/nginx/snippets/fancyindex.conf ]] || : > /etc/nginx/snippets/fancyindex.conf
user=ci-swizzin
echo "$user:$(openssl passwd -apr1 ci-password)" > /etc/htpasswd
mkdir -p "/home/$user/torrents/rtorrent"
echo '<script>alert(1)</script>' > "/home/$user/torrents/rtorrent/page.html"
echo '<svg xmlns="http://www.w3.org/2000/svg"/>' > "/home/$user/torrents/rtorrent/image.svg"
echo 'plain text' > "/home/$user/torrents/rtorrent/notes.txt"
chmod -R a+rX "/home/$user"

cat > "$tmp/nginx.conf" << EOF
pid $tmp/nginx.pid;
error_log $tmp/logs/error.log;
events {}
http {
  include /etc/nginx/mime.types;
  access_log off;
  client_body_temp_path $tmp/body;
  proxy_temp_path $tmp/proxy;
  fastcgi_temp_path $tmp/fastcgi;
  uwsgi_temp_path $tmp/uwsgi;
  scgi_temp_path $tmp/scgi;
  server {
    listen 127.0.0.1:18080;
    add_header X-Frame-Options SAMEORIGIN;
    include $apps/*.conf;
  }
}
EOF
# The updater runs "nginx -t" on the live config: point it at the test config
nginx() { command nginx -q -t -c "$tmp/nginx.conf"; }

#shellcheck source=scripts/update/nginx.sh
. "$repo/scripts/update/nginx.sh"

echo "== Existing install (listings from before the fix)"
old=$(git -C "$repo" log -1 --format=%H --grep='sandbox HTML, XML and SVG files in the download listings')~1
write_listings "$old"
check "old listings are valid nginx" nginx
nginx_sandbox_listings "$apps" > /dev/null
for f in rindex dindex qbtindex tmsindex; do
    check "$f: sandbox rule added once" test "$(grep -c 'Content-Security-Policy "sandbox"' "$apps/$f.conf")" -eq 1
done
check "updated listings are valid nginx" nginx
cp -a "$apps" "$tmp/apps.once"
nginx_sandbox_listings "$apps" > /dev/null
check "second run changes nothing" diff -r "$apps" "$tmp/apps.once"

echo "== Served files"
command nginx -c "$tmp/nginx.conf"
sleep 1
header() { curl -s -o /dev/null -D - -u "$user:ci-password" "http://127.0.0.1:18080/rtorrent.downloads/$1" | tr -d '\r'; }
check "page.html is sandboxed" grep -qi '^content-security-policy: sandbox$' <<< "$(header page.html)"
check "image.svg is sandboxed" grep -qi '^content-security-policy: sandbox$' <<< "$(header image.svg)"
check "page.html keeps X-Frame-Options" grep -qi '^x-frame-options: SAMEORIGIN$' <<< "$(header page.html)"
check "notes.txt is not sandboxed" eval "! grep -qi '^content-security-policy' <<< \"\$(header notes.txt)\""
check "notes.txt is served" grep -q '^HTTP/1.1 200' <<< "$(header notes.txt)"
check "listing still asks for a password" grep -q '^HTTP/1.1 401' <<< "$(curl -s -o /dev/null -D - http://127.0.0.1:18080/rtorrent.downloads/notes.txt | tr -d '\r')"
command nginx -c "$tmp/nginx.conf" -s stop

echo "== New install (listings from now)"
write_listings HEAD
cp -a "$apps" "$tmp/apps.new"
nginx_sandbox_listings "$apps" > /dev/null
check "new listings already have the rule, nothing changed" diff -r "$apps" "$tmp/apps.new"
check "new listings are valid nginx" nginx

echo "== nginx refuses the change"
write_listings "$old"
cp "$apps/rindex.conf" "$tmp/rindex.before"
nginx() { return 1; }
nginx_sandbox_listings "$apps" > /dev/null
check "listing put back as it was" cmp -s "$apps/rindex.conf" "$tmp/rindex.before"

rm -rf "$tmp" "/home/$user" /etc/htpasswd
echo
if ((fails)); then
    echo "$fails test(s) failed"
    exit 1
fi
echo "All tests passed"

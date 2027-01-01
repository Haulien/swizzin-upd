#!/bin/bash
# A curl built by swizzin (for rTorrent) must load its own libcurl, not the system's: on arm64 the loader listed the
# system's first (see curl_local_libs_first)
if [[ -f /usr/local/lib/libcurl.so.4 ]]; then
    #shellcheck source=sources/functions/curl
    . /etc/swizzin/sources/functions/curl
    curl_local_libs_first
fi

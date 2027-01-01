#!/bin/bash
# matrix.sh [filter]: prints the targets file as a JSON list for a GitHub Actions matrix, and the apps of all targets
# (for the job that installs everything) as JSON. A filter (a regex on target names) keeps only matching targets
set -euo pipefail
targets=$(dirname "$0")/targets
filter=${1:-.}
jobs=$(grep -vE '^\s*(#|$)' "$targets" | awk -F'|' '{
    for (i = 1; i <= 3; i++) gsub(/^[ \t]+|[ \t]+$/, "", $i)
    print $1 "\t" $2 "\t" $3
}' | grep -E "^[^\t]*(${filter})" || true)
echo "targets=$(jq -Rnc '[inputs | select(length > 0) | split("\t") | {name: .[0], apps: .[1], env: .[2]}]' <<<"$jobs")"
# Everything: each app once, in the targets' order, with the newest versions
everything=$(grep -vE '^\s*(#|$)' "$targets" | cut -d'|' -f2 | tr ' ' '\n' | grep -v '^$' | awk '!seen[$0]++' | tr '\n' ' ')
echo "everything=$(jq -nc --arg apps "${everything% }" '$apps')"

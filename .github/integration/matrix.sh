#!/bin/bash
# matrix.sh [filter]: prints the targets file as a JSON list for a GitHub Actions matrix, and the apps of all targets
# (for the job that installs everything) as JSON. A filter (a regex matched against target names) keeps only those
set -euo pipefail
targets=$(dirname "$0")/targets
filter=${1:-.}
jobs=$(grep -vE '^\s*(#|$)' "$targets" | awk -F'|' -v filter="$filter" '{
    for (i = 1; i <= 3; i++) gsub(/^[ \t]+|[ \t]+$/, "", $i)
    if ($1 ~ filter) print $1 "\t" $2 "\t" $3
}')
echo "targets=$(jq -Rnc '[inputs | select(length > 0) | split("\t") | {name: .[0], apps: .[1], env: .[2]}]' <<<"$jobs")"
# Everything: each app once, in the targets' order, with the newest versions
everything=$(grep -vE '^\s*(#|$)' "$targets" | cut -d'|' -f2 | tr ' ' '\n' | grep -v '^$' | awk '!seen[$0]++' | tr '\n' ' ')
echo "everything=$(jq -nc --arg apps "${everything% }" '$apps')"

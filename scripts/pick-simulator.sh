#!/usr/bin/env bash
# Prints the UDID of an available iPhone simulator on the newest installed iOS runtime.
#
#   smallest  prefers iPhone SE, then the "e" model, then the base iPhone
#   largest   prefers Pro Max, then Plus/Air
#
# Device names change with each Xcode release, so this picks by pattern
# instead of hard-coding a model. The chosen device is printed to stderr
# so the CI log shows what was tested.
#
# Usage: scripts/pick-simulator.sh smallest|largest
set -euo pipefail

size="${1:?usage: $0 smallest|largest}"

case "$size" in
    smallest) patterns=('^iPhone SE' '^iPhone [0-9]+e$' '^iPhone [0-9]+$') ;;
    largest)  patterns=('Pro Max$' 'Plus$' 'Air$') ;;
    *) echo "unknown size: $size" >&2; exit 2 ;;
esac

# Lines of "runtime<TAB>name<TAB>udid" for available iPhones, newest runtime first.
devices=$(xcrun simctl list devices available --json | python3 -c '
import json, sys
data = json.load(sys.stdin)["devices"]
def ver(rt):
    return [int(p) for p in rt.rsplit("iOS-", 1)[-1].split("-") if p.isdigit()]
ios = sorted((rt for rt in data if ".iOS-" in rt), key=ver, reverse=True)
for rt in ios:
    for d in data[rt]:
        if d["name"].startswith("iPhone"):
            print("\t".join([rt, d["name"], d["udid"]]))
')

[[ -n "$devices" ]] || { echo "no available iPhone simulators" >&2; exit 1; }
newest_rt=$(head -n1 <<<"$devices" | cut -f1)

for p in "${patterns[@]}"; do
    match=$(awk -F'\t' -v rt="$newest_rt" '$1 == rt' <<<"$devices" \
        | awk -F'\t' -v p="$p" '$2 ~ p' | head -n1)
    if [[ -n "$match" ]]; then
        echo "Using $(cut -f2 <<<"$match") on ${newest_rt##*.}" >&2
        cut -f3 <<<"$match"
        exit 0
    fi
done

echo "no $size iPhone found on $newest_rt; available:" >&2
cut -f2 <<<"$devices" >&2
exit 1

#!/bin/sh
# Poll Akai's firmware download page for the newest MPC One (Gen1) update image.
# Writes pins/oem.txt with version + URL; prints NEW when the pin changed.
set -eu
cd "$(dirname "$0")/.."
# Akai's firmware page is a Gatsby SPA; its page-data.json carries the CDN links.
PAGE=https://www.akaipro.com/page-data/downloads-and-support/downloads/firmware/mpc/page-data.json
mkdir -p pins
url=$(curl -fsSL -A 'Mozilla/5.0' "$PAGE" | grep -oE 'https://cdn\.inmusicbrands\.com[^"]+MPC-[0-9.]+-Gen1-update\.img' | sort -V | tail -1)
[ -n "$url" ] || { echo "no Gen1 image link on $PAGE" >&2; exit 1; }
ver=$(printf '%s' "$url" | sed -E 's/.*MPC-([0-9.]+)-Gen1.*/\1/')
old=$(sed -n 's/^version=//p' pins/oem.txt 2>/dev/null || true)
printf 'version=%s\nurl=%s\n' "$ver" "$url" > pins/oem.txt
if [ "$ver" != "$old" ]; then echo "NEW $ver (was ${old:-none}) -> pins/oem.txt"; else echo "unchanged $ver"; fi
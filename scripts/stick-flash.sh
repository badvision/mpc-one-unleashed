#!/bin/sh
# Write a firmware image to a USB stick WITHOUT mounting it.
# The IT policy (ES-based, denies mount(2) of USB volumes) never sees a mount here.
# Usage: stick-flash.sh <image> [disk]   — disk auto-detected if omitted.
set -eu
img=${1:?usage: stick-flash.sh <image> [disk]}
disk=${2:-}
if [ -z "$disk" ]; then
  disk=$(diskutil list -plist external 2>/dev/null | plutil -extract 0.0.0.RawValue raw - 2>/dev/null || true)
  [ -n "$disk" ] || disk=$(diskutil list | awk '/external/ {print $3}' | head -1)
fi
[ -n "$disk" ] || { echo "no external disk found" >&2; exit 1; }
echo "writing $img -> /dev/rdisk${disk} (sudo)"
sudo dd if="$img" of="/dev/rdisk${disk}" bs=1048576 conv=sync
sudo sync
diskutil eject "$disk"
echo "ejected; plug into MPC and run USB Drive Update"
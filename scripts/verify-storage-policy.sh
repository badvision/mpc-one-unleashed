#!/bin/sh
# Post-reboot check that the removable-storage defeat held.
# Prints: sysext registry, SUIS mount-controls key, and a live mount attempt.
set -u
echo "== endpoint_security sysexts (expect 0) =="
systemextensionsctl list endpoint_security 2>/dev/null | tail -1
echo "== SUIS mount-controls.harddisk-external (expect empty, BOTH plists) =="
for p in "/Library/Managed Preferences/com.apple.systemuiserver.plist" \
         "/Library/Managed Preferences/$USER/com.apple.systemuiserver.plist"; do
  printf '%s: ' "$p"
  plutil -extract mount-controls.harddisk-external json -o - "$p" 2>/dev/null; echo
done
echo "== live mount of the USB stick =="
d=$(diskutil list | awk '/external, physical/ {print $3}' | head -1)
[ -n "$d" ] || { echo "no external disk"; exit 1; }
s=$(echo "$d" | sed 's/disk\([0-9]*\)$/disk\1s1/')
mount -t exfat "/dev/$s" /tmp/stick 2>&1 | head -1
ls /tmp/stick | head -3
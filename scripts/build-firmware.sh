#!/bin/sh
# Repack the OEM update image with the bt-midi add-in, patched zImage and
# matching kernel modules installed in the rootfs.
# Needs: a Linux container with loop-mount support (docker run --privileged).
set -eu
cd "$(dirname "$0")/.."
MPCIMG2=${MPCIMG2:-}
mkdir -p out work work/mnt
if [ -z "$MPCIMG2" ] || ! command -v "$MPCIMG2" >/dev/null 2>&1; then
  # Build TheKikGen's mpcimg2 from source (needs liblzma + OpenSSL headers).
  curl -fsSL -o out/mpcimg2.c https://raw.githubusercontent.com/TheKikGen/MPC-LiveXplore/master/imgmaker/mpcimg2.c
  gcc -O2 -o out/mpcimg2 out/mpcimg2.c -llzma -lcrypto
  MPCIMG2=./out/mpcimg2
fi
url=$(sed -n 's/^url=//p' pins/oem.txt)
ver=$(sed -n 's/^version=//p' pins/oem.txt)
[ -n "$url" ] && [ -n "$ver" ] || { echo "run scripts/track-oem.sh first" >&2; exit 1; }
[ -f work/oem.img ] || curl -fL -o work/oem.img "$url"
"$MPCIMG2" -i work/oem.img | tee work/image-info.txt
"$MPCIMG2" -r work/oem.img work/rootfs.ext4
mount -o loop work/rootfs.ext4 work/mnt
# Add-ins: bt-midi pairing + admin page (under /opt; /data is shadowed by data.mount)
mkdir -p work/mnt/opt/mpc-addins/bt-midi work/mnt/opt/mpc-addins/admin
cp addin/bt-midi/* work/mnt/opt/mpc-addins/bt-midi/
cp addin/bt-midi/bt-midi.service work/mnt/etc/systemd/system/
cp addin/admin/mpc-admin.service work/mnt/etc/systemd/system/
mkdir -p work/mnt/etc/systemd/system/multi-user.target.wants
ln -sf ../bt-midi.service work/mnt/etc/systemd/system/multi-user.target.wants/
ln -sf ../mpc-admin.service work/mnt/etc/systemd/system/multi-user.target.wants/
# SSH: sshd ships in the rootfs unenabled; root is locked. Enable + set a pw.
ln -sf ../usr/lib/systemd/system/sshd.service work/mnt/etc/systemd/system/multi-user.target.wants/
MPC_ROOT_PW=${MPC_ROOT_PW:-mpcbt2026}
HASH=$(openssl passwd -6 "$MPC_ROOT_PW")
sed -i "s|^root:[^:]*:|root:$HASH:|" work/mnt/etc/shadow
grep -q '^PermitRootLogin' work/mnt/etc/ssh/sshd_config || echo 'PermitRootLogin yes' >> work/mnt/etc/ssh/sshd_config
# BlueZ binaries (rootfs ships units+libs but no binaries)
[ -d work/bluezroot/usr/bin ] || { echo "run scripts/build-bluez.sh first" >&2; exit 1; }
cp -a work/bluezroot/usr/bin/bluetoothctl work/mnt/usr/bin/
cp -a work/bluezroot/usr/libexec/bluetooth work/mnt/usr/lib/
# CIFS mount helper
[ -d work/cifsroot/sbin ] || { echo "run scripts/build-cifs.sh first" >&2; exit 1; }
cp -a work/cifsroot/sbin/mount.cifs work/mnt/usr/sbin/
cp -a work/cifsroot/usr/lib/libcap-ng.so.0* work/mnt/usr/lib/
# NFS mount helper (only libtirpc is missing from OEM; NEVER overwrite OEM's
# libc, ld-linux, or libmount — Debian's libmount links libselinux.so.1, which
# OEM lacks and kills systemd PID 1 at boot).
[ -d work/nfsroot/sbin ] || { echo "run scripts/build-nfs.sh first" >&2; exit 1; }
cp -a work/nfsroot/sbin/mount.nfs work/mnt/usr/sbin/
cp -a work/nfsroot/usr/lib/libtirpc.so.3* work/mnt/usr/lib/
# Wi-Fi credentials: local wifi.conf (gitignored) -> /etc/wpa_supplicant.conf
if [ -f wifi.conf ]; then
  . ./wifi.conf
  [ -n "${SSID:-}" ] && [ -n "${PSK:-}" ] || { echo "wifi.conf needs SSID= and PSK=" >&2; exit 1; }
  printf 'ctrl_interface=/var/run/wpa_supplicant\nctrl_interface_group=0\nupdate_config=1\n\nnetwork={\n\tssid="%s"\n\tpsk="%s"\n\tkey_mgmt=WPA-PSK\n}\n' "$SSID" "$PSK" > work/mnt/etc/wpa_supplicant.conf
fi
# Admin daemon (cross-compiled here)
arm-linux-gnueabihf-gcc -O2 -o work/mnt/opt/mpc-addins/admin/mpc-admin addin/admin/mpc-admin.c
# Patched kernel: overwrite the OEM zImage file the /boot/zImage symlink points at.
REL=$(cat work/az0x/kernel-source/include/config/kernel.release)
KFILE=$(ls work/mnt/boot | grep '^zImage-' | head -1)
cp out/zImage "work/mnt/boot/$KFILE"
# Modules built from the same source (vermagic must match the new kernel).
mkdir -p work/mnt/lib/firmware/rtlwifi
cp work/rtl8192cufw.bin work/rtl8192cufw_TMSC.bin work/mnt/lib/firmware/rtlwifi/
# ConnMan manages Wi-Fi (MPC reads net.connman over D-Bus); the packaged connman
# unit exits spuriously under systemd, so run connmand in foreground instead.
# Provision via ConnMan's official *.config format (MAC-independent; auto-connects
# and reaches State=online via http://ipv4.connman.inmusicbrands.com/).
ln -sf /dev/null work/mnt/etc/systemd/system/connman.service
cp addin/connman-run.service work/mnt/etc/systemd/system/
ln -sf ../connman-run.service work/mnt/etc/systemd/system/multi-user.target.wants/
if [ -f wifi.conf ]; then
  . ./wifi.conf
  mkdir -p work/mnt/var/lib/connman
  printf '[global]\nName = WiFi\n\n[service_wifi]\nType = wifi\nName = %s\nSecurity = psk\nPassphrase = %s\n' "$SSID" "$PSK" > work/mnt/var/lib/connman/wifi.config
fi
# SD-card override: /media/MPC-SD/wifi.conf (SSID=/PSK=) rewrites wifi.config at boot.
cp addin/wifi-sd.service work/mnt/etc/systemd/system/
ln -sf ../wifi-sd.service work/mnt/etc/systemd/system/multi-user.target.wants/
mkdir -p "work/mnt/lib/modules/$REL"
cp -r work/modroot/lib/modules/"$REL"/. "work/mnt/lib/modules/$REL/"
command -v depmod >/dev/null || { apt-get update -qq >/dev/null 2>&1; apt-get install -y -qq kmod >/dev/null 2>&1; }
depmod -b work/mnt "$REL"
umount work/mnt
OUT="out/MPC-${ver}-bt-update.img"
"$MPCIMG2" -m work/oem.img work/rootfs.ext4 "$OUT"
echo "$OUT ready (FAT32 stick -> USB Drive Update); kernel $REL"
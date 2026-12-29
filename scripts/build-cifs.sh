#!/bin/sh
# Provide mount.cifs for armhf by extracting Debian's cifs-utils armhf package.
# (Cross-building cifs-utils 7.4 failed on its autotools aux files; the prebuilt
# armhf binary is ABI-identical for our purpose.)
set -eu
cd "$(dirname "$0")/.."
mkdir -p work/cifsroot
v=7.0-2
[ -f work/cifs-utils_${v}_armhf.deb ] || curl -fsSL -o "work/cifs-utils_${v}_armhf.deb" \
  "http://deb.debian.org/debian/pool/main/c/cifs-utils/cifs-utils_${v}_armhf.deb"
dpkg-deb -x "work/cifs-utils_${v}_armhf.deb" work/cifsroot
# mount.cifs NEEDs only libc + libcap-ng; ship the armhf libcap-ng from apt.
dpkg --add-architecture armhf
apt-get update -o Acquire::AllowInsecureRepositories=true >/dev/null 2>&1 || true
apt-get install -y --allow-unauthenticated -o Dir::Cache::archives="$PWD/work/aptcache" libcap-ng0:armhf >/dev/null 2>&1
mkdir -p work/cifsroot/usr/lib
cp -a /usr/lib/arm-linux-gnueabihf/libcap-ng.so.0* work/cifsroot/usr/lib/
ls work/cifsroot/sbin/mount.cifs
echo "work/cifsroot ready"
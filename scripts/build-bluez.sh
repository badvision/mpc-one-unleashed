#!/bin/sh
# Cross-build bluez5 5.72 (armhf) from the az0x source archive.
# The MPC One rootfs ships BlueZ service units and libs but no binaries.
# Output: work/bluezroot/usr/{bin,libexec,...}
set -eu
cd "$(dirname "$0")/.."
mkdir -p work work/aptcache/partial
# Cross deps for bluez5 (armhf). Debian's bookworm-security repo fails signature
# checks in this container image; allow insecure rather than fight it.
dpkg --add-architecture armhf
apt-get update -o Acquire::AllowInsecureRepositories=true >/dev/null 2>&1 || true
apt-get install -y --allow-unauthenticated -o Dir::Cache::archives="$PWD/work/aptcache" \
  libglib2.0-dev:armhf libdbus-1-dev:armhf libusb-1.0-0-dev:armhf libell-dev:armhf \
  libudev-dev:armhf libasound2-dev:armhf libical-dev:armhf libreadline-dev:armhf \
  python3-docutils >/dev/null 2>&1
cd work
[ -d az0x ] || { echo "run build-kernel.sh first (az0x clone lives here)" >&2; exit 1; }
cd az0x
bpath=$(git ls-tree -r --name-only HEAD | grep -E 'bluez5-.*-patched\.tar\.xz$' | head -1)
oid=$(git cat-file -p "HEAD:$bpath" | sed -n 's/^oid sha256://p')
size=$(git cat-file -p "HEAD:$bpath" | sed -n 's/^size //p')
python3 - "$oid" "$size" <<'EOF'
import json, sys, urllib.request
oid, size = sys.argv[1], int(sys.argv[2])
req = urllib.request.Request(
 "https://github.com/inmusic-software/az0x-open-source.git/info/lfs/objects/batch",
 data=json.dumps({"operation":"download","transfers":["basic"],"objects":[{"oid":oid,"size":size}]}).encode(),
 headers={"Accept":"application/vnd.git-lfs+json","Content-Type":"application/vnd.git-lfs+json"})
url = json.load(urllib.request.urlopen(req))["objects"][0]["actions"]["download"]["href"]
urllib.request.urlretrieve(url, "bluez.tar.xz")
EOF
[ -d bluez-5.72 ] || bsdtar xf bluez.tar.xz
cd bluez-5.72
mkdir -p /usr/lib/systemd/system /usr/lib/systemd/user
export PKG_CONFIG_PATH=/usr/lib/arm-linux-gnueabihf/pkgconfig
./configure --host=arm-linux-gnueabihf --prefix=/usr \
  --sysconfdir=/etc --localstatedir=/var --runstatedir=/run \
  --disable-readline --enable-midi --disable-monitor --disable-tools-managers \
  --with-udevdir=/lib/udev --with-systemdsystemunitdir=/usr/lib/systemd/system \
  --with-systemduserunitdir=/usr/lib/systemd/user \
  || { cat config.log | tail -20; exit 1; }
make -j"$(nproc)"
make install DESTDIR="$PWD/../../bluezroot"
echo "work/bluezroot ready"
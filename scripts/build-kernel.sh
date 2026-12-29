#!/bin/sh
# Cross-build the patched Gen1 kernel (az01_defconfig + CONFIG_BT_HCIBTUSB).
# Needs: arm-linux-gnueabihf-gcc, python3, ~2 GB disk. Output: out/zImage
set -eu
cd "$(dirname "$0")/.."
mkdir -p out work
ver=$(sed -n 's/^version=//p' pins/oem.txt)
[ -n "$ver" ] || { echo "run scripts/track-oem.sh first" >&2; exit 1; }
cd work
[ -d az0x ] || git clone --depth 1 --filter=blob:none --sparse https://github.com/inmusic-software/az0x-open-source.git az0x
cd az0x
# az0x publishes one branch per OS release; fall back to the newest published one.
git fetch --depth 1 origin "mpc-g1/$ver" 2>/dev/null || git fetch --depth 1 origin "$(git ls-remote --heads origin 'refs/heads/mpc-g1/*' | sed 's/.*refs\/heads\///' | sort -V | tail -1)"
git checkout -q FETCH_HEAD
kpath=$(git ls-tree -r --name-only HEAD | grep -E 'arm-poky-linux-gnueabi/linux-az01-.*-patched\.tar\.xz$' | head -1)
[ -n "$kpath" ] || { echo "no az01 kernel archive on this branch" >&2; exit 1; }
oid=$(git cat-file -p "HEAD:$kpath" | sed -n 's/^oid sha256://p')
size=$(git cat-file -p "HEAD:$kpath" | sed -n 's/^size //p')
python3 - "$oid" "$size" <<'EOF'
import json, sys, urllib.request
oid, size = sys.argv[1], int(sys.argv[2])
req = urllib.request.Request(
 "https://github.com/inmusic-software/az0x-open-source.git/info/lfs/objects/batch",
 data=json.dumps({"operation":"download","transfers":["basic"],"objects":[{"oid":oid,"size":size}]}).encode(),
 headers={"Accept":"application/vnd.git-lfs+json","Content-Type":"application/vnd.git-lfs+json"})
url = json.load(urllib.request.urlopen(req))["objects"][0]["actions"]["download"]["href"]
urllib.request.urlretrieve(url, "kernel.tar.xz")
EOF
# GNU tar fails on a directory-rename entry in this archive; bsdtar handles it.
[ -d kernel-source ] || bsdtar xf kernel.tar.xz
cd kernel-source
grep -q CONFIG_BT_HCIBTUSB arch/arm/configs/az01_defconfig || patch -p1 < ../../../patches/bt-usb-defconfig.patch
make ARCH=arm CROSS_COMPILE=arm-linux-gnueabihf- az01_defconfig
make ARCH=arm CROSS_COMPILE=arm-linux-gnueabihf- -j"$(nproc)" zImage
cp arch/arm/boot/zImage ../../../out/zImage
make ARCH=arm CROSS_COMPILE=arm-linux-gnueabihf- -j"$(nproc)" modules
rm -rf ../../../work/modroot
make ARCH=arm CROSS_COMPILE=arm-linux-gnueabihf- INSTALL_MOD_PATH=../../../work/modroot modules_install
echo "out/zImage + work/modroot built"
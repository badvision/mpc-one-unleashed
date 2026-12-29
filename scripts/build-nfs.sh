#!/bin/sh
# Provide mount.nfs for armhf from Debian's nfs-common armhf package (the client
# tools live in nfs-common, under the nfs-utils source dir), plus any shared libs
# mount.nfs NEEDs that the MPC rootfs lacks.
set -eu
cd "$(dirname "$0")/.."
mkdir -p work/nfsroot/sbin work/nfsroot/usr/lib
v=2.6.2-4+deb12u1
[ -f "work/nfs-common_${v}_armhf.deb" ] || curl -fsSL -o "work/nfs-common_${v}_armhf.deb" \
  "http://deb.debian.org/debian/pool/main/n/nfs-utils/nfs-common_${v}_armhf.deb"
dpkg --add-architecture armhf
apt-get update -o Acquire::AllowInsecureRepositories=true >/dev/null 2>&1 || true
apt-get install -y --allow-unauthenticated -o Dir::Cache::archives="$PWD/work/aptcache" libtirpc3:armhf libmount1:armhf >/dev/null 2>&1
dpkg-deb -x "work/nfs-common_${v}_armhf.deb" work/nfsroot
cp -a work/nfsroot/sbin/mount.nfs work/nfsroot/sbin/ 2>/dev/null || true
mount -o loop,ro work/rootfs.ext4 /mnt
have=$(ls /mnt/usr/lib /mnt/lib 2>/dev/null)
umount /mnt
for lib in $(arm-linux-gnueabihf-readelf -d work/nfsroot/sbin/mount.nfs | sed -n 's/.*Shared library: \[\(.*\)\]/\1/p'); do
  case " $have " in *" $lib "*) continue;; esac
  cp -a /usr/lib/arm-linux-gnueabihf/"$lib"* work/nfsroot/usr/lib/ 2>/dev/null || true
done
ls work/nfsroot/sbin/mount.nfs
echo "work/nfsroot ready"
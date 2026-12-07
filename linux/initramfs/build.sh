#!/usr/bin/env bash
# Build the probe initramfs (lz4 legacy cpio: lk concatenates it after the lz4-legacy vendor ramdisk, and the kernel decoder stops at a gzip member) on this Linux computer, then pack it with mkimg.sh:
#   linux/initramfs/build.sh            -> linux/work/img/probe-initramfs.cpio.gz
#   linux/tools/mkimg.sh init_boot linux/work/img/probe-initramfs.cpio.gz linux/work/img/init_boot_probe.img
# Needs: aarch64-linux-gnu-gcc (static), an arm64 busybox-static binary (fetched from Ubuntu ports).
set -Eeuo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
W=$HERE/../work/initramfs
OUT=$HERE/../work/img
rm -rf "$W/root" && mkdir -p "$W/root/bin" "$OUT"

BB=$W/busybox.arm64
if [ ! -x "$BB" ]; then
  cd "$W"
  # Linux port: fetch busybox-static:arm64 from Ubuntu ports (noble, as in the VM recipe) through a private apt state
  # under linux/work, so the host's own apt sources and dpkg architectures stay untouched. BUSYBOX_DEB=<file> skips it.
  if [ -n "${BUSYBOX_DEB:-}" ]; then cp "$BUSYBOX_DEB" .
  else
    KR=/usr/share/keyrings/ubuntu-archive-keyring.gpg
    [ -s "$KR" ] || { echo "no $KR (sudo apt install ubuntu-keyring), or set BUSYBOX_DEB=<busybox-static_*_arm64.deb>" >&2; exit 1; }
    A=$W/apt-arm64; mkdir -p "$A/etc/apt.conf.d" "$A/etc/preferences.d" "$A/etc/sources.list.d" "$A/lists/partial" "$A/cache/archives/partial"
    : > "$A/status"
    echo "deb [arch=arm64 signed-by=$KR] http://ports.ubuntu.com/ubuntu-ports noble main universe" > "$A/etc/sources.list"
    AO=(-o Dir::Etc="$A/etc" -o Dir::State::Lists="$A/lists" -o Dir::State::status="$A/status" -o Dir::Cache="$A/cache"
        -o APT::Architecture=arm64 -o APT::Architectures::=arm64 -o Debug::NoLocking=1)
    apt-get "${AO[@]}" -qq update && apt-get "${AO[@]}" download busybox-static:arm64 \
      || { echo "could not download busybox-static:arm64 from ports.ubuntu.com" >&2; exit 1; }
  fi
  dpkg-deb -x busybox-static_*_arm64.deb bbx && cp bbx/usr/bin/busybox "$BB" && rm -rf bbx busybox-static_*_arm64.deb
fi
file "$BB" | grep -q 'ARM aarch64.*statically linked' || { echo "busybox is not static arm64" >&2; exit 1; }

cp "$BB" "$W/root/bin/busybox"
aarch64-linux-gnu-gcc -static -Os -s -o "$W/root/bin/rebootbl" "$HERE/rebootbl.c"
install -m 0755 "$HERE/init" "$W/root/init"
(cd "$W/root" && find . | LC_ALL=C sort | cpio -o -H newc --owner=0:0 --quiet | lz4 -l -12 --favor-decSpeed) > "$OUT/probe-initramfs.cpio.lz4"
ls -l "$OUT/probe-initramfs.cpio.lz4"

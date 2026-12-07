#!/usr/bin/env bash
# Linux port: read-only check of this computer for the cluster scripts. Changes nothing, talks to no phone.
#
#   scripts/host-check.sh            # every area
#   scripts/host-check.sh phone      # only: phone (route D / phone.sh / farm), builds (route B/E images), arm64, usb
#
# Prints MISSING lines and one `sudo apt install ...` line for everything apt can provide.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
AREA=${1:-all}
miss=0 pkgs=()
ok()   { printf '  [ OK ] %s\n' "$*"; }
bad()  { printf '  [MISS] %s\n' "$*"; miss=$((miss + 1)); }
note() { printf '  [NOTE] %s\n' "$*"; }
# need CMD PACKAGE (PACKAGE "-" = not in apt; then a hint follows)
need() {
  local c=$1 p=$2; shift 2
  if command -v "$c" >/dev/null 2>&1; then ok "$c ($(command -v "$c"))"
  else bad "$c${*:+ - $*}"; [ "$p" != - ] && pkgs+=("$p"); fi
}
area() { [ "$AREA" = all ] || [ "$AREA" = "$1" ]; }

echo "host: $(. /etc/os-release 2>/dev/null; echo "${PRETTY_NAME:-?}") $(uname -m)"

if area phone; then
  echo "== phone: route_d.sh, downgrade/upgrade.sh, phone.sh, farm.py/bench.py, linux_b.sh (host side)"
  need adb adb; need fastboot fastboot
  for c in python3:python3 sqlite3:sqlite3 zstd:zstd unzip:unzip ssh:openssh-client nc:netcat-openbsd \
           ping:iputils-ping ip:iproute2 timeout:coreutils sha256sum:coreutils od:coreutils lz4:lz4; do need "${c%%:*}" "${c#*:}"; done
  if nc -h 2>&1 | grep -q OpenBSD; then ok "nc is OpenBSD netcat (-z -w)"; else note "nc is not OpenBSD netcat: linux_b.sh expects its -z/-w behaviour (apt install netcat-openbsd)"; fi
  if [ -x "$ROOT/.venv/bin/python" ] && "$ROOT/.venv/bin/python" -c 'import textual' 2>/dev/null; then ok ".venv with textual"
  else bad ".venv with textual: python3 -m venv .venv && .venv/bin/pip install -r requirements-dev.txt -r vegas-freedom/requirements.txt"; pkgs+=(python3-venv); fi
fi

if area builds; then
  echo "== builds: kernel, chooser/initramfs, boot images, Debian image (linux/README.md, LINUX.md)"
  need aarch64-linux-gnu-gcc gcc-aarch64-linux-gnu; need cpio cpio; need file file
  need mkbootimg mkbootimg; need unpack_bootimg mkbootimg
  need avbtool - "not in apt: AOSP external/avb avbtool.py on PATH (LINUX.md)"
  need img2simg android-sdk-libsparse-utils; need simg2img android-sdk-libsparse-utils
  need fsck.erofs erofs-utils; need mkfs.ext4 e2fsprogs; need mmdebstrap mmdebstrap; need depmod kmod
  need pahole dwarves; need repo repo; need bc bc; need bison bison; need flex flex
  for c in libssl-dev libelf-dev; do dpkg -s "$c" >/dev/null 2>&1 && ok "$c" || { bad "$c"; pkgs+=("$c"); }; done
  [ -s /usr/share/keyrings/ubuntu-archive-keyring.gpg ] && ok "ubuntu-archive-keyring (busybox:arm64 for initramfs/build.sh)" \
    || { bad "ubuntu-archive-keyring.gpg (or set BUSYBOX_DEB for linux/initramfs/build.sh)"; pkgs+=(ubuntu-keyring); }
  [ -s /usr/share/keyrings/debian-archive-keyring.gpg ] && ok "debian-archive-keyring (mmdebstrap trixie: Debian image, vegas-deb.sh)" \
    || { bad "debian-archive-keyring.gpg (mmdebstrap cannot verify Debian trixie without it)"; pkgs+=(debian-archive-keyring); }
  note "lpunpack is not packaged: linux/host/lpextract.sh does its job on a super dump"
fi

if area arm64; then
  echo "== arm64: Debian image (mmdebstrap arm64) and linux/host/vegas-deb.sh (the former vegas-deb VM)"
  if [ "$(uname -m)" = aarch64 ]; then ok "native arm64"
  elif [ -e /proc/sys/fs/binfmt_misc/qemu-aarch64 ]; then ok "qemu-aarch64 binfmt handler"
  else bad "qemu-aarch64 binfmt handler (arm64 programs on this $(uname -m) computer)"; pkgs+=(qemu-user-binfmt arch-test); fi
  need unshare util-linux; need chroot coreutils
  [ -x "${VEGAS_DEB_DIR:-/var/tmp/vegas-deb}/bin/sh" ] && ok "vegas-deb chroot at ${VEGAS_DEB_DIR:-/var/tmp/vegas-deb}" \
    || note "no vegas-deb chroot yet (only for wvkbd and the UI tests): linux/host/vegas-deb.sh create"
fi

if area usb; then
  echo "== usb: permissions and the phone's Debian gadget"
  if ls /etc/udev/rules.d/*android* /lib/udev/rules.d/*android* /usr/lib/udev/rules.d/*android* >/dev/null 2>&1; then ok "Android udev rules (adb/fastboot without root)"
  else bad "Android udev rules"; pkgs+=(android-sdk-platform-tools-common); fi
  if [ -f /etc/udev/rules.d/70-vegas-gadget.rules ]; then ok "70-vegas-gadget.rules (ModemManager ignores the phone's serial console)"
  elif systemctl is-active --quiet ModemManager 2>/dev/null; then
    bad "ModemManager runs and 70-vegas-gadget.rules is not installed: sudo install -m 644 linux/host/70-vegas-gadget.rules /etc/udev/rules.d/ && sudo udevadm control --reload"
  else ok "ModemManager not running"; fi
  if systemctl is-active --quiet NetworkManager 2>/dev/null; then ok "NetworkManager: takes a DHCP lease on the phone's USB network (172.16.42.2) by itself"
  else note "no NetworkManager: get a DHCP lease on the phone's USB interface yourself (networkctl / dhclient), or use its IPv6 link-local address"; fi
fi

echo
if (( miss == 0 )); then echo "all present"
else
  echo "$miss missing"
  if (( ${#pkgs[@]} )); then printf 'sudo apt install'; printf ' %s' $(printf '%s\n' "${pkgs[@]}" | sort -u); echo; fi
fi

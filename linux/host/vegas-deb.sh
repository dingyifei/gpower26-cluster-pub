#!/usr/bin/env bash
# Linux port: stands in for the Mac setup's OrbStack arm64 VM "vegas-deb". A Debian trixie arm64 chroot, run under
# qemu-user (binfmt_misc) on an x86_64 computer and natively on an arm64 one. The repo is bind-mounted at the same
# path, so `orb -m vegas-deb CMD` becomes `linux/host/vegas-deb.sh run CMD` (run it from inside the repo).
#
#   linux/host/vegas-deb.sh create         # once, with sudo: mmdebstrap into $VEGAS_DEB_DIR with build/test packages
#   linux/host/vegas-deb.sh run CMD ...    # CMD inside, in the current directory, as you (orb -m vegas-deb CMD)
#   linux/host/vegas-deb.sh sudo CMD ...   # CMD inside as root                       (orb -m vegas-deb sudo CMD)
#   linux/host/vegas-deb.sh shell          # interactive shell inside
#
# Env: VEGAS_DEB_DIR (default /var/tmp/vegas-deb), VEGAS_DEB_EXTRA (extra packages for create, comma separated).
# Needs: sudo, mmdebstrap, util-linux (unshare), and on a non-arm64 computer qemu-user-binfmt (+ arch-test).
# Each run gets its own mount namespace: /proc, /sys, /dev, /tmp and the repo are mounted for that run only and
# disappear when it ends. Nothing on the host is changed except $VEGAS_DEB_DIR.
set -Eeuo pipefail
HERE=$(cd "$(dirname "$0")" && pwd); REPO=$(cd "$HERE/../.." && pwd)
D=${VEGAS_DEB_DIR:-/var/tmp/vegas-deb}
# wvkbd build deps (linux/ui-src/wvkbd/build.sh) + what the UI test suites and vegasdisk-test.sh use
PKGS=build-essential,pkg-config,libwayland-dev,libwayland-bin,libxkbcommon-dev,libpango1.0-dev,libcairo2-dev,dpkg-dev
PKGS+=,python3,python3-pytest,python3-pytest-asyncio,python3-textual,python3-evdev,f2fs-tools,dmsetup,tmux,file,ca-certificates
[ -n "${VEGAS_DEB_EXTRA:-}" ] && PKGS+=",$VEGAS_DEB_EXTRA"

usage() { sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'; exit 2; }
need_binfmt() {
  [ "$(uname -m)" = aarch64 ] && return 0
  [ -e /proc/sys/fs/binfmt_misc/qemu-aarch64 ] && return 0
  echo "no qemu-aarch64 binfmt handler: sudo apt install qemu-user-binfmt arch-test" >&2; exit 1
}
enter() {  # $1 = uid:gid inside the chroot, then the command
  local who=$1; shift
  [ -x "$D/bin/sh" ] || { echo "no chroot at $D: run '$0 create' first" >&2; exit 1; }
  case $PWD/ in "$REPO"/*) ;; *) echo "run it from inside the repo ($REPO): only the repo is visible in the chroot" >&2; exit 1 ;; esac
  need_binfmt
  sudo unshare --mount --propagation private -- /bin/sh -euc '
    D=$1 REPO=$2 CWD=$3 WHO=$4 TERMV=$5; shift 5
    mount -t proc proc "$D/proc"
    mount --rbind /sys "$D/sys"; mount --rbind /dev "$D/dev"
    mount -t tmpfs -o mode=1777 tmpfs "$D/tmp"
    mkdir -p "$D$REPO"; mount --rbind "$REPO" "$D$REPO"
    cp /etc/resolv.conf "$D/etc/resolv.conf" 2>/dev/null || true
    exec chroot --userspec="$WHO" "$D" /usr/bin/env -i HOME=/tmp TERM="$TERMV" LANG=C.UTF-8 \
      PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
      /bin/sh -c '"'"'cd "$0" && exec "$@"'"'"' "$CWD" "$@"
  ' sh "$D" "$REPO" "$PWD" "$who" "${TERM:-dumb}" "$@"
}

case ${1:-} in
  create)
    [ -e "$D" ] && { echo "$D exists already (remove it to rebuild)" >&2; exit 1; }
    need_binfmt
    command -v mmdebstrap >/dev/null || { echo "mmdebstrap missing: sudo apt install mmdebstrap" >&2; exit 1; }
    # Linux port: an Ubuntu host's apt does not trust Debian's archive keys (NO_PUBKEY): use debian-archive-keyring's
    KR=(); [ -s /usr/share/keyrings/debian-archive-keyring.gpg ] && KR=(--keyring=/usr/share/keyrings/debian-archive-keyring.gpg)
    sudo mmdebstrap --variant=apt --architectures=arm64 "${KR[@]}" --include="$PKGS" trixie "$D" http://deb.debian.org/debian
    echo "vegas-deb chroot ready at $D ($(sudo du -sh "$D" | cut -f1))" ;;
  run)   shift; [ $# -gt 0 ] || usage; enter "$(id -u):$(id -g)" "$@" ;;
  sudo)  shift; [ $# -gt 0 ] || usage; enter 0:0 "$@" ;;
  shell) enter "$(id -u):$(id -g)" /bin/bash ;;
  *) usage ;;
esac

#!/usr/bin/env bash
# Linux port: bring up the phone's USB network (NCM gadget "vegas Debian" / "route-B probe") as 172.16.42.2/24 on a
# computer where no NetworkManager or systemd-networkd brings it up and takes the DHCP lease (macOS did that by
# itself). The phone is 172.16.42.1 and its DHCP server only ever hands out .2, so a static .2 is the same address.
#
#   linux/host/usbnet-up.sh [interface]     # default: the interface whose USB product is the gadget's; asks for sudo
#
# The interface goes away whenever the phone reboots: run it again after each Linux boot of the phone.
set -euo pipefail
IF=${1:-}
if [ -z "$IF" ]; then
  for n in /sys/class/net/*; do
    p=$(cat "$n/device/../product" 2>/dev/null) || continue
    case $p in "vegas Debian"|"route-B probe") IF=${n##*/}; break ;; esac
  done
fi
[ -n "$IF" ] || { echo "no network interface of the phone's USB gadget (is the phone in its Linux branch?)" >&2; exit 1; }
[ "$(id -u)" = 0 ] || exec sudo "$0" "$IF"
ip link set "$IF" up
ip -4 addr show dev "$IF" | grep -q 'inet 172\.16\.42\.' || ip addr add 172.16.42.2/24 dev "$IF"
echo "$IF up: $(ip -4 -o addr show dev "$IF" | awk '{print $4}' | paste -sd' ' -); the phone is 172.16.42.1"

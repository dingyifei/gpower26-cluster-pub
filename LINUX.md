# Linux port

This directory is `gpower26-cluster-pub` (upstream commit `308a30f`) with its scripts ported from macOS to Linux,
so the whole repo runs from a Linux computer instead of a Mac. The original checkout next to it,
`../gpower26-cluster-pub`, is unchanged. The port is in [LINUX-PORT.patch](LINUX-PORT.patch) (`diff -ruN` against the
original), so it can be reapplied to a newer upstream. Route E fixes that are not about Linux sit on top of it, in
[ROUTE-E-FIXES.patch](ROUTE-E-FIXES.patch) (see [Fixes on top of the port](#fixes-on-top-of-the-port)). Ported
2026-11-26 on Ubuntu 26.04 x86_64.

To port a newer upstream checkout: `cd <checkout> && patch -p1 < .../LINUX-PORT.patch && chmod +x scripts/host-check.sh
linux/host/*.sh && patch -p1 < .../ROUTE-E-FIXES.patch`. A plain diff does not carry the executable bit of new files.
Leave out the fixes upstream already has.

Everything in `README.md`, `linux/README.md` and the docs still applies. Only the host side changes: read "Mac" as
"this computer", and use the replacements below for the two OrbStack VMs and the macOS commands.

## Set up the computer

```bash
scripts/host-check.sh                      # read-only: what is missing, per area, and one `sudo apt install ...` line
```

Packages (Ubuntu/Debian names):

```bash
sudo apt install adb fastboot android-sdk-platform-tools-common sqlite3 zstd unzip openssh-client netcat-openbsd \
  iputils-ping iproute2 lz4 cpio file python3-venv
# image and kernel builds (route B / end state E)
sudo apt install gcc-aarch64-linux-gnu mkbootimg android-sdk-libsparse-utils erofs-utils mmdebstrap dwarves repo \
  bc bison flex libssl-dev libelf-dev ubuntu-keyring debian-archive-keyring
# arm64 on an x86_64 computer (Debian image, vegas-deb chroot)
sudo apt install qemu-user-binfmt arch-test
```

Not in apt:
- **avbtool** (used by `linux/tools/mkimg.sh`): after the kernel source sync it is in
  `~/ack/prebuilts/kernel-build-tools/linux-x86/bin/avbtool` (an x86_64 binary): run `mkimg.sh` with
  `PATH=$HOME/ack/prebuilts/kernel-build-tools/linux-x86/bin:$PATH`. Otherwise AOSP's `avbtool.py`
  (`platform/external/avb`) saved as an executable `avbtool` on `PATH`.
- **lpunpack** (used in `linux/README.md` phase 0, step 1): use `linux/host/lpextract.sh <super.img> <name> [out]`
  instead. It reads the extents with the repo's own `lptool.py` and copies them with `dd`.

Python environment, as on the Mac:

```bash
python3 -m venv .venv && .venv/bin/pip install -r requirements-dev.txt -r vegas-freedom/requirements.txt
```

USB:
- adb/fastboot without root need the Android udev rules (`android-sdk-platform-tools-common`).
- If ModemManager runs, install the gadget rule. Otherwise ModemManager sends AT commands to the phone's serial
  console, which is a root shell:
  `sudo install -m 644 linux/host/70-vegas-gadget.rules /etc/udev/rules.d/ && sudo udevadm control --reload`

## The two VMs

| Mac (OrbStack) | Linux |
|---|---|
| `vegas-kbuild` (x86_64 Ubuntu 24.04): kernel, chooser, initramfs, propshim | **native** on an x86_64 computer: run the same commands without `orb -m vegas-kbuild` |
| `vegas-deb` (arm64 Debian trixie): Debian image | **native as root**: `sudo VEGAS_SERIAL=<serial> linux/debian/build.sh "$(cat ~/.ssh/id_ed25519.pub)"` (arm64 runs under qemu-user on x86_64) |
| `vegas-deb`: wvkbd keyboard build, UI test suites, `vegasdisk-test.sh` | **`linux/host/vegas-deb.sh`**: an arm64 trixie chroot. `create` once, then `run CMD` / `sudo CMD` / `shell` |

So `orb -m vegas-kbuild CMD` becomes `CMD`, and `orb -m vegas-deb [sudo] CMD` becomes
`linux/host/vegas-deb.sh run|sudo CMD`, except for `linux/debian/build.sh`, which runs as root on the host.

- `linux/initramfs/build.sh` downloads `busybox-static:arm64` from Ubuntu ports through a private apt state in
  `linux/work/initramfs/apt-arm64`. The host's apt sources and dpkg architectures are not touched. To use a
  `.deb` you already have instead, set `BUSYBOX_DEB=<file>`.
- The kernel recipe still expects `~/ack` and builds in `~/kout/<variant>`.

## Talking to the phone's Linux branch

macOS finds the "vegas Debian" network port with `networksetup` and brings it up by itself. On Linux:

- **Interface:** `linux_b.sh` finds it through sysfs: the network interface whose USB device's `product` is
  `vegas Debian` or `route-B probe`.
- **IPv4:** NetworkManager brings the interface up and takes the DHCP lease (`172.16.42.2`) by itself. Without
  NetworkManager or systemd-networkd the interface stays down. Run `linux/host/usbnet-up.sh` after each Linux boot
  of the phone; it sets `172.16.42.2/24` and asks for sudo. `linux_b.sh` prints this hint when it sees the
  interface without an address.
- **IPv6 link-local fallback:** as before, once the interface is up: `ip -6 addr`, then `ping -6 ff02::1%<if>`.
- **Serial console:** `/dev/ttyACM*` instead of `/dev/cu.usbmodem*`, for example `screen /dev/ttyACM0`.

## What changed

| File | Change |
|---|---|
| all scripts | `shasum -a 256` → `sha256sum` (same output and `-c` format); `stat -f %z` → `stat -c %s` |
| `scripts/linux_b.sh` | interface from sysfs (`networksetup` was macOS); `ip -6 addr` instead of `ifconfig`; `ping -6 -W` instead of `ping6` + a `perl` alarm, and `-W1` instead of `-t1` (`-t` is the TTL on Linux); `/dev/ttyACM*`; `od` instead of `xxd`; GNU tar without `--no-mac-metadata`; `printf %.0f` for the partition byte sum (mawk prints big numbers as floats); the lease hints; `VEGAS_SYSFS` for offline tests |
| `scripts/archive_backup.sh` | `tar --wildcards` (GNU tar matches extraction patterns literally); `apt` instead of `brew` in the message |
| `scripts/route_d.sh`, `phone.sh`, `bench.py`, `lib.sh` | messages and comments ("on the Mac" → "on this computer") |
| `linux/debian/build.sh` | runs as root on the host; checks for qemu binfmt on x86_64; installs the arm64 keyboard `.deb` and locks root from inside the arm64 root (`chroot`), because the host's dpkg and `passwd -R` can't handle a foreign architecture; gives `mmdebstrap` `--keyring` from `debian-archive-keyring` (an Ubuntu host's apt has no Debian keys: `NO_PUBKEY`, found on the first real build 2026-11-26; same in `linux/host/vegas-deb.sh`, and `scripts/host-check.sh` checks for it) |
| `linux/initramfs/build.sh` | private apt state for `busybox-static:arm64`, or `BUSYBOX_DEB` |
| `linux/ui-src/wvkbd/build.sh`, `linux/tools/vegasdisk-test.sh`, `tests/ui-seed/tests/run.sh` | `vegas-deb.sh` instead of `orb -m vegas-deb`; vegasdisk test can use a host build |
| `linux/kernel/build.sh` | native instead of a VM; the config report sorts with `LC_ALL=C` (with a desktop locale it showed `CONFIG_ELF_CORE` as moved in an identical config) |
| `linux/tools/{mkimg,extract_stock}.sh`, `propshim/build.sh`, `build_chooser.sh` | comments: native instead of a VM |
| new: `scripts/host-check.sh`, `linux/host/{vegas-deb.sh,lpextract.sh,usbnet-up.sh,70-vegas-gadget.rules}` | see above |

The other test scripts under `tests/ui-seed/` still say `orb -m vegas-deb ...` in their header comments. Read it as
`linux/host/vegas-deb.sh run|sudo ...`. The session tests need sway/tmux in the chroot
(`VEGAS_DEB_EXTRA=sway,foot,... linux/host/vegas-deb.sh create`).

## Fixes on top of the port

`ROUTE-E-FIXES.patch` (2026-11-26) holds three changes to route E that apply on the Mac as well. Single copies for an
upstream checkout: `../route-e-stages.patch`, `../route-e-lsh.patch` (applied to the Mac Studio's checkout: the first).

**1. Shared stage file.** Route D (`route_d.sh`, also `upgrade.sh`/`downgrade.sh`) and route E (`route_e.sh` = `linux_b.sh`)
record progress in the same `logs/<serial>/stages.json`, and `preflight`, `setup` and `root` are stage names in both.
After route D, a plain `route_e.sh <serial>` took those as done and skipped them. Skipping `preflight` meant the
missing unlock lk was only found at the `UNLOCK` prompt. Skipping `setup` and `root` would have left out the
post-unlock IMEI check and root.

- `scripts/lib.sh`: each stage entry records the route that wrote it.
- `scripts/linux_b.sh`: `lb_stage_status` counts a stage as done only if route E wrote it. Older entries have no route;
  `preflight`, `setup` and `root` among them count only if `logs/<serial>/linux_b.log` shows route E finishing them.
- `linux/README.md`: one line.

**2. Escape sequences from the probe shell.** The busybox shell behind the probe's telnetd asks the terminal for the
cursor position (`ESC[6n`). Route E printed that output (`summary.txt`), the terminal answered `ESC[87;5R` into
stdin, and the next `confirm` read it as part of the typed token (seen on the phone, 2026-11-26: "not confirmed
(typed '^[[87;5R^[[87;5RFLASH <serial>' ...)", nothing done). `lsh` now strips escape sequences from the telnet output.

**3. `--confirm` (pre-supplied tokens).** `route_e.sh <serial> --confirm "FLASH <serial>" [--confirm "UNLOCK <serial>"]`
answers those typed-token prompts by itself, the owner's go-ahead for that phone (as `route_d.sh --auto --confirm`).
Only `FLASH`/`UNLOCK` tokens for the serial being run are accepted (anything else stops the script before it touches a
device); a prompt for a token not given still asks; `manual` steps (keys, the phone's screen) still wait for a person.
Without `--confirm` nothing changes.

## What was verified

| Check | Result |
|---|---|
| `bash -n` on every shell script, `py_compile` on every Python script | pass (2026-11-26) |
| New Linux helpers in `linux_b.sh`, on a fake sysfs and fake `ip`/`ping` (`usb_product_if`, `acm_ports`, `ll_phone`) | pass |
| `lpextract.sh` on a synthetic super image and extent map | pass |
| `tar --wildcards` read of `*/SHA256SUMS` from a `.tar.zst` (the old form fails on GNU tar); `scripts/host-check.sh` on this computer | pass |
| `LINUX-PORT.patch`, then `ROUTE-E-FIXES.patch`, on a fresh copy of upstream `308a30f` reproduces this directory (code; the phone's data and binaries in `logs/`, `backups/`, `tools/`, `linux/work/` are local) | pass (2026-11-26) |
| Fix 2: on the probe output saved from the phone, 2 escape bytes before, 0 after, nothing else changed. Fix 3: 9 offline checks (pre-supplied token answers only its prompt, other tokens still ask, wrong typing refused, other phone's or other kind of token refused) and the real script refusing a token for another serial before any device access | pass |
| Fix 1 (stage file): `bash -n`; 15 offline checks of `lb_stage_status` and the route-tagged entries; a simulated plain run on route-D state runs `preflight`, `setup` and `root` (the old code skips them) | pass (here, and on the Mac with bash 3.2) |
| Phase 0 on this computer (2026-11-26): `~/ack` sync (`common/` at `9b2308ac0ad6`); `lpextract.sh` on a real `super` dump; `extract_stock.sh` (202 + 197 modules); `initramfs/build.sh` incl. the busybox download; `mkimg.sh` for `init_boot_probe.img`, `boot_4a.img`, `boot_4b.img` (`checkimg.py` OK); `kernel/build.sh stock` and `b` (~22 min each, full-LTO link); `modcrc.py` on both (399 modules, 18,683 imports, 0 mismatch, 0 missing); `btfdiff.sh` (0 changed or removed, 25 added) | pass. The images were then used by route E on the Mac Studio, and from 16:42 on this computer |
| Route E against the phone from this computer (2026-11-26): `fbcheck`, `root` (`reroot.sh` + `permroot.sh`), `probe-init-boot` (probe on the stock kernel: 186 modules, 0 failed; USB gadget, `usbnet-up.sh`, telnet, `rebootbl`) | pass |
| Route E end to end from this computer (2026-11-26, one phone): all 20 stages to end state E: `boot-4b` (Android on the kernel built here), `linux-shell`, `lp-create`, chooser images built here (`dry`, `linux`, `e`), `android-capture`, `propshim` + `linux/debian/build.sh` (arm64 under qemu-user, 7 min), `rootfs-flash`, `debian-boot` (SSH over USB, 0 failed units), `state-e`, `state-e-check` | pass |
| `vegas-deb.sh create`; `vegasdisk-test.sh`; the `/data` main root (`datadisk-*`); keyboard v2 (`wvkbd-vegas`) | **not run** yet |

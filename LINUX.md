# Linux port

This directory is `gpower26-cluster-pub` (upstream commit `25474d0`, the touch UI release of 2026-11-27) with its
scripts ported from macOS to Linux, so the whole repo runs from a Linux computer instead of a Mac. The port was made on
`308a30f` (`../../gpower26-cluster-linux`) and reapplied here on 2026-11-27: both patches applied with no fuzz, and
the result equals the old port except for the release's own touch UI files. Typed tokens are off by default here
(fix 4, [TOKENS-OFF.patch](TOKENS-OFF.patch)); fix 5 ([DEBIAN-BUILD-FIX.patch](DEBIAN-BUILD-FIX.patch)) makes the
Debian image build from a fresh clone. Fix 6 ([NEXTBOOT.patch](NEXTBOOT.patch)) boots Debian with no Vol-up after
`reboot vegas-debian`. Fix 7 ([WLAN-DBGLEVEL.patch](WLAN-DBGLEVEL.patch)) stops the Wi-Fi driver's info logging under
Debian. Fix 8 ([POWEROFF.patch](POWEROFF.patch)) boots Debian at the next power-on after a power-off from Debian.
Fix 9 ([SYSVIPC.patch](SYSVIPC.patch)) adds System V IPC (`shmget`, `semget`, `msgget`) to the kernel. The port is in [LINUX-PORT.patch](LINUX-PORT.patch) (`diff -ruN` against the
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

**4. Typed tokens off by default (2026-11-27, the owner's choice; [TOKENS-OFF.patch](TOKENS-OFF.patch)).** `confirm` in
`scripts/lib.sh` accepts a token that carries the serial the script was started on (`FLASH`, `UNLOCK`, `ERASE`,
`DOWNGRADE`, `FLASHFW`, `UPGRADE` + `<serial>`) and logs `::confirmed <token>|<text> (auto)`; `bench.py` reacts only
to `::confirm `, so it shows no dialog. `VEGAS_ASK=1` brings the typed prompt back (then `--confirm` works as in fix 3).
Unchanged: a token without this phone's serial is still typed, `--auto` mode (`farm.py`) still needs `--confirm`,
`pick_serial` still refuses to guess, `manual` steps still wait for a person, `linux_b.sh` still refuses a phone that
is not in `farm-exclude.txt`. Applies to every script that sources `lib.sh` (route D, route E, upgrade, downgrade).

**5. Debian image: overlay copy order (2026-11-27, [DEBIAN-BUILD-FIX.patch](DEBIAN-BUILD-FIX.patch)).** systemd's postinst
in trixie links `/etc/default/locale -> ../locale.conf`. `cp -a overlay/.` writes the overlay's `etc/default/locale`
through that link only if `etc/locale.conf` was copied already, and `cp` follows the overlay's on-disk directory order.
The 2026-11-26 build ran from a copy that listed `locale.conf` first; this fresh git clone lists `etc/default` first,
and `linux/debian/build.sh` stopped after `mmdebstrap` with "not writing through dangling symlink". `build.sh` now
copies `etc/locale.conf` first, which gives the same layout as the 2026-11-26 image (the link kept, `LANG=C.UTF-8`).
Not Linux-specific: it can hit the Mac VM build as well. The same patch limits `vegas-diskgrow.service` to the main
root (`ConditionPathExists=/etc/vegas/root-role`): on a rescue boot `vegas-disk` stays mapped but unmounted, and the
offline `resize2fs` refused with "Please run 'e2fsck -f' first" (failed unit, seen on the phone 2026-11-27).

**6. Debian with no Vol-up: `reboot vegas-debian` (2026-11-27, [NEXTBOOT.patch](NEXTBOOT.patch)).** Not
Linux-specific. The chooser keeps its 4 s Vol-up window. When no key comes, it now mounts RAM pstore and looks in the
previous boot's console (`console-ramoops*`, last 128 KiB) for the kernel's line `reboot: Restarting system with command
'vegas-debian'`. If the line is there, it takes the Linux branch. Then it unmounts pstore; reading pstore erases nothing.
Every error and every other restart (plain reboot, crash, power-off, fastboot) boots Android as before, so the command is
good for one boot.

- Ways to set it: `reboot-debian` in Debian (new, `systemctl reboot --reboot-argument=vegas-debian`), `adb reboot
  vegas-debian` from a computer (Android unrooted is fine), or `reboot vegas-debian` as root on Android.
- `reboot-rescue` now restarts with the same command, so the touch UI's **Reboot to rescue root** reaches the rescue root
  with no key.
- Nothing that boots through the chooser may log that line as text, because this boot's console becomes the next
  boot's pstore. The chooser logs "vegas-debian restart found" instead.
- After `patch -p1`, run `chmod 755 linux/debian/overlay/usr/local/sbin/reboot-debian`, because the overlay is copied
  with its file modes.
- With an older chooser on the phone, the command is ignored and Android boots.
- The touch UI power menu has a **Reboot to Debian** row (row 4 of the full menus; `vegas-menu`, `vegas-keys`; the
  spec's Q10 waited for this flag). Like Reboot to rescue root, it is not on the Away menu. Landscape rows went from
  `-H 36` to `-H 34`, because 9 rows plus the title at 36 filled all 360 logical px. `tests/ui-seed/test-glue.sh`
  counts 9 rows and has 2 new checks.

**7. Quiet Wi-Fi driver under Debian (2026-11-27, [WLAN-DBGLEVEL.patch](WLAN-DBGLEVEL.patch)).** Not
Linux-specific. Under Debian the vendor driver `wlan_drv_gen4m_6835` logs at its info level. That is about 11 `[wlan]`
lines a second: link statistics every 0.5 s, plus every ARP, ICMP and command. The kernel ring buffer then holds about
45 s, and the 100 MB journal about 2.7 h.

- The driver has no runtime switch for it: `/proc/net/wlan/` is empty, and there is no `SET_DBG_LEVEL` private
  command.
- It does read `wifi.cfg` from the firmware path (`/vendor/firmware`) at power-on, and its `wlanCfgSetDebugLevel`
  takes `DbgLevel0`…`DbgLevel9` = `"<module> <mask>"` from it. This was read from the stock module with `objdump`.
- `wifi-up` now writes Debian's copy, `/run/vegas-wifi/wifi.cfg`: the vendor file plus the `DbgLevel` lines of the new
  `/etc/vegas/wlan-dbglevel`. It bind-mounts the copy over `/vendor/firmware/wifi.cfg` before the driver loads. The
  copy is in Debian's mount namespace only, so the vendor partition and Android are untouched.
- The shipped line is `DbgLevel0 "0xFFFFFFFF 0x0F"`: every module keeps error, warn, state and event, and drops
  info.
- No file means the driver default. A change takes effect at the next boot.
- Not covered: the once-a-second `port ccci_0_200 read data fail` from `mddp_rx`. The modem is off on purpose.

**8. After a power-off from Debian, the next power-on boots Debian (2026-11-28, [POWEROFF.patch](POWEROFF.patch)).** Not
Linux-specific. Before this, a power-on always booted Android: a power-off clears the RAM pstore that fix 6 reads, and
the chooser runs before any storage driver loads (UFS is a module), so it cannot read a flag itself.

- **Debian writes a flag.** The new `vegas-poweroff-flag.service` runs only on the way to `poweroff.target`:
  `systemctl poweroff`, `poweroff`, the touch UI's Power off, and the thermal and charge guards. It runs
  `/usr/lib/vegas/poweroff-flag set`, which writes `var/lib/vegas/poweroff` (date and root) on the **rescue root**
  (super partition `linux`, device-mapper name `linux`), whichever root is running. On the main root it mounts that
  file system at `/run/vegas-rr` for a moment. `poweroff-flag show|clear` prints or deletes the flag by hand.
- **The chooser.** On a normal boot it now reads pstore first. With no key and no `vegas-debian` restart, a
  **power-on** takes the Linux branch with the marker `/power_on_check`. A power-on is bootconfig
  `androidboot.bootreason = "power_key_press"`, or a previous boot that was not a normal one. That second case covers
  KPOC charging after a power-off with USB in, or recovery. It is recognised by either of these in the previous boot's
  log:
  - its first chooser line, "start; normal boot: no";
  - for KPOC, the `] charger: ` lines that Android's off-mode charger logs about every 2 s. A KPOC session soon pushes
    its first line out of the 128 KiB that is read. Power in KPOC restarts with bootreason `reboot`.

  If the marker cannot be created, it boots Android.
- **`init.linux`** already mounts the rescue root read-only first. It now looks for the flag there, and on every Linux
  boot, power-on or not, deletes it (read-write mount, `rm`, `sync`). So a flag answers one power-on.
  - With `/power_on_check` and a flag: it logs "Debian was powered off last" and goes on to the usual root choice
    (main root, `/rescue`, boot counter).
  - With `/power_on_check` and no flag, or any error before that point: it logs "power-on check: no Debian power-off
    flag" (or "power-on check failed") and runs `reboot -f`. It never opens the 10-minute rescue shell then, and it
    does not touch `bootfail` or `/rescue`.
- **Back to Android.** On that reboot the chooser finds init.linux's hand-back line in pstore and boots Android at
  once, with no second key window. The bootreason is then "reboot", so there is no loop.
- Nothing that boots through the chooser may log the hand-back line or the `vegas-debian` line as text. The chooser
  logs "found" instead.
- **Cost.** Every power-on into Android now goes through `init.linux` and one reboot: about 3 s of modules and
  `lpmap`, plus lk and its orange screen a second time. Not measured on the phone yet. Restarts are unchanged: plain
  reboot → Android, `reboot-debian` → Debian.
- **No flag, so the next power-on is Android:** `poweroff -f`, a long press of Power, a dead battery, a crash.
- **A flag that stays:** if the boot after the power-off is neither a Linux boot nor a power-on (for example an RTC
  alarm power-on), the flag stays. Android's next power-off and power-on then boot Debian once. The same happens if
  init.linux cannot delete it (read-write mount fails; it logs that). `poweroff-flag clear` from Debian removes it.
- After `patch -p1`, run `chmod 755 linux/debian/overlay/usr/lib/vegas/poweroff-flag`.
- Install: the chooser images (`build_chooser.sh e|linux`, then `root-off` or `state-e` flashes `init_boot_a`), and the
  overlay on each Debian root (`deb-update` enables the unit; `build.sh` enables it in new images). With the old
  chooser the flag is ignored. With the new chooser and no unit, every power-on boots Android, after the detour.

**9. System V IPC in the kernel (2026-11-28, [SYSVIPC.patch](SYSVIPC.patch)).** Not Linux-specific. GKI builds with
`CONFIG_SYSVIPC` off, so `shmget`, `shmat`, `semget`, `msgget` and `ipcs`/`ipcmk` fail under Debian with `ENOSYS`.
`fragment.config` now turns it on. `SYSVIPC_SYSCTL` and `SYSVIPC_COMPAT` (32-bit callers) come with it.
IPC namespaces (`CONFIG_IPC_NS`, needed for `CLONE_NEWIPC` and containers) and POSIX message queues stay off.

- **Why a source patch.** Upstream, the option adds 24 bytes to `task_struct` right after `->nameidata`
  (`sysvsem` 8 B, `sysvshm` 16 B). That would move every later field: `fs`, `files`, `nsproxy`, `signal` and the rest.
  The prebuilt vendor modules read those at fixed offsets, so they would refuse to load (symbol CRCs) or
  misbehave.
- **The patch.** `linux/kernel/sysvipc-kabi.patch` (against `common/include/linux/sched.h`) puts the two fields in a
  union with `ANDROID_KABI_RESERVE(1)`…`(3)` at the end of `task_struct`. Those are 24 reserved bytes, unused in this
  tree.
  - Size and alignment are checked at compile time.
  - genksyms (`__GENKSYMS__`) still sees the three reserves, so no exported CRC changes.
  - With `SYSVIPC` off the struct is byte for byte the same as before.
  - The code that uses the fields (`ipc/sem.c`, `ipc/shm.c`, `kernel/fork.c`, `kernel/kcmp.c`) is unchanged.
- **`linux/kernel/build.sh`.**
  - `b` applies `linux/kernel/*.patch` to `common/`'s work tree (HEAD stays `9b2308ac0ad6`); `stock` takes them out
    again. Any other change in `common/` stops the build.
  - It checks that `SYSVIPC` stuck and that `IPC_NS` stayed off.
  - It writes `common/.scmversion`, so the release stays `5.15.180-android13-8-g9b2308ac0ad6`. Without it, the patched
    tree gives `…-dirty`, and Debian's `modprobe` looks for its modules in `/lib/modules/<release>/vendor`.
- **Check on the phone:** `ssh root@<phone> python3 - < linux/kernel/sysvipc-test.py`. It uses shared memory, a
  semaphore and a message queue across a fork, through libc and ctypes, then removes them. Or run
  `ipcmk -M 4096; ipcs -m`.
- **Android.**
  - Its compatibility matrices list `CONFIG_SYSVIPC` as `n`, the same as `CONFIG_FHANDLE`. This kernel has had
    `FHANDLE=y` since route E, and Android boots with no VINTF complaint in logcat. Only an OTA's compatibility check
    would see the difference.
  - Android apps can't make these calls: the app seccomp filter blocks them. That is expected, not tested.
- **Install** (done on one phone in end state E, 2026-11-29 00:00). `boot_a` gets `linux/work/img/boot_4b.img`:
  `adb -s <serial> reboot bootloader`, `fastboot -s <serial> flash boot_a linux/work/img/boot_4b.img`,
  `fastboot -s <serial> reboot`.
  - Route E's `--only boot-4b` flashes the same image, but its checks after the flash need root (`su`). That fails on
    an unrooted state-E phone.
  - Rollback: `linux/work/img/boot_4b.pre-sysvipc.img` (the kernel from before fix 9), flashed the same way. Its build
    outputs are in `linux/work/kernel/b.pre-sysvipc/`. Rollback was not needed and was not run.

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
| Release `25474d0` (2026-11-27): `LINUX-PORT.patch` + `ROUTE-E-FIXES.patch` apply with no fuzz; `diff -rq` against the old port shows only the release's files (19 overlay/README files, `docs/ui/img`) | pass |
| Fix 4: `bash -n` on all scripts; 7 offline checks of `confirm` (own FLASH/UNLOCK accepted; another serial's token still asks; `VEGAS_ASK=1` asks and accepts the right typing; `--auto` without `--confirm` refused; empty serial asks) | pass (2026-11-27) |
| Kernel from this release (2026-11-27): `kernel/build.sh stock` and `b` (incremental in `~/kout`: no config change, nothing rebuilt, 5 min); `Image`, `Image.gz`, `Module.symvers`, `.config` byte-identical to 2026-11-26; `modcrc.py` both 0 mismatch / 0 missing; `btfdiff.sh` no layout differences; `boot_4b.img` payload identical (only the AVB footer salt differs). The phone already runs this kernel | pass |
| Touch UI on one phone in end state E (2026-11-27, from this folder): `deb-update` (rescue root), `root-on`, `datadisk-create` (32 GiB, 74 pinned pieces), `deb-update` (main root: `vegas-bootok` recorded), `datadisk-check` (Android verify OK; Debian on `/dev/mapper/vegas-disk`), `root-off` (unrooted, Moto cap 80). Over SSH on the main root: `root-role=main`, sway + `vegas-keys` (the release's file) active, backlight on, 0 failed units | pass |
| `datadisk-*` need `linux/work/vegasdisk` (arm64, static), which no earlier stage or phase 0 step builds: `aarch64-linux-gnu-gcc -static -Os -Wall -Wno-format-truncation -o linux/work/vegasdisk linux/tools/vegasdisk.c` (the first `datadisk-create` stopped on it before touching the phone) | found 2026-11-27 |
| `linux/debian/build.sh` from this git clone (2026-11-27): first run stopped on the overlay copy order (fix 5); with fix 5, 7 min, rc 0. Checked with `debugfs`: `/etc/vegas/vegasdisk.conf` and `debian.vegasdisk` equal the phone's main-root config; the 17 overlay files this release changed are byte-identical in the image; `/etc/default/locale -> ../locale.conf` as on 2026-11-26; `debian.serial` is the phone's | pass (not flashed: the phone's rescue root already has the overlay and the config) |
| Fix 6 offline (2026-11-27): `chooser.c` builds with `-Wall` (normal and `-DDRY`); both chooser images rebuilt (`build_chooser.sh e` and `linux`, `mkimg.sh`, `checkimg.py --differ` OK); the new `chooser-e` overlay differs from the old one in `/init` only, base ramdisk byte-identical; the five patches apply in order to a clean checkout of `25474d0` and reproduce this folder's three files | pass |
| Fix 6 pstore reader, run on the phone's Debian against its real `console-ramoops-0` (mount step left out because Debian had pstore mounted): finds a restart line that is there (`'userrequested'`), does not find `'vegas-debian'`, leaves pstore as it was | pass |
| Fix 6 on one phone in end state E (2026-11-27 11:33-11:55, no key pressed in any test): `root-off` flashed the new `chooser-e` (Android unrooted). Then: `adb reboot vegas-debian` from Android → main root. `reboot-debian` on the main root → main root. `reboot-rescue` → rescue root. `reboot-debian` on the rescue root → main root. Plain `systemctl reboot` in Debian → Android. Plain `adb reboot` → Android (pstore: "not found", "-> Android"). `adb reboot vegas-debian` → main root. Each Linux boot logged "Vol-up not held after 4005 ms", "vegas-debian restart found", "-> Linux (no key; asked by the previous boot)" | pass |
| Fix 6 rooted image (2026-11-27 13:21-13:25): `root-on` flashed the rebuilt `chooser-linux` (`07d2b59f…`): Android rooted (KernelSU, `su -c id` = 0); `adb reboot vegas-debian` → main root, no key ("vegas-debian restart found"); plain reboot → rooted Android; `root-off` → unrooted | pass |
| Fix 6 with Vol-up taps or a 2 s hold | **not run** (key path unchanged in code) |
| `docs/ota.md` stage 2 (`phone.sh ota-off-root`) on `-4-2` with root (2026-11-27): `pm disable`/`disable-user`/`uninstall -k --user 0` → "package is non-disable", `pm hide`/`suspend` → state false; documented in `docs/ota.md` ([OTA-DOC.patch](OTA-DOC.patch)) | fails on this firmware |
| Fix 6 menu row, offline (2026-11-27): the `vegas-menu` part of `test-glue.sh` with its fake bemenu, run on this computer: 14 pass, 0 fail (9 rows, row 4 = Reboot to Debian, not on the short menu, full-prog Close program at row 7). `Keys.action` loaded from `vegas-keys` and called on a stub in DRYRUN on the phone's Python: unlocked → `DRYRUN: reboot-debian`; locked → nothing, screen off | pass |
| Fix 6 menu row on one phone (2026-11-27 12:15-12:19): `deb-update` to the main root. `vegas-menu --do "Reboot to Debian"` → main root, no key. A `grim` screenshot of `vegas-menu full upright` shows all 9 rows on screen (opened without `--run`, closed with nothing run). `vegas-menu --do "Reboot to Android"` → Android | pass |
| Fix 6 menu row picked on the screen by a person (Power hold, Vol keys); landscape menu with `-H 34`; `keys-test/test.py` (VM, it makes uinput keys) | **not run** |
| Fix 7 offline (2026-11-27): `bash -n wifi-up`; `WLAN-DBGLEVEL.patch` applies to the old `wifi-up` and reproduces both files | pass |
| Fix 7 on one phone in end state E, main root (2026-11-27 16:33-16:38): new `wifi-up` and `wlan-dbglevel` copied in, then `reboot-debian`. `vegas-wifi` logged "vendor file + 1 DbgLevel line(s)"; `/vendor/firmware/wifi.cfg` is a bind of `/run/vegas-wifi/wifi.cfg`; the driver logged "Init wifi config len 100" and "Set ALL DBG module log level to [0x0f]" (its own default at load: `[0x2f]`). Kernel lines a minute: 900 before (708 `[wlan]`), 196 after (0 `[wlan]`, 59 `ccci_0_200`). Wi-Fi: DHCP address, gateway route, ping to the LAN, DNS, SSH all fine | pass |
| Fixes 6 and 7 in a fresh `debian/build.sh` image (2026-11-27 16:53-17:00, x86_64 with qemu-user): rc 0; `debugfs rdump` of `/usr/lib/vegas`, `/usr/local`, `/etc/vegas`, `/etc/systemd/system`: all 61 overlay files equal the repo, `reboot-debian` mode 0755; `simg2img` of `debian.simg` equals `debian.img` | pass |
| That image flashed (`rootfs-flash`) and booted; fix 7 through `deb-update`; Wi-Fi throughput or roaming with the lower level | **not run** |
| Fix 8 offline (2026-11-28): `chooser.c` builds with `-Wall` for arm64 (normal and `-DDRY`). A host harness that includes `chooser.c` (mount stubbed, fake pstore and bootconfig) passes 15 of 15 checks: each of the three lines found or not, only `console-ramoops*`, only the last 128 KiB, a second record, a pstore mount failure, the bootreason match exact. `init.linux`'s new lines run in the image's busybox `sh` (arm64, qemu-user) with stubbed `mount`/`reboot`, 9 cases: no flag; power-on without a flag → hand-back line and reboot, flag untouched; power-on with a flag → deleted, Debian; key boot with a flag → deleted; read-only mount fails on a power-on → reboot, no shell; read-write mount fails → logged, Debian; odd bytes in the flag filtered; empty flag; key boot with a failed mount → rescue shell as before. `poweroff-flag` on this computer against ext4 on a loop-backed device-mapper device: set, show, clear, an existing mount used and left mounted, a read-only mount refused, a missing device refused, nothing left at `/run/vegas-rr`. `systemd-analyze verify` passes and `systemctl enable` links it into `poweroff.target.wants`. Both chooser images rebuilt (`chooser-e` `048b43d1…`, `chooser-linux` `fb9a9107…`; `mkimg.sh`, `checkimg.py --differ` OK; overlay `init.linux` = repo, `/init.next` = base `/init`). `POWEROFF.patch` applied to the files before the change reproduces all 6 | pass |
| Fix 8 installed on one phone in end state E (2026-11-28 21:22-21:27). `adb reboot vegas-debian` → main root, then `deb-update`: unit enabled, under `poweroff.target` next to `systemd-poweroff.service`, `systemd-analyze verify` passes. On the main root the rescue root is `dm-0`, name `linux`, not mounted; `poweroff-flag show/set/show/clear/show` there: not set → set → set → cleared → not set, nothing left mounted. Plain `systemctl reboot` → Android (bootreason `reboot`). `root-off` flashed `chooser-e` `048b43d1…` into `init_boot_a` → Android, unrooted. Its first boot (after `fastboot reboot`) logged the new pstore line ("hand-back not found; previous boot normal: yes"), the 4 s window, "-> Android": no power-on detour after a restart. `adb reboot vegas-debian` → main root (fix 6 unchanged); `init_boot_a` read back from Debian = `048b43d1…` | pass |
| Fix 8 on one phone: Debian power-off with USB in, then Power (2026-11-28 22:28-22:30). `systemctl poweroff` on the main root: the unit ran during the shutdown ("set (… from the main root)", 0.13 s), then `poweroff.target`. With USB in, the phone went to KPOC charging: the next boot's pstore holds that boot, "chooser: start; normal boot: no -> Android", ending 21 s later in "reboot: Restarting system" (the Power press). That boot had bootreason `reboot`, so the previous-boot-not-normal rule applied. `init.linux`: "power-off flag found and deleted", "Debian was powered off last: Debian", main root. SSH up at 22:30:00. Flag gone afterwards | pass |
| Fix 8 on one phone: plain `systemctl reboot` with the new chooser (22:49) → Android in 51 s, bootreason `reboot` | pass |
| Fix 8 on one phone: Android power-off (`adb reboot -p`, 22:51), then Power (23:04). Android, but **not by design**. With USB in, KPOC ran 760 s, and Power restarted it (bootreason `reboot`). Android's `SYSTEM_LAST_KMSG` of it holds only its last 66 KB and no "normal boot: no" line: 760 s of KPOC logging had pushed that line out of the 128 KiB read. So there was no power-on check: right here (Android), wrong after a Debian power-off with a long charge. **Fix (chooser v2):** KPOC is also recognised by the `] charger: ` lines of Android's off-mode charger, about 5 every 10 s through the whole session. They are in 2 of the 48 records Android kept on this phone (the KPOC ones) and in none of the 40+ normal Android or Debian boots | found, fixed |
| Fix 8 chooser v2 offline (2026-11-28 23:07): the harness passes with 2 new KPOC cases and the 47 real records from that phone (3 not normal, 44 normal, all as expected); arm64 normal and `-DDRY` compile; both images rebuilt (`chooser-e` `61826313…`, `chooser-linux` `9d0fd19a…`, `checkimg --differ` OK); v1 kept as `*.poweroff-v1.img`; `POWEROFF.patch` regenerated, reproduces all 6 files | pass |
| Fix 8 chooser v2 on one phone (2026-11-28 23:19-23:21): `root-off` flashed `chooser-e` `61826313…` → Android, unrooted; its first boot (after `fastboot reboot`) logged "previous boot normal: yes", the 4 s window, "-> Android". `adb reboot vegas-debian` → main root in 41 s; `init_boot_a` read back = `61826313…` | pass |
| Fix 8 v2 on one phone: Debian power-off with USB in (23:36:47), KPOC 178 s, then Power → Debian (SSH 23:40:41). The unit wrote the flag; `init.linux`: "power-off flag found and deleted", "Debian was powered off last". The KPOC record was 113 KB, under the 128 KiB read, so it still held "normal boot: no" as well as 108 `] charger: ` lines: this run does not show the charger-line rule deciding on the phone (that rule was checked offline on the real 760 s KPOC record) | pass |
| Fix 8 v2 on one phone, long charge (2026-11-28 23:41-23:55): Debian power-off with USB in (23:41:47), KPOC 747 s, then Power → Debian (SSH 23:55:11). The KPOC record filled the whole 256 KiB ring (oldest line at 228.8 s): no "normal boot: no" line left anywhere, 139 `] charger: ` lines in the 128 KiB read. `init.linux`: "power-off flag found and deleted (… 23:41:47 …)", "Debian was powered off last: Debian", main root. v1 would have booted Android here (as at 23:05): the charger-line rule decided | pass |
| Fix 8 on a phone: Debian power-off with USB out (`power_key_press`) → Debian; Android power-off → the hand-back path and how long it takes; the rooted image; the unit on the rescue root | **not run** |
| Fix 9 offline (2026-11-28 21:13-21:58, this computer): `kernel/build.sh b` with `sysvipc-kabi.patch`, a full rebuild (21 min), then a relink (20 min) after the first build came out as `…-dirty` (now pinned with `.scmversion`). Release `5.15.180-android13-8-g9b2308ac0ad6`, as the running kernel. `config.diff` against stock adds only `SYSVIPC`, `SYSVIPC_COMPAT`, `SYSVIPC_SYSCTL`; `IPC_NS` and `POSIX_MQUEUE` off. `Module.symvers` byte-identical to the running kernel's (15,406 symbols). `modcrc.py`: 399 modules, 18,683 imports, 0 mismatch, 0 missing. `task_struct` read from BTF with anonymous members flattened: 4,608 bytes in both, all 217 stock members at the same offset, `sysvsem` at byte 3448 and `sysvshm` at 3456. `btfdiff.sh`: 0 structs changed or removed, 67 added (42 more than the running kernel, all SysV IPC types); it flags `task_struct`, whose diff is only that union (pahole's member count 216 → 214, size 4608 in both). `mkimg.sh boot`: `boot_4b.img` `819fb762…`, `checkimg.py --differ` OK, its kernel = the new `Image.gz`. `sysvipc-test.py` on this computer's own kernel (x86_64): shm, sem and msg pass. `SYSVIPC.patch` applied to the files before the change reproduces all 5. Before, on the phone's Debian (old kernel, 22:01): `sysvipc-test.py` gets errno 38 (`ENOSYS`) from `shmget`, `semget` and `msgget`, and there is no `/proc/sys/kernel/shm*`. Its modules are in `/lib/modules/5.15.180-android13-8-g9b2308ac0ad6` | pass |
| Fix 9 on one phone in end state E (2026-11-28 23:58 - 2026-11-29 00:04). Before: Debian main root on the old kernel (`#1 … Nov 26`), 217 modules; `systemctl reboot` → Android, 360 modules in `/proc/modules`, 82 running `init.svc`. `reboot bootloader`; fastboot `product` vegas, `current-slot` a, `securestate` flashing_unlocked, `boot_a` 64 MiB = image size. `fastboot flash boot_a boot_4b.img` (`819fb762…`, 2.8 s), `fastboot reboot` → Android `sys.boot_completed` 1 in 48 s, `uname -v` `#3 SMP PREEMPT Sat Nov 28 21:37:33 PST 2026`, release unchanged, `/proc/config.gz` `SYSVIPC=y`, `SYSVIPC_SYSCTL=y`, `SYSVIPC_COMPAT=y`, `IPC_NS` not set. `/proc/modules` and `/sys/module` identical to before (360 / 493 names); the same services running (only the on-demand `idmap2d` had stopped); Wi-Fi on; touch (`ILITEK_TDDI`) listed; no crash-buffer errors, no tombstone, no new dropbox crash entry. `adb reboot vegas-debian` → Debian main root, no key, `systemctl is-system-running` running. `sysvipc-test.py` passes as root and as `nobody`: shm, sem and msg across a fork, then `IPC_RMID`; `shmmax` 18446744073692774399, `sem` 32000 1024000000 500 32000, `msgmax` 8192. `ipcmk -M 4096` / `-S 2` / `-Q`, `ipcs`, `ipcrm`: pass, 0 objects left. Debian loads the same 217 modules; 0 `disagrees about version`/`Unknown symbol`/`invalid module format`/Oops lines; the kernel's err-level journal lines are the same kinds as the previous (old-kernel) boot's, apart from the boot-path lines and charger register values; the `BTF mismatch` note and the `mtk_cmdq_drv_ext` call trace are in both boots, so they predate fix 9 | pass |
| Fix 9 on a phone: camera, calls/modem, Bluetooth and suspend under Android; an OTA's compatibility check; the rescue root; a SysV user such as PostgreSQL or X11 MIT-SHM | **not run** |
| `vegas-deb.sh create`; `vegasdisk-test.sh`; keyboard v2 (`wvkbd-vegas`) | **not run** yet |

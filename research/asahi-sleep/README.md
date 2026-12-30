# Asahi sleep power: research notes

Lid-closed (s2idle) power on a MacBook Pro 14" M1 Pro 2021 (`apple,j314s`, t6000), Fedora Asahi Remix,
kernel `7.3.4-401.asahi.fc45.aarch64+16k`. Work in progress, December 2026. Not part of Nightdrive's install.

## Summary

- Asahi has only s2idle (no suspend-to-RAM). The Mac draws **~2.0–2.3 W asleep** (~3.7 %/h), against ~0.1 W on macOS.
  Awake and idle it draws ~6.4–7 W.
- The power goes to the SoC/fabric staying on, not to the radios or to wakeups. Nothing tried in userspace or with
  modules lowered it.
- The SoC power manager (PMP) can be turned on, and it starts fine, but then s2idle hangs. Its driver has no
  suspend/resume handling. The bisect stopped without naming the device.
- Experimental suspend-to-RAM (aurora-silicon/linux PR #3534, merged 2026-12-08) **works on this unit with the
  packaged `linux-aurora` source and config** (4/4 wakes, 2026-12-26). Every kernel built with my Fedora-based config
  resets in the first deep sleep, with GCC and with clang, on `main` and on the release pin alike: the cause is an
  option in that config, not the system firmware (27.0), the compiler or the tree. See below.
- Daily setup since 2026-12-26: `7.3.0-pkg-s2r+` (release pin `1ce5def3` + the packaged config, clang) with deep
  sleep on, aura as Stage 2, `apple_sep` loaded by a service; Fedora's 401 stays in GRUB as the fallback.
  (2026-12-15 to 12-26: the aurora kernel with `mem_sleep_default=s2idle`.)
- First overnight deep sleep, 2026-12-26: lid closed 9 h on battery, woke with no reset, 100 % → 100 %. The drain was
  below the gauge's resolution (`energy_now` even rose 0.49 Wh while the gauge settled after a full charge), so well
  under 0.1 W, against ~1.7–2.0 W in s2idle. sleep-meter marks that row invalid because the energy rose; it was not
  on AC (`on_ac=0`). Posted: issuecomment-8091637889 on #5923.
- Second overnight deep sleep, 2026-12-27: lid closed 9 h 37 min on battery, started at 99 %, no reset: 0.70 Wh used,
  **0.072 W average** (99 % → 98 %, about 1 % per 8 h), about 24 times less than s2idle's 1.7 W and close to what
  macOS users report. Posted: issuecomment-8129875989 on #5923.
- Longest run, 2026-12-27 to 12-30: **55 h 15 min** in one deep sleep on battery, no reset: 3.71 Wh used,
  **0.067 W average** (92 % → 85 %), about 1.6 Wh or 3 % of the battery per day. Posted:
  issuecomment-8209282162 on #5923.

## Measurements

Energy from `macsmc-battery/energy_now`, read before suspend and after resume, on battery (`sleep-meter`;
raw rows in `sleep-meter.csv`, `valid=1` only).

| Setup | Sleep | Average |
|---|---|---|
| Stock kernel, radios on | 64 min | 2.10 W |
| Wi-Fi + Bluetooth `rfkill`-blocked | 177 min | 2.23 W |
| Stock kernel + fairydust device tree (3 runs) | 8.7 h | 1.97 W |
| Stock device tree | 9.7 h | 2.32 W |
| fairydust kernel + fairydust device tree | 5.6 h | 2.24 W |
| AOP sensor modules unloaded (not clean, see below) | 1.0 h | 2.32 W |

The differences are within noise: no setup is clearly better.

Pitfalls found on the way:
- `macsmc-battery`'s `charge_counter` is not the remaining charge (757 mAh at 2 % of 5045 mAh): power computed from it
  reads ~4× too high. Use `energy_now`.
- `macsmc-rtc` has no `wakealarm`, so `rtcwake` fails with `Invalid argument`: tests need a manual wake.

## Wakeups

All 10 CPUs reach the deepest cpuidle state ("CPU PD") in s2idle, but each wakes ~3.6×/s. The source is the AOP
mailbox (`293408000.mbox-recv`), plus the matching `arch_timer` and IPI wakes (`sleep-meter` saves a
`/proc/interrupts` diff per sleep).

Unloading `aop_als` and `aop_las` (nothing uses them without iio-sensor-proxy) stopped the AOP interrupts, but power
stayed at 2.32 W. **Don't do it:** `modprobe -r aop_als aop_las` oopses the `aop` driver (paging request in rtkit
`recv_message`). The internal microphones die until a reboot.

## PMP (SoC power manager)

PMP is disabled in Asahi's device tree. Setting `status = "okay"` by hand fails (`property 'apple,dram-vendor-id' is
missing`). m1n1 (v2.0.1, `dt_set_pmp` in `kboot.c`) fills the board id, DRAM data and ~60 tunables from the ADT, but only
when the device tree has a `pmp` alias. An `aliases { pmp = &pmp; }` in `t6000-j314s.dts` is enough.

With it, PMP binds (`apple_pmp`, "PMP started"). Awake power is 6.0 W against 6.4–7 W, a small gain. But the
first s2idle never resumed. `/sys/power/pm_test` (`pm-test.sh`) shows the freezer phase passing and the **devices phase
hanging**:

| Try | Result |
|---|---|
| `APPLE_USE_PMP` (DCP/ISP/MSR on `pmp_report_*` power domains) | hangs |
| alias only, devices keep their `ps_*` domains | hangs |
| + `apple-dart` patched to skip suspend/resume on `pmp_dart` | hangs |

Bisecting modules with `modprobe.blacklist`, one round per boot (`pm-bisect.sh`, which undoes itself at boot). Every
round still hangs:

1. `apple_isp`, `apple_avd`, `apple_msr`, `hci_bcm4377`, `thunderbolt_apple`, `sdhci_pci`, `typec_displayport`,
   `macsmc_hwmon`
2. `appledrm`, `asahi` (display, GPU)
3. cpufreq, audio (`snd_soc_*`, `apple_admac`), Wi-Fi (`brcmfmac`)
4. USB/Type-C, SPI keyboard, i2c, watchdog, `aop*`
5. `macsmc` and its children

`apple_pmgr_misc` acts only in the noirq phase, so it is not the cause either. Left: NVMe (the root disk), the DARTs and the pmgr core,
which can't be blacklisted. Next round: `appledrm` blacklisted, text console with `loglevel=8 no_console_suspend`, and
`pm_async=0`. The last `PM: calling <device>` line without `returned` on screen names the hung device.

## Suspend-to-RAM (aurora-silicon PR #3534)

Deep sleep on T6000 needs aurora's kernel (`APPLE_SOC_SLEEP`) and its m1n1 fork **aura** as ESP Stage 2: after the
power-off, iBoot restarts the cores in the boot object, and only aura sends them back to Linux. Installed as a side
kernel (`7.3.0-s2r+`, GRUB entry "Fedora EXPERIMENTAL deep sleep"); 401 stays the default. With the PMU step notes
turned on (5 bytes at PMU `0x8308`: `a5`, step, detail, attempt, sub-step; they survive a reset), every reset leaves
the last step it reached.

| Date | Kernel | aura | DT | Result | Notes after |
|---|---|---|---|---|---|
| 12-06 | `dea5e8b9` | b19 | Fedora + PR hunks | reset ~30 s after a lid close | (notes off) |
| 12-06 | `305ef36c` | b19 / b17 | Fedora + PR hunks | reset | `a5 7a 01 01 00` |
| 12-06 | `305ef36c` | b17 | the kernel's own (PMP on) | reset | (not read) |
| 12-07 | `784a855d` | b20 | the kernel's own | reset in the 1st `rtcwake` | `a5 7c 03 01 00` |
| 12-14 | `main` `f690d87` | b21 | the kernel's own, `apple_sep` ready | reset in the 1st `rtcwake` | `a5 7c 03 01 00` |
| 12-15 | `main` `be70997f` (+#6095) | b21 | the kernel's own, `apple_sep` ready | reset in the 1st `rtcwake` | `a5 7c 03 01 00` |
| 12-26 | `main` `9a997fe3`, my config, GCC 16 | b21 | the kernel's own, `apple_sep` ready | reset in the 1st `rtcwake` | `a5 7c 03 01 00` |
| 12-26 | `main` `9a997fe3`, my config, clang 23 | b21 | the kernel's own, `apple_sep` ready | reset in the 1st `rtcwake` | `a5 7c 03 01 00` |
| 12-26 | pin `1ce5def3`, **packaged config**, clang 23 | b21 | the kernel's own, `apple_sep` ready | **4/4 woke** | `a5 7e 03 04 00` |
| 12-26 | pin `1ce5def3`, my config, clang 23 | b21 | the kernel's own, `apple_sep` ready | reset in the 1st `rtcwake` | `a5 7c 03 01 00` |
| 12-26 | pin `1ce5def3`, packaged config + my suspects | b21 | the kernel's own, `apple_sep` ready | 4/4 woke | `a5 7e 03 04 00` |

`0x7a` is before the final commit; `0x7c` is the last commit step (`t6000_aic_mask_all()`, then the watchdog armed).
The wake handler's `0x7b` never comes, and the next kernel starts about 1 min after entry (30 s alarm + cold boot).
8-core J314s units pass on the same heads; RyanTheTide's 10-core J316s resets the same way. Results posted:
issuecomment-7456844777, -7490684782 and -7715893583 on PR #3534, and issuecomment-7748912715 on issue #5923.
#6095 (the fix that made a 10-core J316s pass) targets DCP firmware 27.2; this Mac runs OS firmware 13.5.

The 12-26 rows split the cause: the same tree passes with the packaged config (`config` + `asahi.config` from
aurora-silicon/alarm-aurora's `linux-aurora` PKGBUILD) and resets with mine, so it's a config option. "My suspects"
are `ARM64_PSEUDO_NMI=y`, `HIBERNATION=y` + `APPLE_AURA_HIBERNATE=y`, `APPLE_WATCHDOG`/`APPLE_PMGR_MISC`/`APPLE_CLPC`
as modules and `CPU_IDLE_GOV_TEO` off: with all of them flipped in, it still wakes, so the option is somewhere else in
the ~7,200-line difference. A full config bisect (~13 rounds) was not run. Posted: issuecomment-8079980723 and
-8081352275 on #5923.

Pitfalls found on the way:
- The Fedora 401 config lacks `RTC_DRV_APPLE_PMU`: without it there is no `rtc1` for `rtcwake`.
- `apple_sep` must be bound (issue #5923) and up: sleeping within ~4 s of loading it gets `-EBUSY` ("the enclave did
  not finish coming up"); wait for `diag/ready_ms`. Its Rust parameters are set-once: options given both in
  `/etc/modprobe.d` and on the `modprobe` line fail the load ("`0' invalid for parameter").
- The kernel's own DTB has the `pmp` alias, so the bootloader starts PMP for every kernel. On 401 that hangs s2idle;
  `install-s2r.sh` adds `modprobe.blacklist=pmp` to 401, and `restore-m1n1.sh` removes it.
- Fedora Mesa loads only a DRM device named `asahi`; aurora's GPU driver is named `aurora`.
- With Fedora's config and GCC 16, `main` needs `DRM_WERROR` off: `-Wnonnull` fails in a DCP KUnit test, and with
  that test off a function in `iomfb.c` loses its prototype. Upstream builds with clang.
- `mem_sleep_default=s2idle` on the kernel command line keeps deep sleep offered but not used by the lid.
- Don't autoload `apple_sep` from `/etc/modules-load.d/`. dracut copies the list into the initramfs, where it loads
  before the root NVMe is up (xART `ENODEV`). Loaded later by `systemd-modules-load`, SELinux denies that domain
  reading the disk (`avc: denied { read } ... systemd_modules_load_t ... fixed_disk_device_t`, xART `EACCES`). Either
  way the enclave never boots and the kernel vetoes deep sleep: `rtcwake -m mem` still "succeeds", in s2idle. Load
  it with `modprobe` from a oneshot service after `local-fs.target` (`apple-sep-load.service`).
- A GCC build of `main` needs `-fexperimental-late-parse-attributes` in the bindgen flags: the kernel passes it only to
  clang builds, and libclang fails on `__counted_by_ptr(num_channels)` in `struct iio_dev` without it.
- `/boot` (974 MB) holds 401 plus about two s2r kernels: `test-variant.sh REMOVE=` drops an old test kernel first.

## Files

- `sleep-meter`: logs each sleep's energy, power and interrupt diff (systemd user service on `PrepareForSleep`).
  `sleep-meter --show` prints the table.
- `measure-sleep.sh`: the older one-off measurement.
- `pm-test.sh`: runs `pm_test` levels and logs each phase, synced, so after a hang the last `start` line names it.
- `pm-bisect.sh`: `arm "mod1,mod2" ["kernel args"]` sets up one round for the next boot. A boot-time service runs
  `run`, which first restores the safe device tree and kernel arguments, then tests.
- `pmp-watch`: notifies once a Fedora kernel ships PMP with `idle_fabric_pstate` enabled.
- `pm-test.log`: the hang log.
- `install-s2r.sh`: installs the s2r kernel (from `O=` build dir), its device tree and aura as Stage 2.
  `DT_NEW=` and `AURA_BIN=` pick the device tree and the aura binary.
- `restore-m1n1.sh`: undoes it from a running Linux. `RECOVERY.md`: the same from macOS when nothing boots.
- `s2r-test.sh [seconds|notes]`: one timed deep sleep on the PMU RTC, logging the notes before and after, synced. It
  fails unless `apple_sep` is ready and the kernel's last suspend entry was `(deep)`.
- `s2r-autotest.sh` + `.service`, `s2r-autotest-arm.sh`: an unattended run of 4 sleeps at boot. After a reset the
  next boot reads the notes. It always ends by making 401 the default again and disabling itself.
- `apple-sep-readonly.conf`: `apple_sep` options that keep the enclave's store read-only (shared with macOS).
- `retest-install.sh`: one root run of install + read-only `apple_sep` options + armed autotest.
- `daily-aurora.sh`: makes the newest (or `K=`) aurora kernel the default with `mem_sleep_default=s2idle`, and points
  `/boot/dtb` at its device tree.
- `daily-deep.sh`: makes `7.3.0-pkg-s2r+` (or `K=`) the default with deep sleep, and loads `apple_sep` through
  `apple-sep-load.service` (installed by `fix-sep-load.sh`).
- `test-variant.sh`: `SRC= OUT= MK=LLVM=1 REMOVE=<old kver>` installs one test kernel and arms the autotest.
- `fix-sep-initrd.sh`: keeps `apple_sep` out of the initramfs (dracut `omit_drivers`) and rebuilds the given ones.
- `s2r-test.log`: the deep-sleep log.

Recovery if m1n1 can't boot after a device tree change: boot macOS, mount the EFI partition and copy
`m1n1/boot.bin.old` over `m1n1/boot.bin`.

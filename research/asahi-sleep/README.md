# Asahi sleep power: research notes

Lid-closed (s2idle) power on a MacBook Pro 14" M1 Pro 2021 (`apple,j314s`, t6000), Fedora Asahi Remix,
kernel `7.3.4-401.asahi.fc45.aarch64+16k`. Work in progress, December 2026. Not part of Nightdrive's install.

## Summary

- Asahi has only s2idle (no suspend-to-RAM). The Mac draws **~2.0–2.3 W asleep** (~3.7 %/h), against ~0.1 W on macOS.
  Awake and idle it draws ~6.4–7 W.
- The power goes to the SoC/fabric staying on, not to the radios or to wakeups. Nothing tried in userspace or with
  modules lowered it.
- The SoC power manager (PMP) can be turned on, and it starts fine, but then s2idle hangs. Its driver has no
  suspend/resume handling. Finding the device that hangs is in progress.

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

## Files

- `sleep-meter`: logs each sleep's energy, power and interrupt diff (systemd user service on `PrepareForSleep`).
  `sleep-meter --show` prints the table.
- `measure-sleep.sh`: the older one-off measurement.
- `pm-test.sh`: runs `pm_test` levels and logs each phase, synced, so after a hang the last `start` line names it.
- `pm-bisect.sh`: `arm "mod1,mod2" ["kernel args"]` sets up one round for the next boot. A boot-time service runs
  `run`, which first restores the safe device tree and kernel arguments, then tests.
- `pmp-watch`: notifies once a Fedora kernel ships PMP with `idle_fabric_pstate` enabled.
- `pm-test.log`: the hang log.

Recovery if m1n1 can't boot after a device tree change: boot macOS, mount the EFI partition and copy
`m1n1/boot.bin.old` over `m1n1/boot.bin`.

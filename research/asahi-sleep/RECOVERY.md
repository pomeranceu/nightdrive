# Recovery: aura as ESP Stage 2 (2026-12-06)

Every kernel now boots through aura (`/usr/local/lib/aura/aura.bin`), not m1n1.

## Linux still boots (any kernel)

    pkexec bash /opt/asahi-sleep/restore-m1n1.sh

This puts m1n1 back, sets `/boot/dtb` to fairydust+ and makes 401 the default. Reboot afterwards.

## Nothing boots (aura or the new DT fails before GRUB)

1. Hold the power button until "Loading startup options" appears. Pick **macOS**.
2. In macOS, open Terminal:

       diskutil list                      # find the EFI partition of the Linux install (the 500 MB one next to it, disk0s4)
       sudo diskutil mount disk0s4
       cd /Volumes/EFI*/m1n1              # or the name diskutil printed
       sudo cp boot.bin.pre-aura boot.bin
       diskutil unmount /Volumes/EFI*

3. Restart and pick Linux. It boots the old m1n1 + fairydust DT, as before.
4. Back in Linux, run `restore-m1n1.sh` (above). Otherwise the next kernel update writes aura again.

A copy of the original ESP `m1n1/` is also in `~/Backups/boot-pre-aura-20261206/esp-m1n1/`.

## Hangs while asleep with the s2r kernel

Hold the power button for 10 s and start again. In GRUB, the default (401) boots without deep sleep.

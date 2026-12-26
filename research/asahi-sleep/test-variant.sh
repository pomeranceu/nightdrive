#!/bin/bash
# Installs one test kernel and arms the autotest. Run as root (pkexec).
#   SRC=<tree> OUT=<build dir> MK=LLVM=1 REMOVE=<old kver> test-variant.sh
# REMOVE frees /boot (974 MB holds 401 + two s2r kernels at most). Never pass the daily kernel or 401.
set -eu
D=/opt/asahi-sleep
DAILY=$(grubby --default-kernel)
if [ -n "${REMOVE:-}" ]; then
    case "$REMOVE" in *-s2r+) ;; *) echo "REMOVE=$REMOVE is not an s2r kernel" >&2; exit 1;; esac
    [ "/boot/vmlinuz-$REMOVE" != "$DAILY" ] || { echo "REMOVE=$REMOVE is the default kernel" >&2; exit 1; }
    kernel-install remove "$REMOVE"
    rm -rf "/boot/dtb-$REMOVE"
    # a running kernel still loads modules from here: delete them on a later run
    [ "$REMOVE" = "$(uname -r)" ] || rm -rf "/lib/modules/$REMOVE"
fi
df -h /boot | tail -1
SRC=$SRC OUT=$OUT MK=${MK:-} bash $D/install-s2r.sh
KVER=$(make -s -C "$SRC" O="$OUT" ${MK:-} kernelrelease)
modinfo -k "$KVER" -n apple-sep
modinfo -k "$KVER" -n rtc-apple-pmu 2>/dev/null || grep -q '^CONFIG_RTC_DRV_APPLE_PMU=y' "$OUT/.config"
K=/boot/vmlinuz-$KVER bash $D/s2r-autotest-arm.sh
df -h /boot | tail -1

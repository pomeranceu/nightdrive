#!/bin/bash
# Daily driver with real deep sleep: the packaged-config kernel (7.3.0-pkg-s2r+) woke 4/4 on this unit. Run as root.
# Back to s2idle on the 7.4 kernel: K=/boot/vmlinuz-7.4.0-s2r+ daily-aurora.sh, and systemctl disable apple-sep-load.service.
set -eu
K=${K:-/boot/vmlinuz-7.3.0-pkg-s2r+}
grubby --update-kernel "$K" --remove-args mem_sleep_default
grubby --set-default "$K"
DTB=dtb-${K#/boot/vmlinuz-}
[ "$(readlink /boot/dtb)" = "$DTB" ] || { ln -sfn "$DTB" /boot/dtb; update-m1n1; }
# T6000 deep sleep needs apple_sep bound (#5923); options come from modprobe.d/apple-sep-readonly.conf.
# A service, not modules-load.d: see apple-sep-load.service for why.
bash /opt/asahi-sleep/fix-sep-load.sh
echo deep > /sys/power/mem_sleep
grubby --info "$K" | grep ^args; grubby --default-kernel; readlink /boot/dtb; cat /sys/power/mem_sleep

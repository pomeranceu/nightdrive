#!/bin/bash
# Daily driver = the aurora s2r kernel, but with s2idle (deep sleep resets this 10-core J314s). Run as root.
set -eu
K=${K:-$(ls -v /boot/vmlinuz-*-s2r+ | tail -1)}   # newest s2r kernel unless K is given
grubby --update-kernel "$K" --args mem_sleep_default=s2idle
grubby --set-default "$K"
# /boot/dtb is global: a test kernel's install points it at its own DT
DTB=dtb-${K#/boot/vmlinuz-}
[ "$(readlink /boot/dtb)" = "$DTB" ] || { ln -sfn "$DTB" /boot/dtb; update-m1n1; }
readlink /boot/dtb
echo s2idle > /sys/power/mem_sleep   # this boot too
grubby --info "$K" | grep ^args; grubby --default-kernel; cat /sys/power/mem_sleep

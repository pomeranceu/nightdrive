#!/bin/bash
# Daily driver = the aurora s2r kernel, but with s2idle (deep sleep resets this 10-core J314s). Run as root.
set -eu
K=/boot/vmlinuz-7.3.0-s2r+
grubby --update-kernel "$K" --args mem_sleep_default=s2idle
grubby --set-default "$K"
echo s2idle > /sys/power/mem_sleep   # this boot too
grubby --info "$K" | grep ^args; grubby --default-kernel; cat /sys/power/mem_sleep

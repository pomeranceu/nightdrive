#!/bin/bash
# Finds the phase where s2idle hangs, with /sys/power/pm_test: each level suspends that far, waits 5 s and resumes
# without really sleeping. Every step is written to LOG and synced first, so after a hang and a forced restart the
# last "start" line without its "ok" names the phase that hung. Run as root (pkexec), with work saved.
#   pm-test.sh                    freezer, devices, platform, then the real s2idle (woken by the lid/key)
#   pm-test.sh freezer devices    only these levels
set -u
DIR=/opt/asahi-sleep                # where these scripts live; edit for your machine
LOG=$DIR/pm-test.log
levels=("$@")
[ $# -eq 0 ] && levels=(freezer devices platform none)
mkdir -p "$(dirname "$LOG")"
note() { echo "$(date +%T) $*" >> "$LOG"; sync -f "$LOG"; }

echo 1 > /sys/power/pm_print_times
echo 1 > /sys/power/pm_debug_messages
printk=$(cat /proc/sys/kernel/printk | cut -f1)
echo 8 > /proc/sys/kernel/printk   # Fedora keeps the console at 3: PM "calling" lines would not reach the screen
setfont -C /dev/tty1 latarcyrheb-sun32 2>/dev/null   # the kernel's only font is 8x16: unreadable on a Retina panel
for i in 15 10 5; do echo -e "\n=== PM TEST in $i s: start filming the screen now ===" > /dev/console; sleep 5; done
echo 0 > /sys/power/pm_async   # serial suspend: the last "calling" line without "returned" is the hung device
note "=== $(uname -r), dtb $(readlink /boot/dtb), pmp: $(readlink /sys/bus/platform/devices/28e700000.pmp/driver 2>/dev/null | xargs -r basename)"
for l in "${levels[@]}"; do
    echo "$l" > /sys/power/pm_test
    note "start $l"
    if echo freeze > /sys/power/state; then note "ok $l"; else note "fail $l (exit $?)"; fi
    dmesg | tail -40 | grep -iE 'error|fail|timeout|timed out|pmp|-110|-16' | sed 's/^/    /' >> "$LOG"; sync -f "$LOG"
    sleep 2
done
echo none > /sys/power/pm_test
echo 0 > /sys/power/pm_debug_messages
echo 1 > /sys/power/pm_async
echo "$printk" > /proc/sys/kernel/printk
note "=== done"

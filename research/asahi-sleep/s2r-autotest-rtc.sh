#!/bin/bash
# Adds the apple-pmu RTC module (missing from the 401-based config) to 7.3.0-s2r+, re-arms and starts the autotest.
set -eu
K=7.3.0-s2r+
install -Dm644 /home/you/Projects/aurora/build/build-s2r/drivers/rtc/rtc-apple-pmu.ko /lib/modules/$K/kernel/drivers/rtc/rtc-apple-pmu.ko
strip --strip-debug /lib/modules/$K/kernel/drivers/rtc/rtc-apple-pmu.ko
depmod $K
modprobe rtc-apple-pmu
grep -H . /sys/class/rtc/rtc*/name
bash /opt/asahi-sleep/s2r-autotest-arm.sh
systemctl start --no-block s2r-autotest.service
echo started

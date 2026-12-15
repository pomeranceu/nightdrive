#!/bin/bash
# One-shot retest setup (run as root): s2r kernel + its own DT + aura, read-only apple_sep options, autotest armed.
set -eu
D=/opt/asahi-sleep
DT_NEW=/home/you/build-s2r/arch/arm64/boot/dts/apple/t6000-j314s.dtb \
AURA_BIN=/home/you/aura-releases/1.0.0b21/aura.bin bash $D/install-s2r.sh
install -m644 $D/apple-sep-readonly.conf /etc/modprobe.d/apple-sep-readonly.conf
modinfo -k 7.3.0-s2r+ -n rtc-apple-pmu apple-sep
bash $D/s2r-autotest-arm.sh

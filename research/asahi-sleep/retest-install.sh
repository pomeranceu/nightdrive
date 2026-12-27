#!/bin/bash
# One-shot retest setup (run as root): s2r kernel + its own DT + aura, read-only apple_sep options, autotest armed.
set -eu
D=/opt/asahi-sleep
# /boot (974 MB) cannot hold two s2r kernels next to 401 plus this backup, so it moves to the home disk
P=/boot/initramfs-7.3.4-401.asahi.fc45.aarch64+16k.img.pre-dart
[ ! -e "$P" ] || { install -Dm600 "$P" /home/you/Backups/boot-pre-dart/"${P##*/}" && rm "$P"; }
DT_NEW=/home/you/Projects/aurora/build/build-s2r/arch/arm64/boot/dts/apple/t6000-j314s.dtb \
AURA_BIN=/home/you/Projects/aurora/aura/aura-releases/1.0.0b21/aura.bin bash $D/install-s2r.sh
install -m644 $D/apple-sep-readonly.conf /etc/modprobe.d/apple-sep-readonly.conf
modinfo -k "$(make -s -C /home/you/Projects/aurora/kernel/linux-s2r O=/home/you/Projects/aurora/build/build-s2r kernelrelease)" -n rtc-apple-pmu apple-sep
bash $D/s2r-autotest-arm.sh

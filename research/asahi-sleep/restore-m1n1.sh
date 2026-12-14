#!/bin/bash
# Undoes install-s2r.sh's boot changes from a running Linux. Run as root (pkexec). The s2r kernel entry stays (harmless).
set -eu
[ -e /etc/sysconfig/update-m1n1.pre-aura ] && cp /etc/sysconfig/update-m1n1.pre-aura /etc/sysconfig/update-m1n1
ln -sfn dtb-7.3.4-fairydust+ /boot/dtb
grubby --set-default /boot/vmlinuz-7.3.4-401.asahi.fc45.aarch64+16k
grubby --update-kernel /boot/vmlinuz-7.3.4-401.asahi.fc45.aarch64+16k --remove-args modprobe.blacklist=pmp
update-m1n1
echo "m1n1 + fairydust+ DT restored, default kernel 401"

#!/bin/bash
# Arms s2r-autotest: s2r kernel as GRUB default + service enabled. Run as root (pkexec).
set -eu
install -m644 /opt/asahi-sleep/s2r-autotest.service /etc/systemd/system/s2r-autotest.service
rm -f /var/lib/s2r-autotest/inflight
systemctl daemon-reload
systemctl enable s2r-autotest.service
K=${K:-$(ls -v /boot/vmlinuz-*-s2r+ | tail -1)}   # newest s2r kernel unless K is given
grubby --set-default "$K"
grubby --info /boot/vmlinuz-7.3.4-401.asahi.fc45.aarch64+16k | grep -E '^args'
echo "armed: default $(grubby --default-kernel)"

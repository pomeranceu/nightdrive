#!/bin/bash
# Arms s2r-autotest: s2r kernel as GRUB default + service enabled. Run as root (pkexec).
set -eu
install -m644 /opt/asahi-sleep/s2r-autotest.service /etc/systemd/system/s2r-autotest.service
rm -f /var/lib/s2r-autotest/inflight
systemctl daemon-reload
systemctl enable s2r-autotest.service
grubby --set-default /boot/vmlinuz-7.3.0-s2r+
grubby --info /boot/vmlinuz-7.3.4-401.asahi.fc45.aarch64+16k | grep -E '^args'
echo "armed: default $(grubby --default-kernel)"

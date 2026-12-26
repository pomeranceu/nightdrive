#!/bin/bash
# Replaces the modules-load.d autoload of apple_sep with apple-sep-load.service. Run as root.
set -eu
rm -f /etc/modules-load.d/apple-sep.conf
install -m644 /opt/asahi-sleep/apple-sep-load.service /etc/systemd/system/apple-sep-load.service
systemctl daemon-reload
systemctl enable apple-sep-load.service
# dracut also copies modules-load.d into the initramfs: rebuild the ones built with it
for k in "$@"; do dracut -f "/boot/initramfs-$k.img" "$k" 2>&1 | grep -v 'dracut\[W\]' || true; done

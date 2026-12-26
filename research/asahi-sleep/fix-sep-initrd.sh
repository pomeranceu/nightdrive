#!/bin/bash
# apple_sep must not load from the initramfs: before the root NVMe is up it cannot resolve the xART store
# (ENODEV), the enclave never boots, and the kernel vetoes deep sleep (falls back to s2idle). Run as root.
set -eu
echo 'omit_drivers+=" apple-sep apple_sep "' > /etc/dracut.conf.d/90-no-apple-sep.conf
for k in "$@"; do dracut -f "/boot/initramfs-$k.img" "$k"; lsinitrd "/boot/initramfs-$k.img" | grep -c apple-sep || true; done

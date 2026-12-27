#!/bin/bash
# Installs the experimental suspend-to-RAM setup (aurora-silicon/linux PR #3534). Run as root (pkexec).
#  - kernel <ver>-s2r+ as an extra GRUB entry; the default stays 401
#  - device tree: fairydust + the PR's sleep node (additive: 401 ignores it)
#  - aura instead of m1n1 as ESP Stage 2: iBoot restarts a powered-off core in the boot object, and only aura sends
#    it back to Linux. This is global: every kernel boots through aura.
#  - /etc/modprobe.d/apple-sep-readonly.conf: apple_sep only ever opens the SEP store read-only
# Undo: restore-m1n1.sh (here), or from macOS if nothing boots (see README.md › Recovery).
set -eu
SRC=${SRC:-/home/you/Projects/aurora/kernel/linux-s2r}
OUT=${OUT:-/home/you/Projects/aurora/build/build-s2r}
MK=${MK:-}   # e.g. LLVM=1 for a clang build: without it make reconfigures for GCC
DT_NEW=${DT_NEW:-$OUT/arch/arm64/boot/dts/apple/t6000-j314s.dtb}   # the kernel's own DTB
AURA_BIN=${AURA_BIN:-/home/you/Projects/aurora/aura/aura-releases/1.0.0b21/aura.bin}   # official b21 release (local build fails to link)
AURA_DIR=/usr/local/lib/aura
SAFE_DTB=dtb-7.3.4-fairydust+
DEFAULT_K=/boot/vmlinuz-7.3.4-401.asahi.fc45.aarch64+16k

KVER=$(make -s -C "$SRC" O="$OUT" $MK kernelrelease)
S2R_DTB=dtb-$KVER   # kernel-install's 10-devicetree plugin points /boot/dtb at dtb-<new kernel>, so use that name

echo "== device tree $S2R_DTB"
rm -rf "/boot/$S2R_DTB"
mkdir "/boot/$S2R_DTB" && cp -a "/boot/$SAFE_DTB/apple" "/boot/$S2R_DTB/"   # m1n1/aura take only apple/*.dtb; /boot is small
install -m644 "$DT_NEW" "/boot/$S2R_DTB/apple/t6000-j314s.dtb"

echo "== aura as Stage 2"
install -Dm644 "$AURA_BIN" "$AURA_DIR/aura.bin"
cp -n /etc/sysconfig/update-m1n1 /etc/sysconfig/update-m1n1.pre-aura
# update-m1n1 sources this file, so M1N1 must be set here (an env var is overwritten), and kernel updates keep aura
sed -i "s|^M1N1=.*|M1N1=\"$AURA_DIR/aura.bin\"|" /etc/sysconfig/update-m1n1

echo "== apple_sep read-only options"
install -m644 /opt/asahi-sleep/apple-sep-readonly.conf /etc/modprobe.d/apple-sep-readonly.conf

echo "== removing old $KVER modules"
rm -rf "/lib/modules/$KVER"

echo "== kernel $KVER (kernel-install also runs update-m1n1: aura + $S2R_DTB)"
make -s -C "$SRC" O="$OUT" $MK INSTALL_MOD_STRIP=1 modules_install   # unstripped: a 283 MB initramfs, /boot full
install -m644 "$OUT/arch/arm64/boot/Image" "/boot/vmlinuz-$KVER"
install -m644 "$OUT/System.map" "/boot/System.map-$KVER"
install -m644 "$OUT/.config" "/boot/config-$KVER"
kernel-install add "$KVER" "/boot/vmlinuz-$KVER"
[ "$(readlink /boot/dtb)" = "$S2R_DTB" ] || { ln -sfn "$S2R_DTB" /boot/dtb; update-m1n1; }
grubby --set-default "$DEFAULT_K"     # UPDATEDEFAULT=yes made the new one the default
# The aurora DTB has the pmp alias, so the bootloader enables PMP for every kernel; on 401 PMP hangs s2idle.
$OUT/scripts/dtc/dtc -q -I dtb -O dts "$DT_NEW" | grep -qP "^\t\tpmp = " && grubby --update-kernel "$DEFAULT_K" --args modprobe.blacklist=pmp
sed -i 's/^title .*/title Fedora EXPERIMENTAL deep sleep ('"$KVER"')/' /boot/loader/entries/*"$KVER".conf
echo "== done: default $(grubby --default-kernel), dtb $(readlink /boot/dtb)"

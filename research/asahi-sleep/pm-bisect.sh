#!/bin/bash
# One bisect round for the PMP suspend hang, across a reboot. Run as root (pkexec).
#   pm-bisect.sh arm "mod1,mod2" ["extra kernel args"]
#                                  next boot only: PMP device tree + modprobe.blacklist=mod1,mod2 (+ extra) on the 401 entry
#   pm-bisect.sh run               (pm-bisect.service at boot) undoes both first, so the boot after is normal even if
#                                  the test hangs, then runs pm-test.sh devices and logs the result
set -u
K=/boot/vmlinuz-7.3.4-401.asahi.fc45.aarch64+16k
PMP_DTB=dtb-7.3.4-fairydust-hib     # fairydust + pmp alias + skip-suspend on pmp_dart
SAFE_DTB=dtb-7.3.4-fairydust+       # fairydust, no PMP
STATE=/var/lib/pm-bisect/round
DIR=/opt/asahi-sleep                # where these scripts live; edit for your machine
LOG=$DIR/pm-test.log
note() { echo "$(date '+%F %T') $*" >> "$LOG"; sync -f "$LOG"; }

case "${1:-}" in
arm)
    mods=$2 extra=${3:-}
    mkdir -p "$(dirname "$STATE")"
    printf '%s\n%s\n' "$mods" "$extra" > "$STATE"
    grubby --update-kernel="$K" --args="modprobe.blacklist=$mods $extra"
    grubby --set-default "$K" >/dev/null
    ln -sfn "$PMP_DTB" /boot/dtb && update-m1n1 >/dev/null
    systemctl enable pm-bisect.service >/dev/null 2>&1
    note "# armed: blacklist=$mods extra=[$extra]"
    ;;
run)
    [ -f "$STATE" ] || exit 0
    { read -r mods; read -r extra; } < "$STATE"; rm -f "$STATE"
    grubby --update-kernel="$K" --remove-args="modprobe.blacklist=$mods ${extra:-}"
    ln -sfn "$SAFE_DTB" /boot/dtb && update-m1n1 >/dev/null
    sync
    pmp=$(readlink /sys/bus/platform/devices/28e700000.pmp/driver 2>/dev/null | xargs -r basename)
    loaded=$(for m in ${mods//,/ }; do grep -q "^$m " /proc/modules && echo -n "$m "; done)
    note "# round: blacklist=$mods pmp=${pmp:-none} still-loaded=[${loaded}]"
    [ -n "$pmp" ] || { note "# no PMP, test skipped"; exit 0; }
    sleep 45   # let the session settle
    bash "$DIR/pm-test.sh" devices
    note "# round passed (no hang): blacklist=$mods"
    ;;
*) echo "usage: $0 arm MODS | run" >&2; exit 2 ;;
esac

#!/bin/bash
# Unattended S2R test on the s2r kernel (run by s2r-autotest.service at boot, as root).
# armed: the s2r kernel is the GRUB default and the service is enabled. It runs N timed deep sleeps (s2r-test.sh).
# A reset during a sleep reboots into the s2r kernel again; this boot sees the inflight marker, reads the PMU notes
# and stops. Either way it ends by disarming: default kernel back to 401, service disabled (no boot loop).
set -u
ST=/var/lib/s2r-autotest
T=/opt/asahi-sleep/s2r-test.sh
LOG=/opt/asahi-sleep/reports/s2r-test.log
K401=/boot/vmlinuz-7.3.4-401.asahi.fc45.aarch64+16k
N=4
note() { echo "$(date '+%F %T') autotest: $*" >> "$LOG"; sync -f "$LOG"; }
disarm() {
    grubby --set-default "$K401"
    systemctl disable s2r-autotest.service
    note "RESULT: $* (disarmed: default 401, service off)"
}
case "$(uname -r)" in *-s2r+) ;; *) disarm "booted $(uname -r), not the s2r kernel"; exit 0;; esac
mkdir -p "$ST"
if [ -e "$ST/inflight" ]; then
    note "previous boot died in sleep cycle $(cat "$ST/inflight")"
    bash "$T" notes
    rm -f "$ST/inflight"
    disarm "FAIL: reset in cycle"
    exit 0
fi
sleep 90   # let the desktop come up first
for i in $(seq 1 $N); do
    echo "$i" > "$ST/inflight"; sync
    # exit status, not the log: an aborted run leaves the previous run's "rtcwake ok" as the last line
    bash "$T" 30 && rc=0 || rc=$?
    rm -f "$ST/inflight"; sync
    [ $rc -eq 0 ] && tail -1 <(grep 'rtcwake' "$LOG") | grep -q 'rtcwake ok' || { disarm "FAIL: cycle $i did not deep-sleep and wake (rc $rc, see the lines above)"; exit 0; }
    sleep 10
done
dmesg | grep -iE 'apple-sleep|boot object resumes' | tail -20 | sed 's/^/    /' >> "$LOG"
disarm "PASS: $N of $N deep sleeps woke"

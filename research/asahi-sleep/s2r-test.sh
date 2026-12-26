#!/bin/bash
# One timed deep sleep (S2R) on the s2r kernel, woken by the PMU RTC. Run as root (pkexec), with work saved.
#   s2r-test.sh [seconds]       default 30
#   s2r-test.sh notes           only print the PMU step notes (after a reset, before the next sleep)
# The notes are 5 bytes at PMU 0x8308 (a5, last step, detail, attempt, sub-step); they survive a reset, a wake
# overwrites them (0x7e = .wake). Everything is logged, synced, to LOG first, so a reset loses nothing.
set -u
LOG=/opt/asahi-sleep/reports/s2r-test.log
SECS=${1:-30}; [ "$SECS" = notes ] || [ "$SECS" -gt 0 ] 2>/dev/null || { echo "usage: $0 [seconds|notes]"; exit 2; }
note() { echo "$(date '+%F %T') $*" | tee -a "$LOG"; sync -f "$LOG"; }

pmu_nvmem() {
    for d in /sys/bus/nvmem/devices/*; do
        readlink -f "$d/of_node" 2>/dev/null | grep -q 'spmi@2920a1300/pmic@f$' && { echo "$d/nvmem"; return; }
    done
}
notes() {
    local n; n=$(pmu_nvmem)
    [ -n "$n" ] || { echo "no PMU nvmem"; return; }
    dd if="$n" bs=1 skip=$((0x8308)) count=5 2>/dev/null | od -An -tx1 | tr -s ' '
}

[ "${1:-}" = notes ] && { note "notes:$(notes)"; exit 0; }

rtc=$(grep -l apple-pmu /sys/class/rtc/rtc*/name 2>/dev/null | head -1 | xargs -r dirname | xargs -r basename)
[ -n "$rtc" ] || { note "no apple-pmu RTC: is this the s2r kernel? ($(uname -r))"; exit 1; }
# Without apple_sep bound, T6000 deep sleep resets during entry (aurora-silicon/linux#5923). keystore_only=1 opens
# the enclave's store read-only (no xART writes), so macOS Touch ID / keychain records are left alone.
sepdiag() { local d=/sys/bus/platform/devices/396400000.sep/diag; echo "xart=$(cat $d/xart 2>/dev/null) keystore=$(cat $d/keystore 2>/dev/null)"; }
# Options come only from /etc/modprobe.d/apple-sep-readonly.conf: Rust params are set-once, a duplicate fails the load.
grep -q '^apple_sep ' /proc/modules ||
    modprobe apple-sep || note "apple-sep load failed"
grep -q '^apple_sep ' /proc/modules || { note "apple-sep not loaded: no sleep"; exit 1; }
# The enclave refuses sleep (-EBUSY) until it has come up, ~4 s after the load.
for i in $(seq 60); do [ "$(cat /sys/bus/platform/devices/396400000.sep/diag/ready_ms 2>/dev/null || echo 0)" -gt 0 ] 2>/dev/null && break; sleep 0.5; done
# a SEP that never came up makes the kernel veto deep sleep and fall back to s2idle: that is no test
[ "$(cat /sys/bus/platform/devices/396400000.sep/diag/ready_ms 2>/dev/null || echo 0)" -gt 0 ] 2>/dev/null ||
    { note "apple-sep never became ready: no sleep"; exit 1; }
# The daily cmdline has mem_sleep_default=s2idle (daily-aurora.sh); without this the test would only run s2idle.
echo deep > /sys/power/mem_sleep
grep -q '\[deep\]' /sys/power/mem_sleep || { note "mem_sleep is not deep: $(cat /sys/power/mem_sleep)"; exit 1; }
note "=== $(uname -r), mem_sleep: $(cat /sys/power/mem_sleep), rtc $rtc, ${SECS}s, battery $(cat /sys/class/power_supply/macsmc-battery/capacity)%, sep: $(sepdiag)"
note "notes before:$(notes)"
start=$(date +%s)
if rtcwake -d "$rtc" -m mem -s "$SECS" >/dev/null 2>&1; then r=ok; else r="fail $?"; fi
# rtcwake succeeds on an s2idle fallback too (deep vetoed): only a deep entry in this boot's log counts
dmesg | grep 'PM: suspend entry' | tail -1 | grep -q '(deep)' || r="fail: not deep ($(dmesg | grep -o 'deep sleep vetoed.*' | tail -1))"
note "rtcwake $r after $(( $(date +%s) - start ))s; notes after:$(notes); sep: $(sepdiag)"
dmesg | grep -iE 'apple-sleep|apple_sep|wake (source|record)|PM: (suspend|resume)' | tail -8 | sed 's/^/    /' | tee -a "$LOG"
sync -f "$LOG"
[ "$r" = ok ]   # exit status for s2r-autotest.sh

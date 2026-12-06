#!/bin/bash
# measure-sleep.sh – změří spotřebu MacBooku (Asahi Linux) ve spánku a uloží zprávu v Markdownu.
#
# Uspí počítač stejně jako zavření víka (systemctl suspend, s2idle). Probudíš ho sám po libovolné době (klávesa,
# otevření víka): hodiny MacBooku (macsmc-rtc) pod Asahi budík neumí (chybí wakealarm), rtcwake hlásí Invalid
# argument. Z baterie (macsmc-battery) spočítá spotřebovanou energii, průměrný odběr a ztrátu v % za hodinu.
# Zpráva (reports/*.md) obsahuje i model, jádro, stav cpuidle a záznam jádra ze spánku – dá se vložit do issue
# nebo PR (např. aurora-silicon/linux#2715 chce „in-sleep power measurement“).
#
# Podmínky pro platné měření: nabíječka ODPOJENÁ, baterie aspoň 30 %, nic důležitého neběží (počítač se uspí).
set -euo pipefail

BAT=/sys/class/power_supply/macsmc-battery
AC=/sys/class/power_supply/macsmc-ac/online
DIR="$(cd "$(dirname "$0")" && pwd)/reports"
mkdir -p "$DIR"
OUT="$DIR/sleep-$(date +%Y%m%d-%H%M).md"

die() { echo "✘ $*" >&2; exit 1; }
[[ -r $BAT/energy_now ]] || die "Baterie $BAT nenalezena."
[[ $(cat "$AC" 2>/dev/null) == 0 ]] || die "Odpoj nabíječku: s ní se spotřeba ve spánku změřit nedá."
cap=$(cat "$BAT/capacity"); (( cap >= 30 )) || die "Baterie má jen $cap %, nabij ji aspoň na 30 %."

cpuidle() {   # součet použití a času v každém stavu přes všechna jádra
    for s in /sys/devices/system/cpu/cpu0/cpuidle/state*; do
        n=$(cat "$s/name"); u=0; t=0
        for c in /sys/devices/system/cpu/cpu[0-9]*/cpuidle/${s##*/}; do
            u=$(( u + $(cat "$c/usage") )); t=$(( t + $(cat "$c/time") ))
        done
        echo "$n|$u|$t"   # | : jméno stavu má mezeru (CPU PD)
    done
}

echo "Počítač se za 5 s uspí. Nech ho spát aspoň 20 minut (přesnější 30–60), pak ho probuď klávesou"
echo "nebo otevřením víka a po přihlášení počkej ~20 s na výsledek. Víko klidně zavři."
sleep 5

e0=$(cat "$BAT/energy_now"); c0=$cap; t0=$(date +%s); idle0=$(cpuidle)
ok0=$(cat /sys/power/suspend_stats/success 2>/dev/null || echo 0)
fail0=$(cat /sys/power/suspend_stats/fail 2>/dev/null || echo 0)
since=$(date '+%Y-%m-%d %H:%M:%S')

systemctl suspend                                      # usne jako po zavření víka
# po probuzení: počkat na dokončený spánek (suspend_stats) a pak ještě, než se měřidlo baterie vzpamatuje
for _ in $(seq 1 100000); do
    (( $(cat /sys/power/suspend_stats/success 2>/dev/null || echo 0) > ok0 )) && break
    (( $(cat /sys/power/suspend_stats/fail 2>/dev/null || echo 0) > fail0 )) && die "Uspání se nepovedlo (suspend_stats/fail)."
    sleep 1
done
sleep 20

t1=$(date +%s); e1=$(cat "$BAT/energy_now"); c1=$(cat "$BAT/capacity"); idle1=$(cpuidle)
ok1=$(cat /sys/power/suspend_stats/success 2>/dev/null || echo 0)
efull=$(cat "$BAT/energy_full")
MIN=$(( (t1 - t0) / 60 ))
(( MIN >= 5 )) || echo "! Spánek byl kratší než 5 minut – výsledek bude nepřesný."

python3 - "$OUT" "$MIN" "$t0" "$t1" "$e0" "$e1" "$c0" "$c1" "$efull" "$ok0" "$ok1" "$since" <<'PY' "$idle0" "$idle1"
import sys, subprocess, platform
out, mins, t0, t1, e0, e1, c0, c1, efull, ok0, ok1, since = sys.argv[1:13]
idle0, idle1 = sys.argv[13], sys.argv[14]
t0, t1, e0, e1, efull = int(t0), int(t1), int(e0), int(e1), int(efull)
hours = (t1 - t0) / 3600
used_wh = (e0 - e1) / 1e6
watts = used_wh / hours if hours > 0 else 0
pct_h = used_wh / (efull / 1e6) * 100 / hours if hours > 0 else 0

def sh(cmd):
    try:
        return subprocess.run(cmd, shell=True, capture_output=True, text=True, timeout=20).stdout.strip()
    except Exception as e:
        return f"({e})"

model = sh("tr -d '\\0' < /proc/device-tree/model")
compat = sh("tr '\\0' ' ' < /proc/device-tree/compatible")
kernel = platform.release()
mem_sleep = sh("cat /sys/power/mem_sleep")
radios = "yes (Wi-Fi + Bluetooth rfkill-blocked during sleep)" if __import__("os").path.exists("/etc/systemd/system-sleep/radios-off") else "no"
i0 = {l.split("|")[0]: l.split("|")[1:] for l in idle0.splitlines() if "|" in l}
i1 = {l.split("|")[0]: l.split("|")[1:] for l in idle1.splitlines() if "|" in l}
idle_rows = "\n".join(f"| {n} | {int(i1[n][0]) - int(i0[n][0])} | {(int(i1[n][1]) - int(i0[n][1])) / 1e6:.0f} s |"
                      for n in i1 if n in i0)
klog = sh(f"journalctl -k --since '{since}' --no-pager -o short-monotonic | grep -iE 'PM:|suspend|resume|s2idle|wake|genpd|dcp|asahi|error|fail' | tail -60")

report = f"""# s2idle power measurement – {model}

| | |
|---|---|
| Model | {model} (`{compat}`) |
| Kernel | `{kernel}` |
| mem_sleep | `{mem_sleep}` |
| radios-off sleep hook | {radios} |
| Duration | {hours * 60:.1f} min (suspend → wake by user, incl. ~20 s after resume) |
| Successful suspends during test | {int(ok1) - int(ok0)} |
| Battery energy | {e0 / 1e6:.3f} Wh → {e1 / 1e6:.3f} Wh (full: {efull / 1e6:.2f} Wh) |
| Capacity | {c0} % → {c1} % |
| **Energy used** | **{used_wh:.3f} Wh** |
| **Average power in sleep** | **{watts:.2f} W** |
| **Battery drain** | **{pct_h:.2f} % / hour** |

Method: on battery, `systemctl suspend` (same path as closing the lid), woken manually (macsmc-rtc has no wakealarm),
energy from `macsmc-battery/energy_now` before suspend and ~20 s after resume.
Note: includes the suspend/resume transitions; longer runs give a more accurate in-sleep figure.

## cpuidle during the test (all CPUs)

| state | entries | time |
|---|---|---|
{idle_rows}

## Kernel log during the test

```
{klog}
```
"""
open(out, "w").write(report)
print(f"\nSpotřeba ve spánku: {watts:.2f} W průměr, {pct_h:.2f} % baterie za hodinu ({used_wh:.3f} Wh za {hours * 60:.0f} min)")
print(f"Zpráva: {out}")
PY

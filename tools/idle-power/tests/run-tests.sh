#!/bin/sh
# Host test for idle-power: fake panel, cpufreq tree and sysfs; real decision
# logic. DO_POWEROFF=0 keeps the host from being powered off while we probe the
# 15 % shutdown decision.
set -u

here=$(cd "$(dirname "$0")" && pwd)
script="$here/../idle-power"
work=$(mktemp -d "${TMPDIR:-/tmp}/idle-power-test.XXXXXX")
trap 'rm -rf "$work"' EXIT
fails=0

make_fake() { # blank: 0=lit 1=blank ; battery: % ; status
	root=$work/fake
	rm -rf "$root"
	mkdir -p "$root/panel" "$root/cpufreq/policy0" "$root/cpufreq/policy6" \
		"$root/sysfs/mt6359_fg" "$root/sysfs/fuel-gauge"
	printf '%s\n' "$1" > "$root/panel/bl_power"
	printf '%s\n' 2000000 > "$root/cpufreq/policy0/scaling_max_freq"
	printf '%s\n' 500000 > "$root/cpufreq/policy0/cpuinfo_min_freq"
	printf '%s\n' 2050000 > "$root/cpufreq/policy6/scaling_max_freq"
	printf '%s\n' 774000 > "$root/cpufreq/policy6/cpuinfo_min_freq"
	echo Battery > "$root/sysfs/mt6359_fg/type"
	printf '%s\n' "$2" > "$root/sysfs/mt6359_fg/capacity"
	printf '%s\n' "$3" > "$root/sysfs/mt6359_fg/status"
	echo Battery > "$root/sysfs/fuel-gauge/type"
	echo 3878000 > "$root/sysfs/fuel-gauge/voltage_now"
}

run_again() { # reuse the existing fake, only change panel/status
	printf '%s\n' "$1" > "$root/panel/bl_power"
	printf '%s\n' "$2" > "$root/sysfs/mt6359_fg/status"
	PANEL=$root/panel CPUFREQ=$root/cpufreq SYSFS=$root/sysfs \
		RUNDIR=$work/run CONF=$work/empty.conf INTERVAL=1 DO_POWEROFF=0 \
		sh "$script" --once >"$work/log" 2>&1
}

run_once() { # blank, capacity, status
	make_fake "$@"
	run_again "$1" "$3"
}

check() { # name, got, want
	if [ "$2" = "$3" ]; then
		echo "PASS  $1 ($2)"
	else
		echo "FAIL  $1: got '$2', want '$3'"
		sed 's/^/      /' "$work/log"
		fails=$((fails + 1))
	fi
}

: > "$work/empty.conf"

# Lit panel: max frequency untouched, no saved state.
run_once 0 60 Discharging
check "lit panel keeps max (policy0)" \
	"$(cat "$root/cpufreq/policy0/scaling_max_freq")" "2000000"
check "lit panel keeps max (policy6)" \
	"$(cat "$root/cpufreq/policy6/scaling_max_freq")" "2050000"
check "lit panel saves nothing" "0" \
	"$(find "$work/run" -name '*.max' 2>/dev/null | wc -l)"

# Blank panel: max is clamped to the minimum OPP and the original is saved.
run_once 4 60 Discharging
check "blank panel clamps max to min (policy0)" \
	"$(cat "$root/cpufreq/policy0/scaling_max_freq")" "500000"
check "blank panel clamps max to min (policy6)" \
	"$(cat "$root/cpufreq/policy6/scaling_max_freq")" "774000"
check "blank panel saved originals" "2" \
	"$(find "$work/run" -name '*.max' 2>/dev/null | wc -l)"
check "saved policy0 original" "2000000" \
	"$(cat "$work/run/policy0.max" 2>/dev/null)"
check "saved policy6 original" "2050000" \
	"$(cat "$work/run/policy6.max" 2>/dev/null)"

# Panel lit again (same saved state): max restored, saved files gone.
run_again 0 Discharging
check "lit panel restores max (policy0)" \
	"$(cat "$root/cpufreq/policy0/scaling_max_freq")" "2000000"
check "lit panel restores max (policy6)" \
	"$(cat "$root/cpufreq/policy6/scaling_max_freq")" "2050000"
check "lit panel cleared saved state" "0" \
	"$(find "$work/run" -name '*.max' 2>/dev/null | wc -l)"

# Shutdown decision at 15 % on battery, poweroff disabled: no systemctl call.
run_once 4 15 Discharging
grep -q 'powering off' "$work/log" && echo "PASS  15 % poweroff log" || {
	echo "FAIL  15 % poweroff log"
	cat "$work/log"
	fails=$((fails + 1))
}

# 16 % — above LOW: no shutdown decision.
run_once 4 16 Discharging
if grep -q 'powering off' "$work/log"; then
	echo "FAIL  16 % must not power off"
	cat "$work/log"
	fails=$((fails + 1))
else
	echo "PASS  16 % no shutdown"
fi

# 15 % but charging: no shutdown.
run_once 4 15 Charging
if grep -q 'powering off' "$work/log"; then
	echo "FAIL  15 % while charging must not power off"
	cat "$work/log"
	fails=$((fails + 1))
else
	echo "PASS  15 % charging no shutdown"
fi

# Gauge choice: stand-in (voltage-only) first, capacity only on mt6359_fg.
root=$work/fake
rm -rf "$root"
mkdir -p "$root/panel" "$root/cpufreq/policy0" \
	"$root/sysfs/mt6359_fg" "$root/sysfs/fuel-gauge"
echo 4 > "$root/panel/bl_power"
echo 2000000 > "$root/cpufreq/policy0/scaling_max_freq"
echo 500000 > "$root/cpufreq/policy0/cpuinfo_min_freq"
echo Battery > "$root/sysfs/mt6359_fg/type"
echo 15 > "$root/sysfs/mt6359_fg/capacity"
echo Discharging > "$root/sysfs/mt6359_fg/status"
echo Battery > "$root/sysfs/fuel-gauge/type"
echo 3878000 > "$root/sysfs/fuel-gauge/voltage_now"
PANEL=$root/panel CPUFREQ=$root/cpufreq SYSFS=$root/sysfs \
	RUNDIR=$work/run2 CONF=$work/empty.conf DO_POWEROFF=0 \
	sh "$script" --once >"$work/log2" 2>&1
if grep -q 'powering off' "$work/log2"; then
	echo "PASS  gauge preferred over voltage-only stand-in"
else
	echo "FAIL  stand-in first must still use mt6359_fg"
	cat "$work/log2"
	fails=$((fails + 1))
fi

echo
echo "$fails check(s) failed"
exit "$fails"

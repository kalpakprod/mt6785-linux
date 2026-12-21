#!/bin/sh
# Host test for poco-charge-limit: fake sysfs, real decision logic.
# The gauge supply (mt6359_fg) must be preferred over the voltage-only stand-in,
# and the 88 % / 40 % hysteresis must hold across calls (persistent state).
set -u

here=$(cd "$(dirname "$0")" && pwd)
script="$here/../poco-charge-limit"
work=$(mktemp -d "${TMPDIR:-/tmp}/charge-limit-test.XXXXXX")
trap 'rm -rf "$work"' EXIT
fails=0

make_sysfs() {
	root=$work/sys-$1
	rm -rf "$root"
	mkdir -p "$root/mt6360-charger" "$root/fuel-gauge" "$root/mt6359_fg"
	echo USB > "$root/mt6360-charger/type"
	echo 1 > "$root/mt6360-charger/online"
	echo "[auto] inhibit-charge" > "$root/mt6360-charger/charge_behaviour"
	echo 500000 > "$root/mt6360-charger/constant_charge_current"
	echo 4350000 > "$root/mt6360-charger/constant_charge_voltage"
	echo 1000000 > "$root/mt6360-charger/input_current_limit"
	echo Battery > "$root/fuel-gauge/type"
	echo 3878000 > "$root/fuel-gauge/voltage_now"
	echo Battery > "$root/mt6359_fg/type"
	echo 82 > "$root/mt6359_fg/capacity"
	echo 320 > "$root/mt6359_fg/temp"
	if [ "$1" = stand-in-first ]; then
		mv "$root/fuel-gauge" "$work/x1"
		mv "$root/mt6359_fg" "$work/x2"
		mv "$work/x2" "$root/fuel-gauge"
		mv "$work/x1" "$root/mt6359_fg"
	fi
	printf '%s\n' "$root"
}

run_once() { # root, rundir, conf, capacity
	echo "$4" > "$1/mt6359_fg/capacity"
	SYSFS=$1 RUNDIR=$2 CONF=$3 INTERVAL=1 \
		sh "$script" --once >"$work/log" 2>&1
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

none=$work/none.conf
root=$(make_sysfs gauge-first)
R=$work/run-hysteresis

run_once "$root" "$R" "$none" 88
check "88 % inhibits charger" "$(cat "$root/mt6360-charger/charge_behaviour")" "inhibit-charge"

run_once "$root" "$R" "$none" 60
check "60 % keeps inhibit-charge" "$(cat "$root/mt6360-charger/charge_behaviour")" "inhibit-charge"

run_once "$root" "$R" "$none" 40
check "40 % -> auto" "$(cat "$root/mt6360-charger/charge_behaviour")" "auto"

run_once "$root" "$R" "$none" 60
check "60 % keeps auto" "$(cat "$root/mt6360-charger/charge_behaviour")" "auto"

run_once "$root" "$R" "$none" 87
check "87 % still auto" "$(cat "$root/mt6360-charger/charge_behaviour")" "auto"

run_once "$root" "$R" "$none" 88
check "88 % inhibits again" "$(cat "$root/mt6360-charger/charge_behaviour")" "inhibit-charge"

# Stand-in first: the supply choice must still take the gauge (which answers
# capacity) and not the voltage-only fuel-gauge.
root=$(make_sysfs stand-in-first)
run_once "$root" "$work/run-standin" "$none" 88
check "stand-in-first uses gauge -> inhibit" \
	"$(cat "$root/mt6360-charger/charge_behaviour")" "inhibit-charge"

# Kernel show format: active entry is bracketed. At 88 % with already active
# inhibit-charge it must not need a write; at 40 % with active auto likewise.
root=$(make_sysfs gauge-first)
echo "auto [inhibit-charge]" > "$root/mt6360-charger/charge_behaviour"
run_once "$root" "$work/run-br1" "$none" 88
check "bracketed active inhibit recognized" \
	"$(cat "$root/mt6360-charger/charge_behaviour")" "auto [inhibit-charge]"

root=$(make_sysfs gauge-first)
echo "[auto] inhibit-charge" > "$root/mt6360-charger/charge_behaviour"
run_once "$root" "$work/run-br2" "$none" 40
check "bracketed active auto recognized" \
	"$(cat "$root/mt6360-charger/charge_behaviour")" "[auto] inhibit-charge"

# Charger parameters: the MT6360 power-up defaults (500 mA / 4.35 V) must be
# replaced with the fast-charge settings.
root=$(make_sysfs gauge-first)
run_once "$root" "$work/run-chg" "$none" 60
check "ICHG programmed to 2 A" \
	"$(cat "$root/mt6360-charger/constant_charge_current")" "2000000"
check "CV programmed to 4.45 V" \
	"$(cat "$root/mt6360-charger/constant_charge_voltage")" "4450000"
check "AICR programmed to 2 A" \
	"$(cat "$root/mt6360-charger/input_current_limit")" "2000000"
check "charge behaviour still auto at 60 %" \
	"$(cat "$root/mt6360-charger/charge_behaviour")" "[auto] inhibit-charge"

# Config overrides for the charger parameters.
root=$(make_sysfs gauge-first)
printf 'ICHG=1500000\nCV=4400000\nAICR=1500000\n' > "$work/conf-chg"
run_once "$root" "$work/run-chg-conf" "$work/conf-chg" 60
check "config ICHG override" \
	"$(cat "$root/mt6360-charger/constant_charge_current")" "1500000"
check "config CV override" \
	"$(cat "$root/mt6360-charger/constant_charge_voltage")" "4400000"
check "config AICR override" \
	"$(cat "$root/mt6360-charger/input_current_limit")" "1500000"

# Config override: HIGH=50 LOW=45 reproduces the older proposal semantics.
root=$(make_sysfs gauge-first)
printf 'HIGH=50\nLOW=45\n' > "$work/conf50"
run_once "$root" "$work/run-50" "$work/conf50" 46
check "config 50/45: 46 % left alone" \
	"$(cat "$root/mt6360-charger/charge_behaviour")" "[auto] inhibit-charge"
run_once "$root" "$work/run-50" "$work/conf50" 52
check "config 50/45: 52 % inhibits" \
	"$(cat "$root/mt6360-charger/charge_behaviour")" "inhibit-charge"

echo
echo "$fails check(s) failed"
exit "$fails"

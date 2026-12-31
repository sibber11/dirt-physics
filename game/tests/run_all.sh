#!/bin/sh
# Usage: tests/run_all.sh /path/to/godot
# Runs what needs no GPU headless, three at a time, then the dirt scenarios one by one in a minimized window.
cd "$(dirname "$0")/.." || exit 1
godot=$1; out=$(mktemp -d)
headless="drive-1 tumble-1 tumble-2 map-1 cliff-1 trees-1 grass-1 water-1 shrubs-1 truck-1 player-1 player-2 onfoot-1 ram-1 landing-1 hung-1 jeep-1 jeep-2 engine-1 engine-2 world-1 world-2"
windowed="single-1 escape-1 repeat-1 chain-1 stress-1 limit-1 starved-1 controls-1 push-1 push-2 fill-1 cut-1 cut-2 raised-1 gears-1 haul-1 catch-1 loader-1 scoop-1 serve-1 heap-1 soft-1 roll-1 soils-1 sandpit-1 slide-1 slide-2 dust-1 sound-1"
export godot out
run='s=$0; "$godot" $1 --path . --fixed-fps 60 -s tests/behaviour.gd -- "${s%-*}" "${s#*-}" >"$out/$s" 2>&1'
printf '%s\n' $headless | xargs -P 3 -I{} sh -c "$run" {} --headless
for s in $windowed; do sh -c "$run" "$s" ""; done
fail=0
for s in $headless $windowed; do
	echo "== $s"; grep -E '^(PASS|FAIL|INFO)|ERROR' "$out/$s"
	grep -q '^FAILURES: 0$' "$out/$s" || { echo "NOT CLEAN: $s"; fail=1; }
done
exit $fail

#!/bin/sh
# Usage: tests/run_all.sh /path/to/godot   (runs every scenario at once)
cd "$(dirname "$0")/.." || exit 1
godot=$1; out=$(mktemp -d); pids=""
runs="single-1 repeat-1 repeat-2 repeat-4 repeat-7 repeat-8 chain-1 stress-1 drive-1 push-1 push-2 fill-1 fill-3 tumble-1 tumble-2 limit-1 starved-1 controls-1 gears-1 gears-2 map-1 cliff-1 trees-1 grass-1 water-1 shrubs-1 truck-1 haul-1 catch-1 loader-1 scoop-1 serve-1 player-1 player-2 onfoot-1 cut-1 cut-2 ram-1 raised-1 landing-1 heap-1 heap-2 hung-1 soft-1 soft-2 roll-1 roll-2 soils-1 soils-2 sandpit-1 sandpit-2 jeep-1 jeep-2 melt-1 melt-2 dust-1 sound-1 engine-1 engine-2 world-1 world-2 rubble-1 rubble-2 slide-1 slide-2"
for s in $runs; do
	"$godot" --headless --path . -s tests/behaviour.gd -- ${s%-*} ${s#*-} >"$out/$s" 2>&1 & pids="$pids $!"
done
fail=0
for p in $pids; do wait "$p" || fail=1; done
for s in $runs; do
	echo "== $s"; grep -vE '^$|^Godot Engine' "$out/$s"
	grep -q '^FAILURES: 0$' "$out/$s" || { echo "NOT CLEAN: $s"; fail=1; }
done
exit $fail

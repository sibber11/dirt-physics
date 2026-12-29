class_name VehicleEngine
extends RefCounted
## Three gears and an engine that is dragged down to a crawl, but never dies, when a gear is too weak
## for the dirt it moves. The numbers start out as the dozer's.

const GEARS := 3
const IDLE := 800.0
const FULL := 2000.0
const BOGGED := 500.0
## Engine speed lost for each full load over what the gear can pull.
const DRAG := 7500.0
const SPOOL_UP := 2500.0
const SPOOL_DOWN := 1000.0

var top_speed: Array[float] = [5.0, 9.0, 13.0]
## Dirt (radius cubed) each gear can move at full engine speed.
var pull: Array[float] = [32.0, 11.0, 6.0]
var fuel := &"diesel"
var tone := 1.0
var gear := 2
var rpm := IDLE


## 1 means the gear is pushing all it can.
func strain(dirt: float) -> float:
	return dirt / pull[gear - 1]


func shift(to: int) -> void:
	gear = clampi(to, 1, GEARS)


func is_bogged() -> bool:
	return rpm < IDLE


func run(throttle: float, dirt: float, delta: float) -> void:
	var wanted := lerpf(IDLE, FULL, absf(throttle))
	# Backing away from the pile takes no effort.
	if throttle > 0.0:
		wanted -= maxf(0.0, strain(dirt) - 1.0) * DRAG
	wanted = maxf(wanted, BOGGED)
	rpm = move_toward(rpm, wanted, (SPOOL_UP if wanted > rpm else SPOOL_DOWN) * delta)


func track_speed(throttle: float, dirt: float) -> float:
	var speed := throttle * top_speed[gear - 1] * rpm / FULL
	return speed * (1.0 - 0.65 * clampf(strain(dirt), 0.0, 1.0) if throttle > 0.0 else 0.8)

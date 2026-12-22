class_name VehicleEngine
extends RefCounted
## Three gears and an engine that is dragged down, and finally stalls, when a gear is too weak
## for the dirt it moves. The numbers start out as the dozer's.

const GEARS := 3
const IDLE := 800.0
const FULL := 2000.0
const STALL := 500.0
## Engine speed lost for each full load over what the gear can pull.
const DRAG := 7500.0
const SPOOL_UP := 2500.0
const SPOOL_DOWN := 1000.0
const START_TIME := 1.0

var top_speed: Array[float] = [5.0, 9.0, 13.0]
## Dirt (radius cubed) each gear can move at full engine speed.
var pull: Array[float] = [32.0, 11.0, 6.0]
var gear := 2
var rpm := IDLE
var stalled := false
var _starting := 0.0


## 1 means the gear is pushing all it can.
func strain(dirt: float) -> float:
	return dirt / pull[gear - 1]


func shift(to: int) -> void:
	gear = clampi(to, 1, GEARS)


func start() -> void:
	if stalled and _starting <= 0.0:
		_starting = START_TIME


func is_starting() -> bool:
	return _starting > 0.0


func run(throttle: float, dirt: float, delta: float) -> void:
	if stalled:
		rpm = move_toward(rpm, 0.0, SPOOL_DOWN * delta)
		if _starting > 0.0:
			_starting -= delta
			if _starting <= 0.0:
				stalled = false
				rpm = IDLE
		return
	var wanted := lerpf(IDLE, FULL, absf(throttle))
	# Backing away from the pile takes no effort.
	if throttle > 0.0:
		wanted -= maxf(0.0, strain(dirt) - 1.0) * DRAG
	rpm = move_toward(rpm, wanted, (SPOOL_UP if wanted > rpm else SPOOL_DOWN) * delta)
	if rpm < STALL:
		stalled = true


func track_speed(throttle: float, dirt: float) -> float:
	if stalled:
		return 0.0
	var speed := throttle * top_speed[gear - 1] * clampf(rpm / FULL, 0.25, 1.0)
	return speed * (1.0 - 0.65 * clampf(strain(dirt), 0.0, 1.0) if throttle > 0.0 else 0.8)

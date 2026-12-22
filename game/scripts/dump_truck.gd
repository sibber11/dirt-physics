class_name DumpTruck
extends Vehicle
## Hauls dirt. Clods that fall into the bed stay there, and the truck can also load itself from
## the ground behind it. Tipping the bed turns the load back into clods.

## Dirt, as radius cubed, that fits in the bed as a full heap.
const CAPACITY := 12.0
## Inside of the bed, with room for the heap on top.
const BED := AABB(Vector3(-2.2, 2.2, -1.3), Vector3(4.4, 2.6, 5.6))
const TURN_RADIUS := 9.0
const TIP_ANGLE := 0.9
const TIP_SPEED := 0.8
## Dirt slides out once the bed is this steep.
const SLIDE_ANGLE := 0.4
## Ticks between two clods sliding out, and between two bites of the ground.
const SPILL_EVERY := 2
const BITE_EVERY := 15
## Half size of a bite. The depth is mostly above the ground, for piles.
const BITE := Vector3(2.6, 0.6, 1.3)
const BITE_DEPTH := 0.3
## Middles of the bites behind the truck. They take turns, so the hole stays shallow.
const BITE_Z: Array[float] = [6.4, 9.0]
const LOADING_SPEED := 1.5

## 0 with the bed down, TIP_ANGLE when fully tipped.
var tip := 0.0
## Dirt taken straight from the ground.
var dug := 0.0
## Dirt tipped out again.
var dumped := 0.0

var _model := DumpTruckModel.new()
var _bites := 0
var _tidy_at := 0


func _init() -> void:
	super()
	side_x = DumpTruckModel.WHEEL_X
	engine.top_speed = [7.0, 12.0, 17.0]
	# A full bed is slow in third gear but never stalls the engine.
	engine.pull = [36.0, 18.0, 12.0]
	outlines = [Rect2(-2.7, -4.6, 5.4, 9.2)]
	_add_box(self, Vector3(0, 1.6, 0), Vector3(4.2, 1.1, 8.8))
	_add_box(self, Vector3(0, 3.5, -3.1), Vector3(4.2, 2.8, 2.4))
	for side: float in [-1.0, 1.0]:
		_add_box(self, Vector3(side * 2.4, 2.9, 1.5), Vector3(0.3, 1.6, 6.0))
	_add_box(self, Vector3(0, 2.9, 4.4), Vector3(4.8, 1.6, 0.3))
	add_child(_model)


func room() -> float:
	return maxf(0.0, CAPACITY - load_dirt)


## Turns like a car: only while rolling, and the other way round in reverse.
func _target_spin() -> float:
	return -steer * clampf(forward_speed() / TURN_RADIUS, -1.0, 1.0)


func help() -> String:
	return "WASD drive   hold E load from behind   hold Q tip the bed   X flip upright   1 2 3 gears   G start engine"


func status() -> String:
	return "bed %.0f%% full%s   %s" % [load_dirt / CAPACITY * 100.0, "   tipping" if tip > 0.0 else "", engine_text()]


func _work(delta: float) -> void:
	tip = move_toward(tip, TIP_ANGLE if lift < 0.0 else 0.0, TIP_SPEED * delta)
	if tip == 0.0:
		load_dirt += _clods.collect(global_transform, BED, room())
		if lift > 0.0 and _tick % BITE_EVERY == 0:
			_bite()
	elif tip > SLIDE_ANGLE and load_dirt > 0.0 and _tick % SPILL_EVERY == 0:
		_spill()
	if _tick == _tidy_at:
		_terrain.tidy(global_transform * Vector3(0, 0, BITE_Z[0]))


## Moves a layer of the ground behind the truck into the bed.
func _bite() -> void:
	if room() <= 0.0 or linear_velocity.length() > LOADING_SPEED:
		return
	_bites += 1
	var spot := global_transform * Vector3(0, 3.0, BITE_Z[_bites % BITE_Z.size()])
	var hit := _terrain.raycast_down(spot, 10.0)
	if hit.is_empty():
		return
	var depth := BITE_DEPTH * minf(1.0, room())
	var frame := Transform3D(global_basis, hit.position + global_basis.y * (BITE.y - depth))
	var dirt := _terrain.scoop(frame, BITE) / VOLUME_PER_DIRT
	load_dirt += dirt
	dug += dirt
	if dirt > 0.05 and _tidy_at < _tick:
		_tidy_at = _tick + 45


func _spill() -> void:
	var spot := global_transform * Vector3(randf_range(-1.8, 1.8), 1.6, randf_range(5.2, 6.2))
	var used := _clods.spill(load_dirt, _terrain.surface_above(spot), linear_velocity + global_basis.z * 2.5)
	load_dirt = maxf(0.0, load_dirt - used)
	dumped += used


func _process(delta: float) -> void:
	_model.pose(tip, load_dirt / CAPACITY, steer)
	if grounded > 0:
		_model.roll(forward_speed() * delta)

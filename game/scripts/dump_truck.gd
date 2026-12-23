class_name DumpTruck
extends Vehicle
## Hauls dirt. Clods that fall into the bed stay there, and the truck can also load itself from
## the ground behind it. Tipping the bed turns the load back into clods.

## Dirt, as radius cubed, that fits in the bed as a full heap.
const CAPACITY := 12.0
## Inside of the bed, with room for the heap on top, measured from the heap.
const BED := AABB(Vector3(-2.3, -0.4, -5.6), Vector3(4.6, 3.2, 5.7))
## The heap, measured from the hinge of the bed.
const HEAP_AREA := Rect2(-2.3, -5.62, 4.6, 5.68)
const HEAP_AT := Transform3D(Basis.IDENTITY, Vector3(0, 0.23, 0))
const WALLS := 1.5
## Volume shown per unit of dirt. A full bed is heaped above its walls.
const HEAP_BULK := 3.9
const TURN_RADIUS := 9.0
const TIP_ANGLE := 0.9
const TIP_SPEED := 0.8
## Dirt slides out once the bed is this steep.
const SLIDE_ANGLE := 0.4
## Ticks between two bites of the ground, chunks thrown into the bed per tick, and their time in the air:
## long enough to clear the tailgate from close by.
const THROWS_PER_TICK := 6
const THROW_TIME := 1.4
const BITE_EVERY := 15
## Half size of a bite. The depth is mostly above the ground, for piles.
const BITE := Vector3(2.6, 0.6, 1.3)
const BITE_DEPTH := 0.3
## Middles of the bites behind the truck. They take turns, so the hole stays shallow.
const BITE_Z: Array[float] = [6.4, 9.0]
const LOADING_SPEED := 1.5

## 0 with the bed down, TIP_ANGLE when fully tipped.
var tip := 0.0

var _model := DumpTruckModel.new()
var _bites := 0
## Dirt bitten off that still has to be thrown, and where it was.
var _bitten := 0.0
var _bite_at := Transform3D.IDENTITY


func _init() -> void:
	super()
	capacity = CAPACITY
	heap = DirtHeap.new(HEAP_AREA, [WALLS, WALLS, WALLS + 0.5, WALLS], HEAP_BULK)
	heap.pour_speed = 1.8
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


## Turns like a car: only while rolling, and the other way round in reverse.
func _target_spin() -> float:
	return -steer * clampf(forward_speed() / TURN_RADIUS, -1.0, 1.0)


func help() -> String:
	return "WASD drive   hold E load from behind   hold Q tip the bed   X flip upright   1 2 3 gears   G start engine"


func status() -> String:
	return "bed %.0f%% full%s   %s" % [load_dirt / CAPACITY * 100.0, "   tipping" if tip > 0.0 else "", engine_text()]


func _work(delta: float) -> void:
	tip = move_toward(tip, TIP_ANGLE if lift < 0.0 else 0.0, TIP_SPEED * delta)
	if tip == 0.0 and lift > 0.0 and _tick % BITE_EVERY == 0:
		_bite()
	_throw()
	# The tailgate opens to let the load out.
	heap.set_rim(3, 0.0 if tip > 0.0 else WALLS)
	_work_heap(global_transform * _bed_at() * HEAP_AT, BED, tip > SLIDE_ANGLE, delta)


func _bed_at() -> Transform3D:
	return Transform3D(Basis(Vector3.RIGHT, tip), DumpTruckModel.HINGE)


func _work_spot() -> Vector3:
	return global_transform * Vector3(0, 0, BITE_Z[0])


## Breaks a layer off the ground behind the truck.
func _bite() -> void:
	if not _wants_dirt() or _bitten > 0.0 or linear_velocity.length() > LOADING_SPEED:
		return
	_bites += 1
	var spot := global_transform * Vector3(0, 3.0, BITE_Z[_bites % BITE_Z.size()])
	var hit := _terrain.raycast_down(spot, 10.0)
	if hit.is_empty():
		return
	var depth := BITE_DEPTH * minf(1.0, room())
	_bite_at = Transform3D(global_basis, hit.position)
	_bitten += _take_ground(Transform3D(global_basis, hit.position + global_basis.y * (BITE.y - depth)), BITE)


## Throws the bitten dirt over the tailgate in chunks.
func _throw() -> void:
	for i in THROWS_PER_TICK:
		if _bitten <= 0.0:
			return
		var from := _bite_at * Vector3(randf_range(-0.9, 0.9) * BITE.x, 0.1, randf_range(-0.9, 0.9) * BITE.z)
		var to := global_transform * Vector3(randf_range(-1.6, 1.6), 3.2, randf_range(-0.6, 3.0))
		var used := _clods.throw_chunk(_bitten, from, to, THROW_TIME * randf_range(0.95, 1.1))
		if used <= 0.0:
			return
		_bitten = maxf(0.0, _bitten - used)


func _process(delta: float) -> void:
	_model.pose(tip, steer)
	heap.transform = _bed_at() * HEAP_AT
	if grounded > 0:
		_model.roll(forward_speed() * delta)

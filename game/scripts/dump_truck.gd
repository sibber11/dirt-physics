class_name DumpTruck
extends Vehicle
## Hauls dirt. Clods that fall into the bed stay there, and the truck can also load itself from
## the ground behind it. Tipping the bed turns the load back into clods.

## Dirt, as radius cubed, that fits in the bed as a full heap.
const CAPACITY := 8.0
const BED := AABB(Vector3(-2.3, 0.1, -5.62), Vector3(4.6, 3.0, 5.72))
const SHELL: Array[AABB] = [
	AABB(Vector3(-2.1, 1.05, -4.4), Vector3(4.2, 1.1, 8.8)),
	AABB(Vector3(-2.1, 2.1, -4.3), Vector3(4.2, 2.8, 2.4)),
]
const UNSEEN_WALLS := 1.85
const BED_SHELL: Array[AABB] = [
	AABB(Vector3(-2.6, -0.2, -5.9), Vector3(5.2, 0.43, 6.0)),
	AABB(Vector3(-2.6, 0.23, -5.9), Vector3(0.3, UNSEEN_WALLS, 6.0)),
	AABB(Vector3(2.3, 0.23, -5.9), Vector3(0.3, UNSEEN_WALLS, 6.0)),
	AABB(Vector3(-2.6, 0.23, -5.9), Vector3(5.2, UNSEEN_WALLS, 0.28)),
]
const TAILGATE := AABB(Vector3(-2.6, 0.23, 0.08), Vector3(5.2, UNSEEN_WALLS, 0.2))
const SPOUT := AABB(Vector3(-1.9, 2.3, -4.4), Vector3(3.8, 1.2, 3.8))
const TIP_ANGLE := 0.9
const TIP_SPEED := 0.8
const BITE_EVERY := 25
const BITE := AABB(Vector3(-3.7, -0.4, -1.3), Vector3(7.4, 0.0, 2.6))
const BITE_Z: Array[float] = [6.4, 9.0, 11.6]
const LOADING_SPEED := 1.5

## 0 with the bed down, TIP_ANGLE when fully tipped.
var tip := 0.0

var _model := DumpTruckModel.new()
var _bites := 0
var _is_biting := false
var _bite_at: Transform3D


func _init() -> void:
	super()
	capacity = CAPACITY
	digs_until = CAPACITY
	side_x = DumpTruckModel.WHEEL_X
	turn_radius = 9.0
	engine.top_speed = [7.0, 12.0, 17.0]
	engine.tone = 1.12
	# A full bed is slow in third gear but never bogs down the engine.
	engine.pull = [36.0, 18.0, 12.0]
	outlines = [Rect2(-2.7, -4.6, 5.4, 9.2)]
	for box in SHELL:
		_add_box(self, box.get_center(), box.size)
	for side: float in [-1.0, 1.0]:
		_add_box(self, Vector3(side * 2.4, 2.9, 1.5), Vector3(0.3, 1.6, 6.0))
	_add_box(self, Vector3(0, 2.9, 4.4), Vector3(4.8, 1.6, 0.3))
	add_child(_model)


func help() -> String:
	return "WASD drive   hold E load from behind   hold Q tip the bed   X flip upright   1 2 3 gears"


func status() -> String:
	return "bed %.0f%% full%s%s   %s" % [load_dirt / CAPACITY * 100.0, load_name(), "   tipping" if tip > 0.0 else "", engine_text()]


func _work(delta: float) -> void:
	tip = move_toward(tip, TIP_ANGLE if lift < 0.0 else 0.0, TIP_SPEED * delta)
	_is_biting = tip == 0.0 and lift > 0.0 and _tick % BITE_EVERY == 0 and _finds_bite()


func _is_busy() -> bool:
	return super() or tip > 0.0


func _tool_frame() -> Transform3D:
	return Transform3D(Basis(Vector3.RIGHT, tip), DumpTruckModel.HINGE)


func _solids(pose: Transform3D) -> Array[GpuDirt.Solid]:
	var solids: Array[GpuDirt.Solid] = []
	for box in SHELL:
		solids.append(GpuDirt.Solid.new(box, _pose, pose))
	for box in BED_SHELL if tip > 0.0 else BED_SHELL + [TAILGATE]:
		solids.append(GpuDirt.Solid.new(box, _tool_pose, pose * _tool_frame()))
	return solids


func _pile(tool_at: Transform3D) -> GpuDirt.Solid:
	return _container(BED, tool_at)


func _blade(tool_at: Transform3D) -> GpuDirt.Solid:
	return GpuDirt.Solid.new(BITE, _bite_at, _bite_at) if _is_biting else super(tool_at)


func _spout(tool_at: Transform3D) -> GpuDirt.Solid:
	return GpuDirt.Solid.new(SPOUT, tool_at, tool_at) if _is_biting else super(tool_at)


func _work_spot() -> Vector3:
	return global_transform * Vector3(0, 0, BITE_Z[0])


func _finds_bite() -> bool:
	if _full or linear_velocity.length() > LOADING_SPEED:
		return false
	_bites += 1
	var hit := _terrain.raycast_down(global_transform * Vector3(0, 3.0, BITE_Z[_bites % BITE_Z.size()]), 10.0)
	if not hit.is_empty():
		_bite_at = Transform3D(global_basis, hit.position)
	return not hit.is_empty()


func _process(delta: float) -> void:
	_model.pose(tip, steer)
	if grounded > 0:
		_model.wheels.roll(forward_speed() * delta)

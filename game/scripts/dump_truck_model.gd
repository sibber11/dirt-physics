class_name DumpTruckModel
extends Node3D
## Low poly dump truck. Forward is -Z, y = 0 is the bottom of the wheels.

const ORANGE := Color(0.88, 0.4, 0.08)
const DARK_ORANGE := Color(0.62, 0.27, 0.06)
const STEEL := Color(0.42, 0.43, 0.45)
const BLACK := Color(0.07, 0.07, 0.08)
const GLASS := Color(0.2, 0.36, 0.44)
const LAMP := Color(1.0, 0.95, 0.75)
const SOIL := Color(0.33, 0.25, 0.18)
const WHEEL_X := 2.1
const WHEEL := 0.95
const WHEELS_Z: Array[float] = [-3.1, 1.3, 3.4]
const HINGE := Vector3(0, 2.0, 4.3)
const STEER_ANGLE := 0.45

## Tips around its hinge at the back.
var _bed := Node3D.new()
var _heap: MeshInstance3D
## Front wheels first.
var _wheels: Array[MeshInstance3D] = []
var _poly := LowPoly.new()
var _rolled := 0.0
var _turned := 0.0


func _init() -> void:
	_add_mesh(self, _poly.build(_body))
	_add_mesh(_bed, _poly.build(_box))
	_heap = _add_mesh(_bed, _poly.build(_load))
	_bed.position = HINGE
	add_child(_bed)
	var wheel := _poly.build(_wheel)
	for z in WHEELS_Z:
		for side: float in [-1.0, 1.0]:
			var instance := _add_mesh(self, wheel)
			instance.position = Vector3(side * WHEEL_X, WHEEL, z)
			_wheels.append(instance)
	pose(0.0, 0.0, 0.0)


## Shows the bed angle, how full it is from 0 to 1, and the steering.
func pose(tip: float, fill: float, steer: float) -> void:
	_bed.rotation.x = tip
	_heap.visible = fill > 0.01
	_heap.scale.y = maxf(0.05, minf(fill, 1.0))
	_turned = lerpf(_turned, -steer * STEER_ANGLE, 0.15)


func roll(distance: float) -> void:
	_rolled = fposmod(_rolled + distance / WHEEL, TAU)
	for i in _wheels.size():
		_wheels[i].basis = Basis(Vector3.UP, _turned if i < 2 else 0.0) * Basis(Vector3.RIGHT, -_rolled)


func _add_mesh(parent: Node3D, mesh: Mesh) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	parent.add_child(instance)
	return instance


func _body() -> void:
	# Frame, axles and mudguards.
	_poly.box(Vector3(0, 1.5, 0), Vector3(2.0, 0.6, 8.8), BLACK)
	for z in WHEELS_Z:
		_poly.box(Vector3(0, WHEEL, z), Vector3(3.6, 0.3, 0.3), STEEL)
	for side: float in [-1.0, 1.0]:
		_poly.box(Vector3(side * WHEEL_X, 2.05, -3.1), Vector3(1.1, 0.15, 2.3), DARK_ORANGE)
		_poly.box(Vector3(side * 1.4, 1.95, -4.5), Vector3(0.6, 0.35, 0.12), LAMP)
		# Fuel tanks, mirrors and exhausts.
		_poly.wheel(side * 1.5, 1.3, -1.0, 0.5, 0.9, STEEL)
		_poly.box(Vector3(side * 2.3, 3.9, -4.0), Vector3(0.3, 0.7, 0.12), BLACK)
		_poly.wheel_up(Vector3(side * 1.7, 2.2, -1.7), 0.14, 3.1, STEEL)
	# Cab with a sloped windscreen.
	_poly.prism([Vector2(-4.4, 1.6), Vector2(-2.0, 1.6), Vector2(-2.0, 3.2), Vector2(-4.4, 3.2)], 0.0, 3.9, ORANGE)
	_poly.prism([Vector2(-4.3, 3.2), Vector2(-2.1, 3.2), Vector2(-2.1, 4.7), Vector2(-3.8, 4.7)], 0.0, 3.6, GLASS)
	for side: float in [-1.78, 1.78]:
		_poly.prism([Vector2(-4.4, 3.2), Vector2(-4.1, 3.2), Vector2(-3.6, 4.7), Vector2(-3.9, 4.7)], side, 0.22, ORANGE)
		_poly.box(Vector3(side, 3.95, -2.2), Vector3(0.22, 1.5, 0.35), ORANGE)
	_poly.box(Vector3(0, 4.8, -2.95), Vector3(3.9, 0.2, 2.1), DARK_ORANGE)
	for i in 3:
		_poly.box(Vector3(0, 2.0 + i * 0.35, -4.43), Vector3(2.0, 0.14, 0.1), BLACK)


## The bed, measured from its hinge.
func _box() -> void:
	_poly.box(Vector3(0, 0.1, -2.8), Vector3(4.9, 0.25, 6.0), DARK_ORANGE)
	for side: float in [-1.0, 1.0]:
		_poly.box(Vector3(side * 2.4, 0.95, -2.8), Vector3(0.18, 1.6, 6.0), ORANGE)
		for i in 4:
			_poly.box(Vector3(side * 2.54, 0.9, -5.4 + i * 1.7), Vector3(0.14, 1.5, 0.25), DARK_ORANGE)
	_poly.box(Vector3(0, 1.1, -5.75), Vector3(4.9, 1.9, 0.18), ORANGE)
	_poly.box(Vector3(0, 0.8, 0.15), Vector3(4.7, 1.3, 0.14), DARK_ORANGE)


## A full heap. It is squashed to show less.
func _load() -> void:
	_poly.tint(SOIL)
	var low := [Vector3(-2.3, 0.2, -5.6), Vector3(2.3, 0.2, -5.6), Vector3(2.3, 0.2, 0.05), Vector3(-2.3, 0.2, 0.05)]
	var rim := low.map(func(p: Vector3): return Vector3(p.x, 1.5, p.z))
	var top := [Vector3(-0.9, 2.5, -4.0), Vector3(0.8, 2.7, -3.8), Vector3(0.7, 2.45, -1.6), Vector3(-0.8, 2.6, -1.5)]
	for i in 4:
		var next := (i + 1) % 4
		_poly.face([low[i], low[next], rim[next], rim[i]])
		_poly.tint(SOIL.lightened(0.05 * i))
		_poly.face([rim[i], rim[next], top[i]])
		_poly.face([rim[next], top[next], top[i]])
	_poly.face(top)


func _wheel() -> void:
	_poly.wheel(0.0, 0.0, 0.0, WHEEL, 0.9, BLACK)
	_poly.wheel(0.0, 0.0, 0.0, WHEEL * 0.5, 0.96, STEEL)

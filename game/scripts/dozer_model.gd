class_name DozerModel
extends Node3D
## Low poly bulldozer built from flat shaded prisms. Forward is -Z, y = 0 is the bottom of the tracks.

const YELLOW := Color(0.93, 0.62, 0.06)
const DARK_YELLOW := Color(0.72, 0.45, 0.04)
const STEEL := Color(0.42, 0.43, 0.45)
const BLACK := Color(0.07, 0.07, 0.08)
const GLASS := Color(0.2, 0.36, 0.44)
const LAMP := Color(1.0, 0.95, 0.75)
const TRACK_X := 2.25
const TRACK_WIDTH := 1.3
const PADS := 26
## The track is two half circles joined by straight runs.
const WHEEL := 0.95
const RUN := 6.0

## Moves up and down with the blade. Its origin is the middle of the cutting edge.
var blade := Node3D.new()
var _pads := MultiMesh.new()
var _poly := LowPoly.new()
var _travel := [0.0, 0.0]


func _init() -> void:
	_add_mesh(self, _poly.build(_body))
	_add_mesh(blade, _poly.build(_blade))
	add_child(blade)
	_pads.transform_format = MultiMesh.TRANSFORM_3D
	_pads.mesh = _poly.build(_pad)
	_pads.instance_count = PADS * 2
	var tracks := MultiMeshInstance3D.new()
	tracks.multimesh = _pads
	# The pads move every frame, so give them fixed bounds.
	tracks.custom_aabb = AABB(Vector3(-4, -1, -5), Vector3(8, 4, 10))
	add_child(tracks)
	roll(0.0, 0.0)


## Moves the track pads by the distance each side has travelled.
func roll(left: float, right: float) -> void:
	var length := RUN * 2.0 + TAU * WHEEL
	for side in 2:
		_travel[side] = fposmod(_travel[side] + [left, right][side], length)
		for i in PADS:
			var at := _along(fposmod(_travel[side] + i * length / PADS, length))
			at.origin.x = TRACK_X * (side * 2 - 1)
			_pads.set_instance_transform(side * PADS + i, at)


## Point on the track loop. The bottom run moves backwards.
func _along(d: float) -> Transform3D:
	var angle := 0.0
	var center := Vector3(0, WHEEL, 0)
	if d < RUN:
		center.z = d - RUN / 2.0
	elif d < RUN + PI * WHEEL:
		angle = (d - RUN) / WHEEL
		center.z = RUN / 2.0
	elif d < RUN * 2.0 + PI * WHEEL:
		angle = PI
		center.z = RUN / 2.0 - (d - RUN - PI * WHEEL)
	else:
		angle = PI + (d - RUN * 2.0 - PI * WHEEL) / WHEEL
		center.z = -RUN / 2.0
	var turn := Basis(Vector3.RIGHT, -angle)
	return Transform3D(turn, center + turn * Vector3.DOWN * WHEEL)


func _add_mesh(parent: Node3D, mesh: Mesh) -> void:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	parent.add_child(instance)


func _body() -> void:
	# Belly and engine hood with a sloped nose.
	_poly.box(Vector3(0, 1.35, 0.2), Vector3(3.0, 1.1, 7.2), BLACK)
	_poly.prism([Vector2(-3.9, 1.7), Vector2(0.4, 1.7), Vector2(0.4, 3.7), Vector2(-3.4, 3.35), Vector2(-3.9, 2.9)], 0.0, 2.5, YELLOW)
	for i in 4:
		_poly.box(Vector3(0, 2.0 + i * 0.28, -3.93), Vector3(1.9, 0.12, 0.14), BLACK)
	for side: float in [-1.0, 1.0]:
		for i in 3:
			_poly.box(Vector3(side * 1.26, 2.7, -2.7 + i * 0.75), Vector3(0.08, 0.7, 0.4), BLACK)
		# Track frame, wheels and fender.
		_poly.box(Vector3(side * TRACK_X, 0.95, 0), Vector3(0.7, 0.6, 5.4), DARK_YELLOW)
		for z: float in [-3.0, 3.0]:
			_poly.wheel(side * TRACK_X, WHEEL, z, 0.8, 0.9, STEEL)
		for i in 4:
			_poly.wheel(side * TRACK_X, 0.45, -1.8 + i * 1.2, 0.36, 0.9, STEEL)
		_poly.prism([Vector2(-0.6, 2.05), Vector2(3.6, 2.05), Vector2(3.9, 1.75), Vector2(3.9, 2.0), Vector2(3.6, 2.3), Vector2(-0.6, 2.3)], side * 2.1, 1.5, YELLOW)
	# Cab: glass block, corner posts and roof.
	_poly.box(Vector3(0, 2.4, 1.9), Vector3(2.9, 1.0, 3.0), YELLOW)
	_poly.prism([Vector2(0.55, 2.9), Vector2(3.3, 2.9), Vector2(3.2, 5.0), Vector2(0.8, 5.0)], 0.0, 2.5, GLASS)
	for side: float in [-1.27, 1.27]:
		_poly.prism([Vector2(0.45, 2.9), Vector2(0.75, 2.9), Vector2(1.0, 5.0), Vector2(0.7, 5.0)], side, 0.22, YELLOW)
		_poly.prism([Vector2(3.1, 2.9), Vector2(3.4, 2.9), Vector2(3.3, 5.0), Vector2(3.0, 5.0)], side, 0.22, YELLOW)
		_poly.box(Vector3(side, 3.95, 2.0), Vector3(0.16, 2.1, 0.18), YELLOW)
		_poly.box(Vector3(side * 0.7, 5.35, 0.62), Vector3(0.45, 0.28, 0.2), LAMP)
	_poly.prism([Vector2(0.4, 5.0), Vector2(3.6, 5.0), Vector2(3.45, 5.25), Vector2(0.55, 5.25)], 0.0, 3.0, DARK_YELLOW)
	# Exhaust.
	_poly.wheel_up(Vector3(0.7, 3.5, -1.4), 0.17, 1.5, STEEL)
	_poly.wheel_up(Vector3(0.7, 4.0, -1.4), 0.25, 0.7, BLACK)


func _blade() -> void:
	# Curved plate, steel edge, end plates that hold the dirt in, and push arms.
	_poly.prism([Vector2(-0.25, 0.0), Vector2(0.1, 0.0), Vector2(0.5, 1.0), Vector2(0.5, 2.0), Vector2(0.15, 3.1),
		Vector2(-0.15, 3.1), Vector2(0.2, 2.0), Vector2(0.2, 1.0)], 0.0, 7.4, YELLOW)
	_poly.box(Vector3(0, 0.12, -0.2), Vector3(7.5, 0.3, 0.2), STEEL)
	for side: float in [-1.0, 1.0]:
		_poly.prism([Vector2(-0.9, 0.0), Vector2(0.4, 0.0), Vector2(0.5, 2.0), Vector2(0.15, 3.1), Vector2(-0.3, 2.9)], side * 3.7, 0.16, DARK_YELLOW)
		_poly.box(Vector3(side * 3.15, 0.85, 3.0), Vector3(0.3, 0.45, 5.4), DARK_YELLOW)
		_poly.prism([Vector2(0.4, 2.3), Vector2(0.4, 2.55), Vector2(2.2, 2.05), Vector2(2.2, 1.8)], side * 0.8, 0.25, STEEL)


func _pad() -> void:
	_poly.box(Vector3(0, 0.05, 0), Vector3(TRACK_WIDTH, 0.14, 0.62), Color(0.16, 0.16, 0.17))
	_poly.box(Vector3(0, -0.06, 0), Vector3(TRACK_WIDTH, 0.12, 0.12), Color(0.24, 0.24, 0.25))

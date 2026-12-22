class_name Tracks
extends MultiMeshInstance3D
## A pair of crawler tracks whose pads move. y = 0 is their bottom.

const X := 2.25
const WIDTH := 1.3
const PADS := 26
## The track is two half circles joined by straight runs.
const WHEEL := 0.95
const RUN := 6.0

var _pads := MultiMesh.new()
var _poly: LowPoly
var _travel := [0.0, 0.0]


func _init(poly: LowPoly) -> void:
	_poly = poly
	_pads.transform_format = MultiMesh.TRANSFORM_3D
	_pads.mesh = _poly.build(_pad)
	_pads.instance_count = PADS * 2
	multimesh = _pads
	# The pads move every frame, so give them fixed bounds.
	custom_aabb = AABB(Vector3(-4, -1, -5), Vector3(8, 4, 10))
	roll(0.0, 0.0)


## Adds the parts inside the tracks to the mesh being built: frames, wheels and rollers.
static func add_frames(poly: LowPoly, color: Color) -> void:
	for side: float in [-1.0, 1.0]:
		poly.box(Vector3(side * X, 0.95, 0), Vector3(0.7, 0.6, 5.4), color)
		for z: float in [-3.0, 3.0]:
			poly.wheel(side * X, WHEEL, z, 0.8, 0.9, LowPoly.STEEL)
		for i in 4:
			poly.wheel(side * X, 0.45, -1.8 + i * 1.2, 0.36, 0.9, LowPoly.STEEL)


## Moves the track pads by the distance each side has travelled.
func roll(left: float, right: float) -> void:
	var length := RUN * 2.0 + TAU * WHEEL
	for side in 2:
		_travel[side] = fposmod(_travel[side] + [left, right][side], length)
		for i in PADS:
			var at := _along(fposmod(_travel[side] + i * length / PADS, length))
			at.origin.x = X * (side * 2 - 1)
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


func _pad() -> void:
	_poly.box(Vector3(0, 0.05, 0), Vector3(WIDTH, 0.14, 0.62), Color(0.16, 0.16, 0.17))
	_poly.box(Vector3(0, -0.06, 0), Vector3(WIDTH, 0.12, 0.12), Color(0.24, 0.24, 0.25))

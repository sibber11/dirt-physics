class_name LoaderModel
extends Node3D
## Low poly crawler loader: cab in front, engine at the back. Forward is -Z, y = 0 is the bottom
## of the tracks.

const BLUE := Color(0.1, 0.34, 0.62)
const DARK_BLUE := Color(0.06, 0.2, 0.4)
## Where the arms turn, as (y, z), and how long they are.
const PIVOT := Vector2(3.6, 0.0)
const ARM := 6.2
const ARM_X := 1.42
const WIDTH := 6.2
const DEPTH := 1.9

var tracks: Tracks
var _arms := Node3D.new()
## Its origin is the back of the bucket's floor, where the arms hold it.
var _bucket := Node3D.new()
var _heap: MeshInstance3D
var _poly := LowPoly.new()


func _init() -> void:
	tracks = Tracks.new(_poly)
	add_child(tracks)
	_poly.add(self, _body)
	_poly.add(_arms, _arm_pair)
	_poly.add(_bucket, _shell)
	_heap = _poly.add(_bucket, _load)
	_arms.position = Vector3(0, PIVOT.x, PIVOT.y)
	add_child(_arms)
	add_child(_bucket)
	pose(1.2, 0.0, 0.0)


## Angle of the arms that brings the bucket to a height.
static func _arm_angle(height: float) -> float:
	return asin(clampf((height - PIVOT.x) / ARM, -1.0, 1.0))


## Place of the bucket relative to the loader.
static func bucket_at(height: float, tilt: float) -> Transform3D:
	return Transform3D(Basis(Vector3.RIGHT, -tilt), Vector3(0, height, PIVOT.y - ARM * cos(_arm_angle(height))))


## Shows the bucket's height, its angle, and how full it is from 0 to 1.
func pose(height: float, tilt: float, fill: float) -> void:
	_arms.rotation.x = _arm_angle(height)
	_bucket.transform = bucket_at(height, tilt)
	_heap.visible = fill > 0.01
	_heap.scale.y = clampf(fill, 0.05, 1.2)


func _body() -> void:
	Tracks.add_frames(_poly, DARK_BLUE)
	_poly.box(Vector3(0, 1.35, 0.1), Vector3(3.0, 1.1, 7.0), LowPoly.BLACK)
	_poly.prism([Vector2(-3.5, 1.7), Vector2(-1.3, 1.7), Vector2(-1.3, 2.6), Vector2(-3.2, 2.3)], 0.0, 2.3, BLUE)
	# Engine at the back, with a grille and side vents.
	_poly.prism([Vector2(1.4, 1.7), Vector2(3.9, 1.7), Vector2(3.9, 3.2), Vector2(3.5, 3.6), Vector2(1.4, 3.8)], 0.0, 2.4, BLUE)
	for i in 4:
		_poly.box(Vector3(0, 2.0 + i * 0.28, 3.93), Vector3(1.8, 0.12, 0.14), LowPoly.BLACK)
	# Cab: glass block, corner posts and roof.
	_poly.box(Vector3(0, 2.3, 0.05), Vector3(2.4, 1.2, 2.7), BLUE)
	_poly.prism([Vector2(-1.2, 2.9), Vector2(1.3, 2.9), Vector2(1.2, 4.9), Vector2(-1.0, 4.9)], 0.0, 2.1, LowPoly.GLASS)
	for side: float in [-1.0, 1.0]:
		_poly.prism([Vector2(-1.3, 2.9), Vector2(-1.0, 2.9), Vector2(-0.8, 4.9), Vector2(-1.1, 4.9)], side * 1.07, 0.2, BLUE)
		_poly.prism([Vector2(1.1, 2.9), Vector2(1.4, 2.9), Vector2(1.3, 4.9), Vector2(1.0, 4.9)], side * 1.07, 0.2, BLUE)
		_poly.box(Vector3(side * 0.8, 5.25, -1.05), Vector3(0.4, 0.26, 0.2), LowPoly.LAMP)
		for i in 3:
			_poly.box(Vector3(side * 1.21, 2.7, 1.9 + i * 0.7), Vector3(0.08, 0.7, 0.35), LowPoly.BLACK)
		# Posts that carry the arms.
		_poly.prism([Vector2(-0.6, 1.8), Vector2(0.6, 1.8), Vector2(0.35, 3.9), Vector2(-0.35, 3.9)], side * 1.75, 0.3, DARK_BLUE)
	_poly.prism([Vector2(-1.35, 4.9), Vector2(1.55, 4.9), Vector2(1.4, 5.12), Vector2(-1.2, 5.12)], 0.0, 2.6, DARK_BLUE)
	_poly.wheel_up(Vector3(0.7, 3.6, 2.6), 0.16, 1.4, LowPoly.STEEL)


## Arms and lift rams, measured from the pivot.
func _arm_pair() -> void:
	for side: float in [-1.0, 1.0]:
		_poly.prism([Vector2(0.3, -0.25), Vector2(0.3, 0.25), Vector2(-3.4, 0.45), Vector2(-ARM, 0.18), Vector2(-ARM, -0.18), Vector2(-3.4, 0.0)], side * ARM_X, 0.28, BLUE)
		_poly.wheel(side * ARM_X, 0.0, 0.0, 0.32, 0.4, LowPoly.STEEL)
	_poly.box(Vector3(0, 0.2, -4.4), Vector3(ARM_X * 2.0, 0.3, 0.3), DARK_BLUE)


func _shell() -> void:
	_poly.box(Vector3(0, 0.08, -DEPTH / 2.0), Vector3(WIDTH, 0.16, DEPTH), DARK_BLUE)
	_poly.prism([Vector2(0.1, 0.0), Vector2(0.1, 1.2), Vector2(-0.35, 1.75), Vector2(-0.5, 1.65), Vector2(-0.1, 1.1), Vector2(-0.1, 0.0)], 0.0, WIDTH, BLUE)
	for side: float in [-1.0, 1.0]:
		_poly.prism([Vector2(0.1, 0.0), Vector2(-DEPTH, 0.0), Vector2(-DEPTH + 0.1, 0.3), Vector2(-0.5, 1.65), Vector2(0.1, 1.2)], side * WIDTH / 2.0, 0.16, BLUE)
	for i in 7:
		_poly.box(Vector3((i - 3) * 0.95, 0.08, -DEPTH - 0.15), Vector3(0.28, 0.14, 0.5), LowPoly.STEEL)


## A heaped load. It is squashed to show less.
func _load() -> void:
	_poly.prism([Vector2(-0.12, 0.1), Vector2(-DEPTH + 0.1, 0.1), Vector2(-DEPTH + 0.2, 0.45), Vector2(-1.1, 1.75), Vector2(-0.6, 1.95), Vector2(-0.15, 1.3)], 0.0, WIDTH - 0.3, LowPoly.SOIL)

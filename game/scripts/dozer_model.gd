class_name DozerModel
extends Node3D
## Low poly bulldozer built from flat shaded prisms. Forward is -Z, y = 0 is the bottom of the tracks.

const YELLOW := Color(0.93, 0.62, 0.06)
const DARK_YELLOW := Color(0.72, 0.45, 0.04)

## Moves up and down with the blade. Its origin is the middle of the cutting edge.
var blade := Node3D.new()
var tracks: Tracks
var _poly := LowPoly.new()


func _init() -> void:
	_poly.add(self, _body)
	_poly.add(blade, _blade)
	add_child(blade)
	tracks = Tracks.new(_poly)
	add_child(tracks)


func _body() -> void:
	Tracks.add_frames(_poly, DARK_YELLOW)
	# Belly and engine hood with a sloped nose.
	_poly.box(Vector3(0, 1.35, 0.2), Vector3(3.0, 1.1, 7.2), LowPoly.BLACK)
	_poly.prism([Vector2(-3.9, 1.7), Vector2(0.4, 1.7), Vector2(0.4, 3.7), Vector2(-3.4, 3.35), Vector2(-3.9, 2.9)], 0.0, 2.5, YELLOW)
	for i in 4:
		_poly.box(Vector3(0, 2.0 + i * 0.28, -3.93), Vector3(1.9, 0.12, 0.14), LowPoly.BLACK)
	for side: float in [-1.0, 1.0]:
		for i in 3:
			_poly.box(Vector3(side * 1.26, 2.7, -2.7 + i * 0.75), Vector3(0.08, 0.7, 0.4), LowPoly.BLACK)
		# Fender.
		_poly.prism([Vector2(-0.6, 2.05), Vector2(3.6, 2.05), Vector2(3.9, 1.75), Vector2(3.9, 2.0), Vector2(3.6, 2.3), Vector2(-0.6, 2.3)], side * 2.1, 1.5, YELLOW)
	# Cab: glass block, corner posts and roof.
	_poly.box(Vector3(0, 2.4, 1.9), Vector3(2.9, 1.0, 3.0), YELLOW)
	_poly.prism([Vector2(0.55, 2.9), Vector2(3.3, 2.9), Vector2(3.2, 5.0), Vector2(0.8, 5.0)], 0.0, 2.5, LowPoly.GLASS)
	for side: float in [-1.27, 1.27]:
		_poly.prism([Vector2(0.45, 2.9), Vector2(0.75, 2.9), Vector2(1.0, 5.0), Vector2(0.7, 5.0)], side, 0.22, YELLOW)
		_poly.prism([Vector2(3.1, 2.9), Vector2(3.4, 2.9), Vector2(3.3, 5.0), Vector2(3.0, 5.0)], side, 0.22, YELLOW)
		_poly.box(Vector3(side, 3.95, 2.0), Vector3(0.16, 2.1, 0.18), YELLOW)
		_poly.box(Vector3(side * 0.7, 5.35, 0.62), Vector3(0.45, 0.28, 0.2), LowPoly.LAMP)
	_poly.prism([Vector2(0.4, 5.0), Vector2(3.6, 5.0), Vector2(3.45, 5.25), Vector2(0.55, 5.25)], 0.0, 3.0, DARK_YELLOW)
	# Exhaust.
	_poly.wheel_up(Vector3(0.7, 3.5, -1.4), 0.17, 1.5, LowPoly.STEEL)
	_poly.wheel_up(Vector3(0.7, 4.0, -1.4), 0.25, 0.7, LowPoly.BLACK)


func _blade() -> void:
	# Curved plate, steel edge, end plates that hold the dirt in, and push arms.
	_poly.prism([Vector2(-0.25, 0.0), Vector2(0.1, 0.0), Vector2(0.5, 1.0), Vector2(0.5, 2.0), Vector2(0.15, 3.1),
		Vector2(-0.15, 3.1), Vector2(0.2, 2.0), Vector2(0.2, 1.0)], 0.0, 7.4, YELLOW)
	_poly.box(Vector3(0, 0.12, -0.2), Vector3(7.5, 0.3, 0.2), LowPoly.STEEL)
	for side: float in [-1.0, 1.0]:
		_poly.prism([Vector2(-0.9, 0.0), Vector2(0.4, 0.0), Vector2(0.5, 2.0), Vector2(0.15, 3.1), Vector2(-0.3, 2.9)], side * 3.7, 0.16, DARK_YELLOW)
		_poly.box(Vector3(side * 3.15, 0.85, 3.0), Vector3(0.3, 0.45, 5.4), DARK_YELLOW)
		_poly.prism([Vector2(0.4, 2.3), Vector2(0.4, 2.55), Vector2(2.2, 2.05), Vector2(2.2, 1.8)], side * 0.8, 0.25, LowPoly.STEEL)

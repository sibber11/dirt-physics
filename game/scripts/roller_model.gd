class_name RollerModel
extends Node3D

const GREEN := Color(0.16, 0.45, 0.24)
const DARK_GREEN := Color(0.09, 0.28, 0.15)
const DRUM_WIDTH := 5.2
const DRUM := 1.35
const DRUM_SIDES := 20
const DRUMS_Z: Array[float] = [-2.8, 2.8]

var _drums: Array[MeshInstance3D] = []
var _poly := LowPoly.new()
var _rolled := 0.0


func _init() -> void:
	_poly.add(self, _body)
	for z in DRUMS_Z:
		var instance := _poly.add(self, _drum)
		instance.position = Vector3(0, DRUM, z)
		_drums.append(instance)


func roll(distance: float) -> void:
	_rolled = fposmod(_rolled + distance / DRUM, TAU)
	for drum in _drums:
		drum.basis = Basis(Vector3.RIGHT, -_rolled)


func _body() -> void:
	_poly.box(Vector3(0, 2.0, 0), Vector3(3.6, 1.0, 2.6), LowPoly.BLACK)
	_poly.box(Vector3(0, 3.05, 0), Vector3(4.2, 0.5, 8.0), GREEN)
	_poly.prism([Vector2(1.0, 3.3), Vector2(4.0, 3.3), Vector2(3.8, 4.2), Vector2(1.0, 4.4)], 0.0, 3.4, GREEN)
	_poly.box(Vector3(0, 3.6, -3.0), Vector3(3.4, 0.6, 1.8), DARK_GREEN)
	for side: float in [-1.0, 1.0]:
		_poly.box(Vector3(side * 1.4, 3.6, -4.0), Vector3(0.6, 0.35, 0.2), LowPoly.LAMP)
		for z in DRUMS_Z:
			_poly.box(Vector3(side * 2.68, 2.1, z), Vector3(0.12, 1.9, 0.5), DARK_GREEN)
			_poly.box(Vector3(side * 2.4, 2.95, z), Vector3(0.68, 0.3, 0.5), DARK_GREEN)
		for z: float in [-1.6, 0.9]:
			_poly.box(Vector3(side * 1.7, 4.8, z), Vector3(0.16, 3.0, 0.16), LowPoly.BLACK)
	_poly.box(Vector3(0, 6.35, -0.35), Vector3(3.9, 0.18, 3.1), GREEN)
	_poly.box(Vector3(0, 3.6, 0.2), Vector3(1.2, 0.5, 1.0), LowPoly.BLACK)
	_poly.box(Vector3(0, 4.3, 0.65), Vector3(1.2, 1.0, 0.2), LowPoly.BLACK)
	_poly.box(Vector3(0, 4.0, -1.5), Vector3(1.4, 0.9, 0.3), LowPoly.STEEL)


func _drum() -> void:
	_poly.wheel(0.0, 0.0, 0.0, DRUM, DRUM_WIDTH, LowPoly.STEEL, DRUM_SIDES)
	for i in 5:
		var spot := Vector2.from_angle(i * TAU / 5.0) * DRUM * 0.65
		_poly.wheel(0.0, spot.y, spot.x, 0.18, DRUM_WIDTH + 0.06, LowPoly.BLACK)

class_name JeepModel
extends Node3D

const TAN := Color(0.62, 0.52, 0.34)
const DARK_TAN := Color(0.42, 0.35, 0.22)
const WHEEL_X := 1.4
const WHEEL := 0.8
const AXLES_Z: Array[float] = [-2.1, 2.1]

var wheels: Wheels
var _poly := LowPoly.new()


func _init() -> void:
	_poly.add(self, _body)
	wheels = Wheels.new(_poly, WHEEL_X, AXLES_Z, WHEEL, 0.6)
	add_child(wheels)


func _body() -> void:
	_poly.box(Vector3(0, 1.25, 0), Vector3(1.8, 0.4, 6.4), LowPoly.BLACK)
	_poly.box(Vector3(0, 1.75, -2.2), Vector3(2.0, 0.9, 2.2), TAN)
	_poly.prism([Vector2(-1.1, 1.4), Vector2(1.1, 1.4), Vector2(1.1, 2.3), Vector2(-1.1, 2.3)], 0.0, 3.3, TAN)
	_poly.box(Vector3(0, 1.75, 2.2), Vector3(2.0, 0.9, 2.2), TAN)
	_poly.box(Vector3(0, 2.3, -2.2), Vector3(3.2, 0.2, 2.3), DARK_TAN)
	_poly.box(Vector3(0, 2.3, 2.2), Vector3(3.2, 0.2, 2.3), DARK_TAN)
	_poly.prism([Vector2(-1.2, 2.4), Vector2(-1.05, 2.4), Vector2(-0.7, 3.5), Vector2(-0.85, 3.5)], 0.0, 3.0, LowPoly.GLASS)
	for side: float in [-1.0, 1.0]:
		_poly.box(Vector3(side * 0.7, 1.85, -3.36), Vector3(0.45, 0.4, 0.12), LowPoly.LAMP)
		_poly.box(Vector3(side * 0.7, 2.6, 0.1), Vector3(0.9, 0.35, 0.9), LowPoly.BLACK)
		_poly.box(Vector3(side * 0.7, 3.1, 0.55), Vector3(0.9, 0.9, 0.2), LowPoly.BLACK)
		_poly.box(Vector3(side * 1.45, 3.15, 1.2), Vector3(0.14, 1.7, 0.14), LowPoly.BLACK)
	_poly.box(Vector3(0, 4.0, 1.2), Vector3(3.04, 0.14, 0.14), LowPoly.BLACK)
	for i in 5:
		_poly.box(Vector3(-0.4 + i * 0.2, 1.85, -3.33), Vector3(0.08, 0.6, 0.08), LowPoly.BLACK)
	for z: float in [-3.4, 3.4]:
		_poly.box(Vector3(0, 1.3, z), Vector3(3.2, 0.3, 0.25), LowPoly.STEEL)

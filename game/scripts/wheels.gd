class_name Wheels
extends Node3D

const STEER_ANGLE := 0.45

var _wheels: Array[MeshInstance3D] = []
var _steered: int
var _radius: float
var _rolled := 0.0
var _turned := 0.0


func _init(poly: LowPoly, side_x: float, axles: Array[float], radius: float, width: float, steered_axles := 1) -> void:
	_radius = radius
	_steered = steered_axles * 2
	for z in axles:
		for side: float in [-1.0, 1.0]:
			var instance := poly.add(self, _wheel.bind(poly, radius, width))
			instance.position = Vector3(side * side_x, radius, z)
			_wheels.append(instance)


func steer(amount: float) -> void:
	_turned = lerpf(_turned, -amount * STEER_ANGLE, 0.15)
	_show()


func roll(distance: float) -> void:
	_rolled = fposmod(_rolled + distance / _radius, TAU)
	_show()


func ride(wheel: int, height: float) -> void:
	_wheels[wheel].position.y = lerpf(_wheels[wheel].position.y, _radius + height, 0.4)


func _show() -> void:
	for i in _wheels.size():
		_wheels[i].basis = Basis(Vector3.UP, _turned if i < _steered else 0.0) * Basis(Vector3.RIGHT, -_rolled)


func _wheel(poly: LowPoly, radius: float, width: float) -> void:
	poly.wheel(0.0, 0.0, 0.0, radius, width, LowPoly.BLACK)
	poly.wheel(0.0, 0.0, 0.0, radius * 0.5, width + 0.06, LowPoly.STEEL)

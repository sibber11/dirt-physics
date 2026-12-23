class_name PlayerModel
extends Node3D
## Low poly digger in a hard hat and a high visibility vest. Forward is -Z, y = 0 is under the boots.

const VEST := Color(0.95, 0.42, 0.06)
const STRIPE := Color(0.88, 0.9, 0.72)
const JEANS := Color(0.16, 0.22, 0.36)
const BOOT := Color(0.2, 0.13, 0.08)
const SKIN := Color(0.72, 0.5, 0.36)
const HAT := Color(0.98, 0.78, 0.1)
const HIP := 1.65
const SHOULDER := 2.75
## Furthest swing of a leg, in radians.
const SWING := 0.85
## Height of the back above the ground while lying on it.
const LYING_HEIGHT := 0.4

## Left and right.
var _legs: Array[Node3D] = []
var _arms: Array[Node3D] = []
var _poly := LowPoly.new()


func _init() -> void:
	_poly.add(self, _body)
	for side: float in [-1.0, 1.0]:
		_legs.append(_limb(Vector3(side * 0.27, HIP, 0), _leg))
		_arms.append(_limb(Vector3(side * 0.68, SHOULDER, 0), _arm))


## `stride` is the angle of the walk cycle, `effort` how far the limbs swing from 0 to 1,
## `airborne` and `lying` blend from 0 to 1.
func pose(stride: float, effort: float, airborne: float, lying: float) -> void:
	for i in 2:
		var side := -1.0 if i == 0 else 1.0
		var swing := sin(stride) * SWING * effort * side
		_legs[i].rotation.x = lerpf(swing, 0.45 * side, airborne)
		_arms[i].rotation.x = lerpf(-swing * 0.8, 0.5, airborne)
		_arms[i].rotation.z = side * lerpf(0.06, 1.3, maxf(airborne * 0.6, lying))
	rotation.x = lying * PI / 2.0
	position.y = lying * LYING_HEIGHT + absf(cos(stride)) * 0.1 * effort


func _limb(at: Vector3, shape: Callable) -> Node3D:
	var limb := _poly.add(self, shape)
	limb.position = at
	return limb


func _body() -> void:
	_poly.box(Vector3(0, 1.72, 0), Vector3(0.98, 0.3, 0.56), JEANS)
	_poly.prism([Vector2(-0.3, 1.85), Vector2(0.3, 1.85), Vector2(0.34, 2.7), Vector2(0.22, 2.92), Vector2(-0.22, 2.92), Vector2(-0.34, 2.7)], 0.0, 1.06, VEST)
	_poly.box(Vector3(0, 2.12, 0), Vector3(1.09, 0.13, 0.72), STRIPE)
	for side: float in [-1.0, 1.0]:
		_poly.box(Vector3(side * 0.3, 2.5, 0), Vector3(0.12, 0.7, 0.71), STRIPE)
	_poly.box(Vector3(0, 2.96, 0), Vector3(0.28, 0.16, 0.28), SKIN)
	_poly.box(Vector3(0, 3.2, 0), Vector3(0.5, 0.42, 0.5), SKIN)
	for side: float in [-1.0, 1.0]:
		_poly.box(Vector3(side * 0.12, 3.22, -0.26), Vector3(0.07, 0.09, 0.04), LowPoly.BLACK)
	_poly.lathe(Vector3(0, 3.34, 0), [Vector2(0.38, 0.0), Vector2(0.37, 0.18), Vector2(0.24, 0.34), Vector2(0.0, 0.4)], 8, HAT, true)
	_poly.box(Vector3(0, 3.37, -0.38), Vector3(0.5, 0.06, 0.28), HAT)


## Measured from the hip.
func _leg() -> void:
	_poly.box(Vector3(0, -0.66, 0), Vector3(0.42, 1.4, 0.46), JEANS)
	_poly.box(Vector3(0, -1.47, -0.09), Vector3(0.46, 0.36, 0.72), BOOT)


## Measured from the shoulder.
func _arm() -> void:
	_poly.box(Vector3(0, -0.25, 0), Vector3(0.32, 0.62, 0.36), VEST)
	_poly.box(Vector3(0, -0.8, 0), Vector3(0.26, 0.5, 0.28), SKIN)
	_poly.box(Vector3(0, -1.12, 0), Vector3(0.28, 0.24, 0.32), BOOT)

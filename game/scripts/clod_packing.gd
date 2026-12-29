class_name ClodPacking
extends RefCounted

const CLOSENESS := 0.8
const CELL := 4.0

var _reaching: Dictionary[Vector3i, Array] = {}


func add(spot: Vector3, radius: float) -> void:
	var clod := Vector4(spot.x, spot.y, spot.z, radius)
	var reach := Vector3.ONE * (radius + ClodPool.MAX_RADIUS) * CLOSENESS
	var from := _cell_of(spot - reach)
	var to := _cell_of(spot + reach)
	for x in range(from.x, to.x + 1):
		for y in range(from.y, to.y + 1):
			for z in range(from.z, to.z + 1):
				var cell := Vector3i(x, y, z)
				if _reaching.has(cell):
					_reaching[cell].append(clod)
				else:
					_reaching[cell] = [clod]


func has_room(spot: Vector3, radius: float) -> bool:
	for other: Vector4 in _reaching.get(_cell_of(spot), []):
		if spot.distance_to(Vector3(other.x, other.y, other.z)) < (radius + other.w) * CLOSENESS:
			return false
	return true


static func _cell_of(spot: Vector3) -> Vector3i:
	return Vector3i((spot / CELL).floor())

class_name Soil
extends RefCounted

enum Kind { DIRT, WET, SAND, GRAVEL }

const NAMES: Array[String] = ["dirt", "wet dirt", "sand", "gravel"]
const GIVE: Array[float] = [0.8, 0.8, 0.6, 0.3]
const PACK_RATE: Array[float] = [1.0, 1.6, 1.3, 1.5]
const FIRMEST: Array[float] = [1.0, 0.8, 0.6, 1.0]
const DRAG: Array[float] = [0.0, 1.5, 1.2, 0.1]
const CRUMBLE: Array[float] = [0.2, 0.05, 0.1, 0.35]
const REPOSE: Array[float] = [1.1, 1.3, 0.85, 1.0]
const FIRM_SLOPE: Array[float] = [1.7, 1.5, 0.95, 1.2]
const CHUNK_LIMIT: Array[float] = [0.56, 0.56, 0.35, 0.315]
const DUST: Array[float] = [1.0, 0.15, 0.8, 0.5]


class Mix:
	var _parts := PackedFloat32Array([0.0, 0.0, 0.0, 0.0])


	func add(kind: int, amount: float, held := INF) -> void:
		var total := 0.0
		for part in _parts:
			total += part
		if total > held:
			for i in _parts.size():
				_parts[i] *= held / total
		_parts[kind] += amount


	func main() -> int:
		var best := 0
		for i in _parts.size():
			if _parts[i] > _parts[best]:
				best = i
		return best

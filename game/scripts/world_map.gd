class_name WorldMap
extends RefCounted
## Layout of the arena: the one place that knows where the hills, cliff, ramp and canals are.
## North is -Z. The middle is rolling hills; the river runs west to east below the northern cliff.

const HILL_HEIGHT := 8.0
const WATER_LEVEL := -2.5
const BANK := -1.0
const BED := -5.5
const FORD_BED := -3.3
## Half widths of a canal: flat bed, top of the bank, and where the land is back to normal.
const BED_HALF := 3.5
## Any narrower and the dozer cannot climb out in first gear.
const BANK_HALF := 8.5
const FORD_BANK_HALF := 11.0
const VALLEY_HALF := 14.0
const PLATEAU := 14.0
const CLIFF_Z := -69.0
const CLIFF_DEPTH := 6.0
const CLIFF_STEPS := 3.0
## The ramp is a ledge along the cliff. West of its foot is a flat pad to turn on.
const RAMP_X := Vector2(0.0, 42.0)
const RAMP_BACK := -83.0
const PAD_WEST := -16.0
## Where the dozer can wade: x on the river, z on the side canal.
const RIVER_FORD := -7.0
const CANAL_FORD := 10.0
const FORD_HALF := 7.0
## Where the vehicles are parked, as (x, z).
const DOZER_START := Vector2(18, 16)
const TRUCK_START := Vector2(30, 24)
const LOADER_START := Vector2(30, 10)
const ROLLER_START := Vector2(17.5, 31)
const JEEP_START := Vector2(8, 28)
## Behind the dozer, close enough to get in and inside the ground kept clear of shrubs around it.
const PLAYER_START := Vector2(13.5, 23)
const LOOSE_BED := Rect2(21, 32, 12, 16)
const LOOSE_BED_DEPTH := 1.4
const LOOSE_HEAPS: Array[Vector3] = [Vector3(28, -10, 5.0), Vector3(29, -20, 6.5)]
const LOOSE_HEAP_SLOPE := 0.5
const SOIL_PILES: Dictionary[int, Vector3] = {
	Soil.Kind.SAND: Vector3(29, -34, 6.0),
	Soil.Kind.GRAVEL: Vector3(16, -34, 6.0),
	Soil.Kind.WET: Vector3(4, -34, 6.0),
}
const WET_REACH := 11.0

static var _noise := _make_noise()


static func _make_noise() -> FastNoiseLite:
	var noise := FastNoiseLite.new()
	noise.seed = 7
	noise.frequency = 0.012
	return noise


static func hill_at(x: float, z: float) -> float:
	return _noise.get_noise_2d(x, z) * HILL_HEIGHT


static func river_z(x: float) -> float:
	return -57.0 + 2.0 * sin(x * 0.07)


static func canal_x(z: float) -> float:
	return -62.0 + 4.0 * sin(z * 0.05)


## Distance to the middle of the river (x) and of the side canal (y), which starts at the river.
static func channel_distances(x: float, z: float) -> Vector2:
	var south := maxf(0.0, river_z(x) - z)
	return Vector2(absf(z - river_z(x)), Vector2(x - canal_x(z), south).length())


## Distance to the middle of the nearest canal.
static func channel_distance(x: float, z: float) -> float:
	var d := channel_distances(x, z)
	return minf(d.x, d.y)


## 1 in the middle of a ford, 0 away from it.
static func ford_at(x: float, z: float) -> float:
	var d := channel_distances(x, z)
	var along := absf(x - RIVER_FORD) if d.x < d.y else absf(z - CANAL_FORD)
	return 1.0 - smoothstep(FORD_HALF, FORD_HALF + 5.0, along)


## Untouched ground height.
static func height_at(x: float, z: float) -> float:
	var channel := channel_distance(x, z)
	var land := lerpf(BANK, hill_at(x, z), smoothstep(BANK_HALF, VALLEY_HALF, channel))
	if z < CLIFF_Z + 8.0:
		land = _cliff(x, z, lerpf(BANK, land, smoothstep(CLIFF_Z, CLIFF_Z + 8.0, z)))
	if channel < FORD_BANK_HALF:
		var ford := ford_at(x, z)
		var edge := lerpf(BANK_HALF, FORD_BANK_HALF, ford)
		land = lerpf(lerpf(BED, FORD_BED, ford), land, smoothstep(BED_HALF, edge, channel))
	return land


static func loose_at(x: float, z: float) -> float:
	var inside := minf(minf(x - LOOSE_BED.position.x, LOOSE_BED.end.x - x), minf(z - LOOSE_BED.position.y, LOOSE_BED.end.y - z))
	var depth := LOOSE_BED_DEPTH * smoothstep(0.0, 3.0, inside)
	for heap: Vector3 in LOOSE_HEAPS + SOIL_PILES.values():
		depth = maxf(depth, _heap_depth(heap, x, z))
	return depth


static func _heap_depth(heap: Vector3, x: float, z: float) -> float:
	return (heap.z - Vector2(x - heap.x, z - heap.y).length()) * LOOSE_HEAP_SLOPE


static func soil_at(x: float, z: float) -> int:
	for kind in SOIL_PILES:
		if _heap_depth(SOIL_PILES[kind], x, z) > 0.0:
			return kind
	return natural_soil(x, z)


static func natural_soil(x: float, z: float) -> int:
	return Soil.Kind.WET if channel_distance(x, z) < WET_REACH else Soil.Kind.DIRT


static func _cliff(x: float, z: float, foot: float) -> float:
	var top := PLATEAU + hill_at(x, z) * 0.15
	var line := CLIFF_Z + 1.2 * sin(x * 0.31) + 0.8 * sin(x * 0.83)
	var open := smoothstep(PAD_WEST - 3.0, PAD_WEST, x) * (1.0 - smoothstep(RAMP_X.y, RAMP_X.y + 3.0, x))
	var ledge := lerpf(foot, top, clampf(inverse_lerp(RAMP_X.x, RAMP_X.y, x), 0.0, 1.0))
	var front := lerpf(foot, top, _steps((line - z) / CLIFF_DEPTH))
	if open <= 0.0:
		return front
	# On the ramp: a low face up to the ledge, then the rest of the cliff behind it.
	var low := lerpf(foot, ledge, _steps((line - z) / 3.0))
	var ramp := lerpf(low, top, _steps((RAMP_BACK - z) / CLIFF_DEPTH))
	return lerpf(front, ramp, open)


## 0 to 1 in rock steps: steep faces with narrow sloping ledges between them.
static func _steps(t: float) -> float:
	t = clampf(t, 0.0, 1.0) * CLIFF_STEPS
	var step := minf(floorf(t), CLIFF_STEPS - 1.0)
	var part := t - step
	return (step + lerpf(part, smoothstep(0.0, 0.6, part), 0.8)) / CLIFF_STEPS


## Distance to the nearest parked vehicle's place.
static func start_distance(at: Vector2) -> float:
	return [DOZER_START, TRUCK_START, LOADER_START, ROLLER_START, JEEP_START].map(at.distance_to).min()


## Steepness of the untouched ground, rise over run.
static func slope_at(x: float, z: float) -> float:
	return Vector2(height_at(x + 0.5, z) - height_at(x - 0.5, z), height_at(x, z + 0.5) - height_at(x, z - 0.5)).length()


static func on_ramp(x: float, z: float) -> bool:
	return x > PAD_WEST - 4.0 and x < RAMP_X.y + 6.0 and z < CLIFF_Z + 3.0 and z > RAMP_BACK - 3.0

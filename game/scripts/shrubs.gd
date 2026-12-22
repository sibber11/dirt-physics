class_name Shrubs
extends GroundCover
## Low poly bushes, 1 to 2.5 units high. They are not solid: vehicles flatten them for good.

const COUNT := 300
const SEED := 21
const SPACING := 1.8
const EDGE := DirtTerrain.HALF - 4.0
const MAX_SLOPE := 0.7
## Room around tree trunks.
const TRUNK_GAP := 1.6
const START_GAP := 11.0
## Height of a flattened shrub, as a share of its old height.
const CRUSHED := 0.14
const VEHICLE_RANGE := 9.0

var _trees: Array[Vector3] = []
var _vehicles: Array[Vehicle] = []
var _poly := LowPoly.new()
var _flat := PackedByteArray()
var _flat_count := 0


## Call before setup. Most shrubs grow around trees.
func settle_among(trees: Trees, vehicles: Array[Vehicle]) -> void:
	_trees = trees.positions()
	_vehicles = vehicles


## Shrubs neither removed nor flattened.
func standing() -> int:
	return _shown_count - _flat_count


## Whether a shrub may grow here: dry, fairly level ground off the ramp, the fords and the parked vehicles.
static func can_grow(x: float, z: float) -> bool:
	var at := Vector2(x, z)
	if maxf(absf(x), absf(z)) > EDGE or minf(at.distance_to(WorldMap.DOZER_START), at.distance_to(WorldMap.TRUCK_START)) < START_GAP or WorldMap.on_ramp(x, z):
		return false
	if WorldMap.ford_at(x, z) > 0.0 and WorldMap.channel_distance(x, z) < WorldMap.FORD_BANK_HALF + 3.0:
		return false
	return not _on_shore(at) and WorldMap.slope_at(x, z) < MAX_SLOPE and not _on_ledge(at)


func _plant() -> void:
	# Its own generator: the tests seed the global one.
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	var cells := {}
	for spot in _find_spots(rng):
		var cell := Vector2i(((spot + Vector2.ONE * DirtTerrain.HALF) / CELL).floor())
		cells.get_or_add(cell.y * CELLS + cell.x, []).append(spot)
	_buffers.resize(3)
	for cell in CELLS * CELLS:
		_first.append(_spots.size())
		for spot: Vector2 in cells.get(cell, []):
			_add(spot, rng.randf_range(0.75, 1.3), rng.randf() * TAU, rng.randi_range(0, 2))
	_flat.resize(_spots.size())


func _find_spots(rng: RandomNumberGenerator) -> Array[Vector2]:
	var spots: Array[Vector2] = []
	# The limit only matters if the map changes and leaves no room.
	for attempt in 3000:
		var middle := Vector2(rng.randf_range(-EDGE, EDGE), rng.randf_range(-EDGE, EDGE))
		var size := rng.randi_range(1, 3)
		var kind := rng.randf()
		if kind < 0.35 and not _trees.is_empty():
			var tree := _trees[rng.randi_range(0, _trees.size() - 1)]
			middle = Vector2(tree.x, tree.z)
			size = 4
		elif kind < 0.55:
			# Below the cliff and along the sand of the river and the side canal.
			middle.y = WorldMap.CLIFF_Z + rng.randf_range(2.0, 4.0)
		elif kind < 0.75:
			var side := rng.randf_range(SHORE, SHORE + 4.0) * (1.0 if rng.randf() < 0.5 else -1.0)
			middle = Vector2(middle.x, WorldMap.river_z(middle.x) + side) if rng.randf() < 0.5 else Vector2(WorldMap.canal_x(middle.y) + side, middle.y)
		for i in size:
			var spot := middle + Vector2(rng.randfn(), rng.randfn()) * 2.4
			if can_grow(spot.x, spot.y) and _has_room(spot, spots):
				spots.append(spot)
				if spots.size() == COUNT:
					return spots
	return spots


func _has_room(spot: Vector2, others: Array[Vector2]) -> bool:
	return others.all(func(other: Vector2) -> bool: return other.distance_to(spot) >= SPACING) \
			and _trees.all(func(tree: Vector3) -> bool: return Vector2(tree.x, tree.z).distance_to(spot) >= TRUNK_GAP)


## One draw per kind for the whole map: there are too few shrubs to be worth chunks.
func _build_meshes() -> void:
	var material := ShaderMaterial.new()
	material.shader = preload("res://shaders/shrub.gdshader")
	var shapes: Array[Callable] = [_leafy, _wide, _dry]
	for kind in shapes.size():
		_meshes.append(_multimesh(_poly.build(shapes[kind]), _buffers[kind]))
		var node := MultiMeshInstance3D.new()
		node.multimesh = _meshes[kind]
		node.material_override = material
		add_child(node)


## Vehicles may move every tick, so this never rests.
func _is_busy() -> bool:
	return true


func _physics_process(delta: float) -> void:
	super(delta)
	for vehicle in _vehicles:
		_check_vehicle(vehicle)


func _check_vehicle(vehicle: Vehicle) -> void:
	if vehicle.freeze:
		return
	var inverse := vehicle.global_transform.affine_inverse()
	var touched := {}
	for cell in _cells_near(vehicle.global_position, VEHICLE_RANGE):
		for i in range(_first[cell], _first[cell + 1]):
			if not _shown[i] or _flat[i]:
				continue
			var here := inverse * _spots[i]
			# A vehicle thrown high into the air crushes nothing.
			if here.y < -2.0 or here.y > 4.0:
				continue
			for part in vehicle.outlines:
				if Vehicle.gap(part, here) < 0.4:
					_flat[i] = 1
					_flat_count += 1
					_buffers[_batches[i]][_slots[i] + 5] *= CRUSHED
					touched[_batches[i]] = true
					break
	_redraw(touched)


func _hide(index: int) -> void:
	super(index)
	if _flat[index]:
		_flat_count -= 1


func _leafy() -> void:
	var color := Color(0.27, 0.43, 0.14)
	_poly.ball(Vector3(0, 0.95, 0), Vector2(1.05, 0.95), color)
	_poly.ball(Vector3(0.7, 0.6, 0.35), Vector2(0.7, 0.6), color.darkened(0.12))
	_poly.ball(Vector3(-0.55, 0.7, -0.45), Vector2(0.75, 0.65), color.lightened(0.07))


func _wide() -> void:
	var color := Color(0.14, 0.31, 0.16)
	for i in 4:
		var side := Vector3.RIGHT.rotated(Vector3.UP, i * TAU / 4.0 + 0.4) * (0.75 + 0.2 * (i % 2))
		_poly.ball(side + Vector3.UP * 0.55, Vector2(0.8, 0.5 + 0.12 * (i % 3)), color.lightened(0.04 * i))


## Bare twigs, each a thin blade seen from both sides, with a few tufts of leaves.
func _dry() -> void:
	var twig := Color(0.36, 0.27, 0.16)
	var leaves := Color(0.42, 0.41, 0.18)
	for i in 9:
		var out := Vector3.RIGHT.rotated(Vector3.UP, i * TAU / 9.0)
		var tip := out * (0.45 + 0.3 * (i % 3)) + Vector3.UP * (1.75 - 0.3 * (i % 3))
		var side := out.cross(Vector3.UP) * 0.09
		_poly.tint(twig)
		_poly.face([-side, tip, side])
		_poly.face([side, tip, -side])
		if i % 3 != 0:
			_poly.ball(tip * 0.92, Vector2(0.34, 0.26), leaves.darkened(0.06 * (i % 4)))

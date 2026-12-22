class_name Grass
extends Node3D
## Low poly tufts on the untouched ground. Digging or dumping on a tuft removes it for good.

## Tufts are drawn in square chunks, so the ones out of view or far away are skipped.
const CHUNK := 16
## Tufts are looked up by small square cells.
const CELL := 2
const CELLS := DirtTerrain.HALF * 2 / CELL
const CHUNKS := DirtTerrain.HALF * 2 / CHUNK
const TUFTS_PER_CELL := 8
const EDGE := DirtTerrain.HALF - 2.0
const MAX_SLOPE := 0.7
## Clear of the sand along the canals.
const SHORE := 9.5
const FADE_START := 75.0
const FADE_END := 115.0
const FLOATS := 12
## How far the ground at a tuft may move before the tuft goes.
const TOLERANCE := 0.2
## Edits reach a little past the radius they report.
const REACH := 1.5
## Cells checked per tick, so many blasts at once do not cost a frame.
const CELLS_PER_TICK := 32
## Hanging slivers are cleared some time after a dig and without a signal, so look again then.
const LOOK_AGAIN := 90

var _terrain: DirtTerrain
var _material := ShaderMaterial.new()
var _spots := PackedVector3Array()
var _shown := PackedByteArray()
var _shown_count := 0
## Tufts are stored cell by cell: those of cell i are _first[i] up to _first[i + 1].
var _first := PackedInt32Array()
## Where each tuft sits in the buffer of its chunk.
var _slots := PackedInt32Array()
var _buffers: Array[PackedFloat32Array] = []
var _meshes: Array[MultiMesh] = []
## Cells to check now, and cells to check once more with the tick to do it. Oldest first.
var _dirty := {}
var _later := {}


func setup(terrain: DirtTerrain) -> void:
	_terrain = terrain
	# Tufts never move, and hiding one must not wait for a physics tick.
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_plant()
	_build_chunks()
	terrain.changed.connect(_on_changed)
	set_physics_process(false)


func _ready() -> void:
	_material.shader = preload("res://shaders/grass.gdshader")
	_material.set_shader_parameter("fade_start", FADE_START)
	_material.set_shader_parameter("fade_end", FADE_END)
	var ground := _terrain.material_override as ShaderMaterial
	if ground == null:
		return
	for parameter: StringName in [&"grain", &"grass_dark", &"grass_light"]:
		var value: Variant = ground.get_shader_parameter(parameter)
		if value == null:
			value = RenderingServer.shader_get_parameter_default(ground.shader.get_rid(), parameter)
		_material.set_shader_parameter(parameter, value)


## Tufts still standing.
func count() -> int:
	return _shown_count


## Tufts still standing within `radius` of `pos`, measured flat across the map.
func count_near(pos: Vector3, radius: float) -> int:
	var total := 0
	for cell in _cells_near(pos, radius):
		for i in range(_first[cell], _first[cell + 1]):
			if _shown[i] and Vector2(_spots[i].x - pos.x, _spots[i].z - pos.z).length() <= radius:
				total += 1
	return total


func _plant() -> void:
	# Own generators: the tests seed the global one.
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var clumps := FastNoiseLite.new()
	clumps.seed = 12
	clumps.frequency = 0.05
	_buffers.resize(CHUNKS * CHUNKS)
	for cz in CELLS:
		for cx in CELLS:
			_first.append(_spots.size())
			var corner := Vector2(cx, cz) * CELL - Vector2.ONE * DirtTerrain.HALF
			var density := clampf(0.5 + clumps.get_noise_2dv(corner) * 1.8, 0.08, 0.95)
			if WorldMap.on_ramp(corner.x, corner.y):
				density *= 0.3
			for i in TUFTS_PER_CELL:
				if rng.randf() < density:
					_plant_one(corner + Vector2(rng.randf(), rng.randf()) * CELL, rng.randf_range(0.7, 1.3), rng.randf() * TAU, cz * CELL / CHUNK * CHUNKS + cx * CELL / CHUNK)
	_first.append(_spots.size())
	_shown.resize(_spots.size())
	_shown.fill(1)
	_shown_count = _spots.size()


func _plant_one(at: Vector2, size: float, yaw: float, chunk: int) -> void:
	if maxf(absf(at.x), absf(at.y)) > EDGE or _on_shore(at) or WorldMap.slope_at(at.x, at.y) > MAX_SLOPE or _on_ledge(at):
		return
	var spot := Vector3(at.x, WorldMap.height_at(at.x, at.y), at.y)
	var c := cos(yaw) * size
	var s := sin(yaw) * size
	_slots.append(_buffers[chunk].size())
	_spots.append(spot)
	# Rows of the transform, sunk a little so no blade hangs over a slope.
	_buffers[chunk].append_array(PackedFloat32Array([c, 0, s, spot.x, 0, size, 0, spot.y - 0.08, -s, 0, c, spot.z]))


static func _on_shore(at: Vector2) -> bool:
	var channel := WorldMap.channel_distance(at.x, at.y)
	return channel < SHORE or (channel < WorldMap.VALLEY_HALF and WorldMap.height_at(at.x, at.y) < WorldMap.WATER_LEVEL + 1.0)


## Narrow steps in the cliff are level enough for grass, but the ground next to them is a wall.
static func _on_ledge(at: Vector2) -> bool:
	if at.y > WorldMap.CLIFF_Z + 3.0:
		return false
	for side: Vector2 in [Vector2(0, 1.5), Vector2(0, -1.5), Vector2(1.5, 0), Vector2(-1.5, 0)]:
		if absf(WorldMap.height_at(at.x + side.x, at.y + side.y) - WorldMap.height_at(at.x, at.y)) > 1.5:
			return true
	return false


func _build_chunks() -> void:
	var tuft := _tuft_mesh()
	for buffer in _buffers:
		var mesh := MultiMesh.new()
		_meshes.append(mesh)
		if buffer.is_empty():
			continue
		mesh.transform_format = MultiMesh.TRANSFORM_3D
		mesh.mesh = tuft
		mesh.instance_count = buffer.size() / FLOATS
		mesh.buffer = buffer
		var node := MultiMeshInstance3D.new()
		node.multimesh = mesh
		node.material_override = _material
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# Measured to the middle of the chunk, so leave room for its near corner.
		node.visibility_range_end = FADE_END + CHUNK
		add_child(node)


## Six leaning blades of one triangle each. UV.y runs from root to tip.
static func _tuft_mesh() -> ArrayMesh:
	var points := PackedVector3Array()
	var uvs := PackedVector2Array()
	for i in 6:
		var out := Vector3.RIGHT.rotated(Vector3.UP, i * TAU / 6.0 + (i % 2) * 0.35)
		var side := out.cross(Vector3.UP) * 0.11
		var root := out * 0.1
		var tip := out * (0.42 if i % 2 else 0.24) + Vector3.UP * (0.6 if i % 2 else 0.9)
		points.append_array([root - side, tip, root + side])
		uvs.append_array([Vector2.ZERO, Vector2.DOWN, Vector2.ZERO])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## Cells touching the square around `pos`.
func _cells_near(pos: Vector3, radius: float) -> PackedInt32Array:
	var cells := PackedInt32Array()
	var low := Vector2i(((Vector2(pos.x, pos.z) - Vector2.ONE * radius + Vector2.ONE * DirtTerrain.HALF) / CELL).floor()).clampi(0, CELLS)
	var high := Vector2i(((Vector2(pos.x, pos.z) + Vector2.ONE * radius + Vector2.ONE * DirtTerrain.HALF) / CELL).floor()).clampi(-1, CELLS - 1)
	for cz in range(low.y, high.y + 1):
		for cx in range(low.x, high.x + 1):
			cells.append(cz * CELLS + cx)
	return cells


## Digging reports many times a second, so this only marks cells. Marks made twice cost nothing.
func _on_changed(center: Vector3, radius: float) -> void:
	var due := Engine.get_physics_frames() + LOOK_AGAIN
	for cell in _cells_near(center, radius + REACH):
		if _first[cell] == _first[cell + 1]:
			continue
		_dirty[cell] = true
		# Taken out first to move it to the end of the line.
		_later.erase(cell)
		_later[cell] = due
	set_physics_process(not _later.is_empty())


func _physics_process(_delta: float) -> void:
	for cell: int in _later.keys():
		if _later[cell] > Engine.get_physics_frames():
			break
		_later.erase(cell)
		_dirty[cell] = true
	var touched := {}
	for cell: int in _dirty.keys().slice(0, CELLS_PER_TICK):
		_dirty.erase(cell)
		_check(cell, touched)
	for chunk: int in touched:
		_meshes[chunk].buffer = _buffers[chunk]
	set_physics_process(not (_dirty.is_empty() and _later.is_empty()))


## Hides the tufts of a cell whose ground is gone or buried. The voxels decide, not the
## reported sphere: a blade's reach is as tall as it is wide, but it only cuts a thin layer.
func _check(cell: int, touched: Dictionary) -> void:
	for i in range(_first[cell], _first[cell + 1]):
		if not _shown[i] or absf(_terrain.distance_at(_spots[i])) < TOLERANCE:
			continue
		_shown[i] = 0
		_shown_count -= 1
		var chunk := cell / CELLS * CELL / CHUNK * CHUNKS + cell % CELLS * CELL / CHUNK
		# A tuft without size is not drawn. Its position stays.
		for k: int in [0, 2, 5, 8, 10]:
			_buffers[chunk][_slots[i] + k] = 0.0
		touched[chunk] = true

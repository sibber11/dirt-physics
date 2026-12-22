class_name GroundCover
extends Node3D
## Small plants without colliders that stand on the untouched ground. Digging or dumping on a plant
## removes it for good. Subclasses plant cell by cell and draw the buffers.

## Plants are looked up by small square cells.
const CELL := 2
const CELLS := DirtTerrain.HALF * 2 / CELL
## Clear of the sand along the canals.
const SHORE := 9.5
const FLOATS := 12
## How far the ground at a plant may move before the plant goes.
const TOLERANCE := 0.2
## Edits reach a little past the radius they report.
const REACH := 1.5
## Cells checked per tick, so many blasts at once do not cost a frame.
const CELLS_PER_TICK := 32
## Hanging slivers are cleared some time after a dig and without a signal, so look again then.
const LOOK_AGAIN := 90

var _terrain: DirtTerrain
var _spots := PackedVector3Array()
var _shown := PackedByteArray()
var _shown_count := 0
## Plants are stored cell by cell: those of cell i are _first[i] up to _first[i + 1].
var _first := PackedInt32Array()
## Which MultiMesh draws each plant, and where it sits in the buffer of that MultiMesh.
var _batches := PackedInt32Array()
var _slots := PackedInt32Array()
var _buffers: Array[PackedFloat32Array] = []
var _meshes: Array[MultiMesh] = []
## Cells to check now, and cells to check once more with the tick to do it. Oldest first.
var _dirty := {}
var _later := {}


func setup(terrain: DirtTerrain) -> void:
	_terrain = terrain
	# Plants never move, and hiding one must not wait for a physics tick.
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_plant()
	_first.append(_spots.size())
	_shown.resize(_spots.size())
	_shown.fill(1)
	_shown_count = _spots.size()
	_build_meshes()
	terrain.changed.connect(_on_changed)
	set_physics_process(_is_busy())


## Goes through all cells in order: appends to _first at the start of each, then adds its plants.
func _plant() -> void:
	pass


## Makes one entry in _meshes for every buffer.
func _build_meshes() -> void:
	pass


## Plants still standing.
func count() -> int:
	return _shown_count


## Plants still standing within `radius` of `pos`, measured flat across the map.
func count_near(pos: Vector3, radius: float) -> int:
	var total := 0
	for cell in _cells_near(pos, radius):
		for i in range(_first[cell], _first[cell + 1]):
			if _shown[i] and Vector2(_spots[i].x - pos.x, _spots[i].z - pos.z).length() <= radius:
				total += 1
	return total


func _add(at: Vector2, size: float, yaw: float, batch: int) -> void:
	var spot := Vector3(at.x, WorldMap.height_at(at.x, at.y), at.y)
	var c := cos(yaw) * size
	var s := sin(yaw) * size
	_batches.append(batch)
	_slots.append(_buffers[batch].size())
	_spots.append(spot)
	# Rows of the transform, sunk a little so nothing hangs over a slope.
	_buffers[batch].append_array(PackedFloat32Array([c, 0, s, spot.x, 0, size, 0, spot.y - 0.08, -s, 0, c, spot.z]))


## One mesh drawn at every place in a buffer.
func _multimesh(mesh: Mesh, buffer: PackedFloat32Array) -> MultiMesh:
	var multimesh := MultiMesh.new()
	if buffer.is_empty():
		return multimesh
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = mesh
	multimesh.instance_count = buffer.size() / FLOATS
	multimesh.buffer = buffer
	return multimesh


static func _on_shore(at: Vector2) -> bool:
	var channel := WorldMap.channel_distance(at.x, at.y)
	return channel < SHORE or (channel < WorldMap.VALLEY_HALF and WorldMap.height_at(at.x, at.y) < WorldMap.WATER_LEVEL + 1.0)


## Narrow steps in the cliff are level enough for plants, but the ground next to them is a wall.
static func _on_ledge(at: Vector2) -> bool:
	if at.y > WorldMap.CLIFF_Z + 3.0:
		return false
	for side: Vector2 in [Vector2(0, 1.5), Vector2(0, -1.5), Vector2(1.5, 0), Vector2(-1.5, 0)]:
		if absf(WorldMap.height_at(at.x + side.x, at.y + side.y) - WorldMap.height_at(at.x, at.y)) > 1.5:
			return true
	return false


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
	set_physics_process(_is_busy())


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
	_redraw(touched)
	set_physics_process(_is_busy())


func _redraw(touched: Dictionary) -> void:
	for batch: int in touched:
		_meshes[batch].buffer = _buffers[batch]


func _is_busy() -> bool:
	return not (_dirty.is_empty() and _later.is_empty())


## Hides the plants of a cell whose ground is gone or buried. The voxels decide, not the
## reported sphere: a blade's reach is as tall as it is wide, but it only cuts a thin layer.
func _check(cell: int, touched: Dictionary) -> void:
	for i in range(_first[cell], _first[cell + 1]):
		if not _shown[i] or absf(_terrain.distance_at(_spots[i])) < TOLERANCE:
			continue
		_hide(i)
		touched[_batches[i]] = true


func _hide(index: int) -> void:
	_shown[index] = 0
	_shown_count -= 1
	# A plant without size is not drawn. Its position stays.
	for k: int in [0, 2, 5, 8, 10]:
		_buffers[_batches[index]][_slots[index] + k] = 0.0

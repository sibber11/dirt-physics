class_name DirtTerrain
extends Node3D

signal changed(center: Vector3, radius: float)
signal cut(area: AABB)

const LAYER := 1
const HALF := 96
const BOTTOM := -32
const HEIGHT := 64
const BEDROCK := -26.0
const CELL := 0.5
const CELL_AREA := CELL * CELL
const GRID := 384
const CHUNK := 64
const CHUNKS := GRID / CHUNK
const CHUNK_POINTS := CHUNK + 1
const TILE := 16
const TILES := GRID / TILE
const TILE_REACH := 6.0
const LOOSE_FILL := 0.8
const BARE := 0.02
const DEEPEST_DIG := 1.0
const TELL_EVERY := 20
const MOUND_SLOPE := 0.5
const MOUND_EDGE := 1.3
## Rim and depth of a crater, as shares of its radius.
const BOWL := Vector2(1.2, 1.0)
const UNEVEN_RIM := 0.12
const RUBBLE := 0.35
const RUBBLE_AS_CLODS := 0.4
const BROKEN_HEIGHT := 0.7
const HEAVE := 2.5

var loose: LooseGround
var dug_kind: int = Soil.Kind.DIRT
var surface := Texture2DRD.new()
var natural := PackedFloat32Array()
var cells := PackedVector2Array()
var soils := PackedInt32Array()
var has_gpu := RenderingServer.get_rendering_device() != null

var _edits: Dictionary[int, Vector3] = {}
var _sent: Array[Array] = []
var _births := PackedFloat32Array()
var _too_little := 0.0
var _shapes: Array[HeightMapShape3D] = []
var _shape_data: Array[PackedByteArray] = []
var _dirty: Dictionary[int, bool] = {}
var _tiles := PackedInt32Array()
var _told := PackedInt32Array()
var _ticks := 0


func _init() -> void:
	natural.resize(GRID * GRID)
	cells.resize(GRID * GRID)
	soils.resize(GRID * GRID)
	for i in GRID * GRID:
		var at := place_of(i)
		natural[i] = WorldMap.height_at(at.x, at.y)
		soils[i] = WorldMap.soil_at(at.x, at.y) | WorldMap.natural_soil(at.x, at.y) << 2
		cells[i] = Vector2(natural[i], maxf(0.0, WorldMap.loose_at(at.x, at.y)))
	loose = LooseGround.new(self)
	for chunk in CHUNKS * CHUNKS:
		_add_collider(chunk)


func _physics_process(_delta: float) -> void:
	_ticks += 1
	for chunk in _dirty:
		_shapes[chunk].map_data = _chunk_heights(chunk)
	_dirty.clear()
	if _ticks % TELL_EVERY == 0:
		_tell_changes()


func _process(_delta: float) -> void:
	loose.refresh()


func add_looks(material: Material) -> void:
	var size := GRID * CELL / CHUNKS
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE * size
	plane.subdivide_width = CHUNK - 1
	plane.subdivide_depth = CHUNK - 1
	plane.material = material
	for chunk in CHUNKS * CHUNKS:
		var looks := MeshInstance3D.new()
		looks.mesh = plane
		looks.position = _chunk_middle(chunk)
		looks.custom_aabb = AABB(Vector3(-size / 2.0, BOTTOM, -size / 2.0), Vector3(size, HEIGHT, size))
		looks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(looks)


func natural_image() -> Image:
	return Image.create_from_data(GRID, GRID, false, Image.FORMAT_RF, natural.to_byte_array())


func is_ready() -> bool:
	return _ticks > 1


func is_settled() -> bool:
	return _edits.is_empty() and _sent.is_empty()


func is_ground(body: Object) -> bool:
	return body is Node and body.get_parent() == self


func contains(pos: Vector3, margin: float) -> bool:
	return AABB(Vector3(-HALF, BOTTOM, -HALF), Vector3(HALF * 2, HEIGHT, HALF * 2)).grow(-margin).has_point(pos)


static func place_of(cell: int) -> Vector2:
	return Vector2(cell % GRID, cell / GRID) * CELL - Vector2.ONE * HALF


static func cell_at(x: float, z: float) -> int:
	return clampi(roundi((z + HALF) / CELL), 0, GRID - 1) * GRID + clampi(roundi((x + HALF) / CELL), 0, GRID - 1)


func top(cell: int) -> float:
	return cells[cell].x + cells[cell].y


func loose_kind(cell: int) -> int:
	return soils[cell] & 3


func natural_kind(cell: int) -> int:
	return soils[cell] >> 2


func floor_of(cell: int) -> float:
	return minf(natural[cell] - DEEPEST_DIG, cells[cell].x)


func height_at(x: float, z: float) -> float:
	var place := (Vector2(x, z) + Vector2.ONE * HALF) / CELL
	place = place.clamp(Vector2.ZERO, Vector2.ONE * (GRID - 1.001))
	var corner := Vector2i(place)
	var part := place - Vector2(corner)
	var i := corner.y * GRID + corner.x
	return lerpf(lerpf(top(i), top(i + 1), part.x), lerpf(top(i + GRID), top(i + GRID + 1), part.x), part.y)


func normal_at(x: float, z: float) -> Vector3:
	return Vector3(height_at(x - CELL, z) - height_at(x + CELL, z), CELL * 2.0, height_at(x, z - CELL) - height_at(x, z + CELL)).normalized()


func is_solid(pos: Vector3) -> bool:
	return pos.y < height_at(pos.x, pos.z)


func distance_at(pos: Vector3) -> float:
	return (pos.y - height_at(pos.x, pos.z)) * normal_at(pos.x, pos.z).y


func surface_above(pos: Vector3) -> Vector3:
	return Vector3(pos.x, maxf(pos.y, height_at(pos.x, pos.z)), pos.z)


func raycast_down(from: Vector3, distance: float) -> Dictionary:
	var height := height_at(from.x, from.z)
	if maxf(absf(from.x), absf(from.z)) > HALF or height > from.y or height < from.y - distance:
		return {}
	return {position = Vector3(from.x, height, from.z), normal = normal_at(from.x, from.z)}


func touches(pos: Vector3, radius: float) -> bool:
	return distance_at(pos) < radius


func blast(center: Vector3, radius: float) -> void:
	var clods := RUBBLE_AS_CLODS if has_gpu else 0.0
	var turn := randf() * TAU
	for cell in cells_near(center, radius * BOWL.x * 1.2):
		var out := place_of(cell) - Vector2(center.x, center.z)
		var rim := radius * BOWL.x * (1.0 + UNEVEN_RIM * sin(out.angle() * 3.0 + turn) * sin(out.angle() * 5.0 - turn))
		var depth := radius * BOWL.y * (1.0 - out.length_squared() / (rim * rim))
		var firm_kind := natural_kind(cell)
		var top_kind := loose_kind(cell)
		var taken := _take(cell, minf(depth, top(cell) - maxf(center.y - depth, BEDROCK)))
		if taken == Vector2.ZERO:
			continue
		var broken := Vector2(taken.x, taken.y * LOOSE_FILL)
		add_loose(cell, (broken.x + broken.y) * RUBBLE * (1.0 - clods) / LOOSE_FILL, firm_kind if broken.x > broken.y else top_kind)
		var heights := broken * BROKEN_HEIGHT
		var bottom := Vector3(center.x + out.x, top(cell), center.z + out.y)
		_give_column(broken.x * RUBBLE * clods, bottom, heights.x, firm_kind)
		_give_column(broken.y * RUBBLE * clods, bottom + Vector3.UP * heights.x, heights.y, top_kind)
	changed.emit(center, radius * 1.15)
	cut.emit(AABB(center, Vector3.ZERO).grow(radius * 1.15))


func shed(volume: float, frame: Transform3D, half: Vector3, velocity: Vector3, kind: int) -> void:
	if has_gpu:
		_give_birth(volume, frame, half, velocity, kind)
	elif volume > 0.0:
		raise_mound(Vector3(frame.origin.x, height_at(frame.origin.x, frame.origin.z), frame.origin.z), pow(volume / GpuDirt.DIRT_PER_CUBE, 1.0 / 3.0), volume, kind)


func _give_column(dirt: float, bottom: Vector3, height: float, kind: int) -> void:
	_give_birth(dirt * CELL_AREA, Transform3D(Basis.IDENTITY, bottom + Vector3.UP * height / 2.0), Vector3(CELL, height, CELL) / 2.0, Vector3.UP * HEAVE, kind)


func _give_birth(volume: float, frame: Transform3D, half: Vector3, velocity: Vector3, kind: int) -> void:
	_too_little += volume
	while _too_little > pow(GpuDirt.RADII.x, 3.0) * GpuDirt.DIRT_PER_CUBE:
		var radius := minf(randf_range(GpuDirt.RADII.x, GpuDirt.RADII.y), pow(_too_little / GpuDirt.DIRT_PER_CUBE, 1.0 / 3.0))
		var spot := frame * (Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * half)
		_births.append_array([spot.x, spot.y, spot.z, radius, velocity.x, velocity.y, velocity.z, kind])
		_too_little -= pow(radius, 3.0) * GpuDirt.DIRT_PER_CUBE


func take_births(most: int) -> PackedFloat32Array:
	var taken := _births.slice(0, most * GpuDirt.FLOATS_PER_BIRTH)
	_births = _births.slice(taken.size())
	return taken


func waiting_dirt() -> float:
	var total := _too_little
	for i in range(3, _births.size(), GpuDirt.FLOATS_PER_BIRTH):
		total += pow(_births[i], 3.0) * GpuDirt.DIRT_PER_CUBE
	return total


func scoop(frame: Transform3D, half: Vector3) -> float:
	var inverse := frame.affine_inverse()
	var up := inverse.basis * Vector3.UP
	var volume := 0.0
	var mix := Soil.Mix.new()
	for cell in cells_near(frame.origin, (frame.basis * half).length()):
		var at := place_of(cell)
		var inside := _column_in_box(inverse * Vector3(at.x, 0.0, at.y), up, half)
		var lowest := maxf(inside.x, maxf(BEDROCK, floor_of(cell)))
		var taken := _take(cell, minf(top(cell), inside.y) - lowest)
		if taken == Vector2.ZERO:
			continue
		mix.add(natural_kind(cell), taken.x)
		mix.add(loose_kind(cell), taken.y)
		volume += (taken.x + taken.y * LOOSE_FILL) * CELL_AREA
	if volume > 0.0:
		dug_kind = mix.main()
		changed.emit(frame.origin, half.x)
		cut.emit(frame * AABB(-half, half * 2.0))
	return volume


func edit(cell: int, change: Vector2, kind := -1) -> void:
	cells[cell] += change
	if kind < 0 and cells[cell].y < BARE:
		kind = natural_kind(cell)
	var full := Vector3(change.x, change.y, kind + 1)
	_set_kind(cell, full.z)
	if has_gpu:
		_edits[cell] = _joined(_edits.get(cell, Vector3.ZERO), full)
	else:
		_mark_chunks(cell)


func add_loose(cell: int, rise: float, kind: int) -> void:
	var settles := randf() * (cells[cell].y + rise) < rise
	edit(cell, Vector2(0.0, rise), kind if settles else loose_kind(cell))


func raise_spot(x: int, z: int, rise: float, kind := -1) -> float:
	var added := 0.0
	for side_z in range(-1, 2):
		for side_x in range(-1, 2):
			var cell := cell_at(x + side_x * CELL, z + side_z * CELL)
			var change := maxf(rise * (1.0 - 0.5 * absi(side_x)) * (1.0 - 0.5 * absi(side_z)), -cells[cell].y)
			if change > 0.0:
				add_loose(cell, change, kind)
			else:
				edit(cell, Vector2(0.0, change))
			added += change * CELL_AREA
	return added


static func _joined(first: Vector3, second: Vector3) -> Vector3:
	return Vector3(first.x + second.x, first.y + second.y, second.z if second.z > 0.0 else first.z)


func _set_kind(cell: int, code: float) -> void:
	if code > 0.0:
		soils[cell] = soils[cell] & ~3 | int(code) - 1


static func cells_near(center: Vector3, reach: float) -> PackedInt32Array:
	var found := PackedInt32Array()
	var from := cell_at(center.x - reach, center.z - reach)
	var to := cell_at(center.x + reach, center.z + reach)
	for row in range(from / GRID, to / GRID + 1):
		for column in range(from % GRID, to % GRID + 1):
			found.append(row * GRID + column)
	return found


static func mound_reach(radius: float, kind: int) -> float:
	return maxf(1.0, radius * pow(16.0 / (3.0 * MOUND_SLOPE * Soil.REPOSE[kind]), 1.0 / 3.0) * MOUND_EDGE)


func raise_mound(ground: Vector3, radius: float, volume: float, kind: int) -> float:
	var reach := mound_reach(radius, kind)
	var curve := MOUND_SLOPE * Soil.REPOSE[kind] * MOUND_EDGE / (2.0 * reach)
	var columns: Array[Vector2] = []
	for cell in cells_near(ground, reach):
		var away := (place_of(cell) - Vector2(ground.x, ground.z)).length_squared()
		if away <= reach * reach:
			columns.append(Vector2(top(cell) + away * curve, cell))
	columns.sort()
	var level := _fill_level(columns, volume / (LOOSE_FILL * CELL_AREA))
	for column in columns:
		if column.x >= level:
			break
		loose.loosen(int(column.y), level - column.x)
		add_loose(int(column.y), level - column.x, kind)
	return volume


func take_edits(most: int, tick: int) -> PackedFloat32Array:
	var list := PackedFloat32Array()
	if _edits.is_empty():
		return list
	var now: Dictionary[int, Vector3] = {}
	for cell in _edits:
		if now.size() == most:
			break
		now[cell] = _edits[cell]
		list.append_array([cell, now[cell].x, now[cell].y, now[cell].z])
	for cell in now:
		_edits.erase(cell)
	_sent.append([tick, now])
	return list


func on_ground(seen: PackedVector2Array, tick: int) -> void:
	cells = seen
	_sent = _sent.filter(func(entry: Array) -> bool: return entry[0] > tick)
	for entry in _sent:
		_add_changes(entry[1])
	_add_changes(_edits)


func on_soils(seen: PackedInt32Array) -> void:
	soils = seen
	for entry in _sent:
		_add_kinds(entry[1])
	_add_kinds(_edits)


func on_tops(data: PackedByteArray) -> void:
	var size := CHUNK_POINTS * CHUNK_POINTS * 4
	for chunk in CHUNKS * CHUNKS:
		var part := data.slice(chunk * size, (chunk + 1) * size)
		if part != _shape_data[chunk]:
			_shape_data[chunk] = part
			_shapes[chunk].map_data = part.to_float32_array()


func on_tiles(ticks: PackedInt32Array) -> void:
	_tiles = ticks


func _add_changes(changes: Dictionary[int, Vector3]) -> void:
	for cell in changes:
		cells[cell] += Vector2(changes[cell].x, changes[cell].y)


func _add_kinds(changes: Dictionary[int, Vector3]) -> void:
	for cell in changes:
		_set_kind(cell, changes[cell].z)


func _tell_changes() -> void:
	if _tiles.is_empty() or _tiles == _told:
		return
	for tile in _tiles.size():
		if not _told.is_empty() and _tiles[tile] == _told[tile]:
			continue
		var middle := (Vector2(tile % TILES, tile / TILES) + Vector2.ONE * 0.5) * TILE * CELL - Vector2.ONE * HALF
		if _tiles[tile] > 0:
			loose.notice_tile(tile)
			changed.emit(Vector3(middle.x, height_at(middle.x, middle.y), middle.y), TILE_REACH)
	_told = _tiles


func _take(cell: int, height: float) -> Vector2:
	if height <= 0.0:
		return Vector2.ZERO
	var from_loose := minf(height, cells[cell].y)
	var taken := Vector2(height - from_loose, from_loose)
	edit(cell, -taken)
	return taken


static func _column_in_box(from: Vector3, up: Vector3, half: Vector3) -> Vector2:
	var inside := Vector2(-INF, INF)
	for axis in 3:
		if absf(up[axis]) < 0.0001:
			if absf(from[axis]) > half[axis]:
				return Vector2(INF, -INF)
			continue
		var one := (-half[axis] - from[axis]) / up[axis]
		var other := (half[axis] - from[axis]) / up[axis]
		inside = Vector2(maxf(inside.x, minf(one, other)), minf(inside.y, maxf(one, other)))
	return inside if inside.x < inside.y else Vector2(INF, -INF)


static func _fill_level(columns: Array[Vector2], volume: float) -> float:
	var total := volume
	for i in columns.size():
		total += columns[i].x
		var level := total / (i + 1)
		if i == columns.size() - 1 or level <= columns[i + 1].x:
			return level
	return -INF


static func _chunk_middle(chunk: int) -> Vector3:
	var middle := (Vector2(chunk % CHUNKS, chunk / CHUNKS) + Vector2.ONE * 0.5) * CHUNK * CELL - Vector2.ONE * HALF
	return Vector3(middle.x, 0.0, middle.y)


func _add_collider(chunk: int) -> void:
	var shape := HeightMapShape3D.new()
	shape.map_width = CHUNK_POINTS
	shape.map_depth = CHUNK_POINTS
	shape.map_data = _chunk_heights(chunk)
	_shapes.append(shape)
	_shape_data.append(PackedByteArray())
	var collider := CollisionShape3D.new()
	collider.shape = shape
	collider.scale = Vector3.ONE * CELL
	var body := StaticBody3D.new()
	body.collision_layer = LAYER
	body.collision_mask = 0
	body.position = _chunk_middle(chunk)
	body.add_child(collider)
	add_child(body)


func _chunk_heights(chunk: int) -> PackedFloat32Array:
	var heights := PackedFloat32Array()
	var corner := Vector2i(chunk % CHUNKS, chunk / CHUNKS) * CHUNK
	for z in CHUNK_POINTS:
		for x in CHUNK_POINTS:
			heights.append(top(mini(corner.y + z, GRID - 1) * GRID + mini(corner.x + x, GRID - 1)) / CELL)
	return heights


func _mark_chunks(cell: int) -> void:
	var at := Vector2i(cell % GRID, cell / GRID)
	for z: int in [(at.y - 1) / CHUNK, at.y / CHUNK]:
		for x: int in [(at.x - 1) / CHUNK, at.x / CHUNK]:
			_dirty[z * CHUNKS + x] = true

class_name LooseGround
extends RefCounted

const HALF := DirtTerrain.HALF
const SIZE := HALF * 2
const REACH := 1.2
const GIVE := 0.8
const THIN := 0.12
const TREAD := Vector2(0.6, 1.3)
const AHEAD := 0.2
const RIM := Vector2(1.6, 2.6)
const CRUMBLE := 0.2
const STEP := 0.08
const GRAIN := 500.0 / 32767.0
const WINDOW := 3

var texture: ImageTexture

var _terrain: DirtTerrain
var _depth := PackedFloat32Array()
var _packed := PackedFloat32Array()
var _image := Image.create_empty(SIZE, SIZE, false, Image.FORMAT_RGF)
var _stale := false
var _sink := PackedFloat32Array()
var _rise := PackedFloat32Array()
var _owed := 0.0


func _init(terrain: DirtTerrain) -> void:
	_terrain = terrain
	_depth.resize(SIZE * SIZE)
	_packed.resize(SIZE * SIZE)
	_sink.resize(SIZE * SIZE)
	_rise.resize(SIZE * SIZE)
	for z in SIZE:
		for x in SIZE:
			_set_cell(z * SIZE + x, WorldMap.loose_at(x - HALF, z - HALF), 0.0)
	texture = ImageTexture.create_from_image(_image)


func refresh() -> void:
	if _stale:
		_stale = false
		texture.update(_image)


func depth_at(pos: Vector3) -> float:
	var cell := _cell(roundi(pos.x), roundi(pos.z))
	return _depth[cell] if cell >= 0 else 0.0


func compactness_at(pos: Vector3) -> float:
	var cell := _cell(roundi(pos.x), roundi(pos.z))
	return _packed[cell] if cell >= 0 and _depth[cell] > THIN else 1.0


func softness_at(pos: Vector3, firmness: float) -> float:
	return clampf(firmness - compactness_at(pos), 0.0, 1.0) * minf(depth_at(pos), 1.0)


func shift(x: int, z: int, rise: float) -> void:
	var cell := _cell(x, z)
	if cell < 0 or rise == 0.0:
		return
	var depth := maxf(0.0, _depth[cell] + rise)
	_set_cell(cell, depth, _packed[cell] * _depth[cell] / depth if rise > 0.0 else _packed[cell])


func clear(center: Vector3, radius: float) -> void:
	for z in range(floori(center.z - radius), ceili(center.z + radius) + 1):
		for x in range(floori(center.x - radius), ceili(center.x + radius) + 1):
			if Vector2(x - center.x, z - center.z).length() < radius:
				shift(x, z, -INF)


func press(feet: Array[Vector3], out: Vector3, ahead: Vector3, firmness: float, share: float) -> float:
	var pressed := {}
	var edges := {}
	for i in feet.size():
		var foot := feet[i]
		if not _terrain.contains(foot, 9.0):
			continue
		var pushed := 0.0
		for z in range(floori(foot.z - TREAD.y), ceili(foot.z + TREAD.y) + 1):
			for x in range(floori(foot.x - TREAD.y), ceili(foot.x + TREAD.y) + 1):
				var at := Vector2i(x, z)
				var cell := _cell(x, z)
				if pressed.has(at) or _depth[cell] < THIN:
					continue
				var weight := 1.0 - smoothstep(TREAD.x, TREAD.y, Vector2(x - foot.x, z - foot.z).length())
				var gain := (firmness - _packed[cell]) * share * weight
				if gain < 0.002:
					continue
				var sink := minf(_depth[cell], REACH) * gain * GIVE
				pressed[at] = true
				pushed += sink
				_sink[cell] += sink
				_packed[cell] += gain
		if pushed <= 0.0:
			continue
		var front := AHEAD if i == 0 else 0.0
		for part: Array in [[out, 1.0 - front], [ahead, front]]:
			for step in 3:
				var spot: Vector3 = foot + (part[0] as Vector3) * lerpf(RIM.x, RIM.y, step / 2.0)
				var at := Vector2i(roundi(spot.x), roundi(spot.z))
				edges[at] = edges.get(at, 0.0) + pushed * float(part[1]) / 3.0
	return 0.0 if pressed.is_empty() else _move(feet, pressed, edges)


func _move(feet: Array[Vector3], pressed: Dictionary, edges: Dictionary) -> float:
	for at: Vector2i in pressed:
		edges.erase(at)
	var sinking := pressed.keys().filter(func(at: Vector2i) -> bool: return _sink[_cell(at.x, at.y)] >= STEP)
	if sinking.is_empty():
		return 0.0
	var area := AABB(feet[0], Vector3.ZERO)
	for foot in feet:
		area = area.expand(foot)
	var origin := Vector3i(area.position.floor()) - Vector3i(4, WINDOW + 1, 4)
	var size := Vector3i(area.end.ceil()) + Vector3i(4, WINDOW + 1, 4) - origin + Vector3i.ONE
	var channel := 1 << VoxelBuffer.CHANNEL_SDF
	var buffer := VoxelBuffer.new()
	buffer.create(size.x, size.y, size.z)
	_terrain.tool.copy(origin, buffer, channel, false)
	var taken := 0.0
	for at: Vector2i in sinking:
		var cell := _cell(at.x, at.y)
		var gone := _slide(buffer, size, at.x - origin.x, at.y - origin.z, -_sink[cell])
		_sink[cell] = 0.0
		shift(at.x, at.y, gone)
		taken -= gone
	var crumbs := taken * CRUMBLE
	_owed += taken - crumbs
	var weights := 0.0
	for at: Vector2i in edges:
		weights += edges[at]
	var covered := Vector3.INF
	if weights > 0.0 and _owed > 0.0:
		var each := _owed / weights
		_owed = 0.0
		for at: Vector2i in edges:
			var cell := _cell(at.x, at.y)
			_rise[cell] += edges[at] * each
			if _rise[cell] < STEP:
				continue
			var added := _slide(buffer, size, at.x - origin.x, at.y - origin.z, _rise[cell])
			_owed += _rise[cell] - added
			_rise[cell] = 0.0
			if _depth[cell] <= 0.0 and added > 0.0:
				covered = Vector3(at.x, feet[0].y, at.y)
			shift(at.x, at.y, added)
	_terrain.tool.paste(origin, buffer, channel)
	if covered != Vector3.INF:
		_terrain.changed.emit(covered, 1.0)
	return crumbs


func _slide(buffer: VoxelBuffer, size: Vector3i, x: int, z: int, rise: float) -> float:
	if x < 0 or z < 0 or x >= size.x or z >= size.z:
		return 0.0
	var old := PackedFloat32Array()
	old.resize(size.y)
	for y in size.y:
		old[y] = buffer.get_voxel_f(x, y, z, VoxelBuffer.CHANNEL_SDF)
	var gained := 0.0
	var from := -signi(roundi(signf(rise)))
	for y in range(1, size.y - 1):
		var now := snappedf(lerpf(old[y], old[y + from], minf(absf(rise), 1.0)), GRAIN)
		buffer.set_voxel_f(now + signf(now) * GRAIN * 0.1, x, y, z, VoxelBuffer.CHANNEL_SDF)
		gained += DirtTerrain.filled(buffer.get_voxel_f(x, y, z, VoxelBuffer.CHANNEL_SDF)) - DirtTerrain.filled(old[y])
	return gained


func _cell(x: int, z: int) -> int:
	return (z + HALF) * SIZE + x + HALF if x >= -HALF and x < HALF and z >= -HALF and z < HALF else -1


func _set_cell(cell: int, depth: float, packed: float) -> void:
	_depth[cell] = depth
	_packed[cell] = packed
	_image.set_pixel(cell % SIZE, cell / SIZE, Color(depth, packed, 0))
	_stale = true

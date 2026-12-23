class_name LooseGround
extends RefCounted

const HALF := DirtTerrain.HALF
const SIZE := HALF * 2
const REACH := 1.2
const THIN := 0.12
const TREAD := Vector2(0.6, 1.3)
const AHEAD := 0.2
const RIM := Vector2(1.6, 2.6)
const TRACE := 0.02
const STEP := 0.08
const GRAIN := 500.0 / 32767.0
const WINDOW := 3
const FLAT := 0.04
const DRUM_REACH := 2.5

var texture: ImageTexture

var _terrain: DirtTerrain
var _depth := PackedFloat32Array()
var _packed := PackedFloat32Array()
var _image := Image.create_empty(SIZE, SIZE, false, Image.FORMAT_RGBF)
var _stale := false
var _kind := PackedByteArray()
var _natural := PackedByteArray()
var _foreign := PackedFloat32Array()
var _sink := PackedFloat32Array()
var _rise := PackedFloat32Array()
var _owed := 0.0


func _init(terrain: DirtTerrain) -> void:
	_terrain = terrain
	_depth.resize(SIZE * SIZE)
	_packed.resize(SIZE * SIZE)
	_sink.resize(SIZE * SIZE)
	_kind.resize(SIZE * SIZE)
	_natural.resize(SIZE * SIZE)
	_foreign.resize(SIZE * SIZE)
	_rise.resize(SIZE * SIZE)
	for z in SIZE:
		for x in SIZE:
			_kind[z * SIZE + x] = WorldMap.soil_at(x - HALF, z - HALF)
			_natural[z * SIZE + x] = WorldMap.natural_soil(x - HALF, z - HALF)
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
	var kind := kind_at(pos)
	var packed := compactness_at(pos)
	var soft := clampf(firmness * Soil.FIRMEST[kind] - packed, 0.0, 1.0) + Soil.DRAG[kind] * (1.0 - packed)
	return soft * minf(depth_at(pos), 1.0)


func kind_at(pos: Vector3) -> int:
	var cell := _cell(roundi(pos.x), roundi(pos.z))
	return _kind[cell] if cell >= 0 else Soil.Kind.DIRT


func kind_below(pos: Vector3) -> int:
	var cell := _cell(roundi(pos.x), roundi(pos.z))
	if cell < 0:
		return Soil.Kind.DIRT
	return _natural[cell] if _terrain.is_solid(pos + Vector3.UP * _depth[cell]) else _kind[cell]


func dig(x: int, z: int, volume: float, mix: Soil.Mix) -> void:
	var cell := _cell(x, z)
	if cell < 0 or volume <= 0.0:
		return
	var from_loose := minf(volume, _depth[cell])
	mix.add(_kind[cell], from_loose)
	mix.add(_natural[cell], volume - from_loose)
	shift(x, z, -volume)


func _mix_in(cell: int, rise: float, kind: int) -> void:
	if kind == _kind[cell]:
		_foreign[cell] = maxf(0.0, _foreign[cell] - rise)
		return
	_foreign[cell] += rise
	var depth := _depth[cell] + rise
	if _foreign[cell] > depth / 2.0:
		_kind[cell] = kind
		_foreign[cell] = maxf(0.0, depth - _foreign[cell])


func shift(x: int, z: int, rise: float, kind := -1) -> void:
	var cell := _cell(x, z)
	if cell < 0 or rise == 0.0:
		return
	var depth := maxf(0.0, _depth[cell] + rise)
	if rise > 0.0:
		_mix_in(cell, rise, _kind[cell] if kind < 0 else kind)
	elif depth < TRACE:
		_kind[cell] = _natural[cell]
		_foreign[cell] = 0.0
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
				var soil := _kind[cell]
				var gain := (firmness * Soil.FIRMEST[soil] - _packed[cell]) * minf(share * Soil.PACK_RATE[soil], 1.0) * weight
				if gain < 0.002:
					continue
				var sink := minf(_depth[cell], REACH) * gain * Soil.GIVE[soil]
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
	return 0.0 if pressed.is_empty() else _move(feet, pressed, edges, Soil.CRUMBLE[kind_at(feet[0])])


func roll(drum: Transform3D, half: Vector2, firmness: float, share: float) -> float:
	var right := drum.basis.x.slide(Vector3.UP).normalized()
	var ahead := right.cross(Vector3.UP)
	var tilt := -Vector2(drum.basis.y.dot(right), drum.basis.y.dot(ahead)) / maxf(drum.basis.y.y, 0.3)
	var heights: Dictionary[Vector2i, float] = {}
	var loose := false
	var compactness := 0.0
	var mean := 0.0
	var reach := half.length()
	for z in range(ceili(drum.origin.z - reach), floori(drum.origin.z + reach) + 1):
		for x in range(ceili(drum.origin.x - reach), floori(drum.origin.x + reach) + 1):
			var spot := Vector3(x, drum.origin.y, z)
			var offset := Vector2((spot - drum.origin).dot(right), (spot - drum.origin).dot(ahead))
			if absf(offset.x) > half.x or absf(offset.y) > half.y or not _terrain.contains(spot, 9.0):
				continue
			heights[Vector2i(x, z)] = _terrain.surface_above(spot + Vector3.DOWN * DRUM_REACH).y - tilt.dot(offset)
			mean += heights[Vector2i(x, z)]
			compactness += compactness_at(spot)
			loose = loose or _depth[_cell(x, z)] >= THIN
	if not loose:
		return 1.0
	mean /= heights.size()
	var pressed := {}
	var edges := {}
	for at in heights:
		var cell := _cell(at.x, at.y)
		var excess := heights[at] - mean
		if excess < -FLAT:
			edges[at] = -excess
		if _depth[cell] < THIN:
			continue
		_set_cell(cell, _depth[cell], maxf(_packed[cell], lerpf(_packed[cell], firmness * Soil.FIRMEST[_kind[cell]], share)))
		if excess > FLAT:
			pressed[at] = true
			_sink[cell] += minf(excess, _depth[cell]) * share
	if not pressed.is_empty() and not edges.is_empty():
		_move([drum.origin - right * half.x, drum.origin, drum.origin + right * half.x], pressed, edges, 0.0)
	return compactness / heights.size()


func _move(feet: Array[Vector3], pressed: Dictionary, edges: Dictionary, crumble: float) -> float:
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
	var kind := _kind[_cell(sinking[0].x, sinking[0].y)]
	for at: Vector2i in sinking:
		var cell := _cell(at.x, at.y)
		var gone := _slide(buffer, size, at.x - origin.x, at.y - origin.z, -_sink[cell])
		_sink[cell] = 0.0
		shift(at.x, at.y, gone)
		taken -= gone
	var crumbs := taken * crumble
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
			shift(at.x, at.y, added, kind)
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
	_image.set_pixel(cell % SIZE, cell / SIZE, Color(depth, packed, _kind[cell]))
	_stale = true

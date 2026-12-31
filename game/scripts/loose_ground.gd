class_name LooseGround
extends RefCounted

const HALF := DirtTerrain.HALF
const SIZE := HALF * 2
const REACH := 1.2
const THIN := 0.12
const TREAD := Vector2(0.6, 1.3)
const AHEAD := 0.2
const RIM := Vector2(1.6, 2.6)
const STEP := 0.08
const FLAT := 0.04
const TILE := DirtTerrain.TILE / 2
const NOTICED := 0.02
const DRUM_REACH := 2.5

var texture: ImageTexture

var _terrain: DirtTerrain
var _packed := PackedFloat32Array()
var _known_depth := PackedFloat32Array()
var _packed_tiles: Dictionary[int, bool] = {}
var _image := Image.create_empty(SIZE, SIZE, false, Image.FORMAT_RF)
var _stale := false
var _sink := PackedFloat32Array()
var _rise := PackedFloat32Array()
var _owed := 0.0


func _init(terrain: DirtTerrain) -> void:
	_terrain = terrain
	_packed.resize(SIZE * SIZE)
	_known_depth.resize(SIZE * SIZE)
	_sink.resize(SIZE * SIZE)
	_rise.resize(SIZE * SIZE)
	texture = ImageTexture.create_from_image(_image)


func refresh() -> void:
	if _stale:
		_stale = false
		texture.update(_image)


func depth_at(pos: Vector3) -> float:
	var cell := _cell(roundi(pos.x), roundi(pos.z))
	return _depth(cell) if cell >= 0 else 0.0


func compactness_at(pos: Vector3) -> float:
	var cell := _cell(roundi(pos.x), roundi(pos.z))
	return _packed[cell] if cell >= 0 and _depth(cell) > THIN else 1.0


func softness_at(pos: Vector3, firmness: float) -> float:
	var kind := kind_at(pos)
	var packed := compactness_at(pos)
	var soft := clampf(firmness * Soil.FIRMEST[kind] - packed, 0.0, 1.0) + Soil.DRAG[kind] * (1.0 - packed)
	return soft * minf(depth_at(pos), 1.0)


func kind_at(pos: Vector3) -> int:
	return _terrain.loose_kind(DirtTerrain.cell_at(pos.x, pos.z))


func kind_below(pos: Vector3) -> int:
	var cell := DirtTerrain.cell_at(pos.x, pos.z)
	return _terrain.natural_kind(cell) if pos.y < _terrain.cells[cell].x else _terrain.loose_kind(cell)


func loosen(ground_cell: int, rise: float) -> void:
	_mix_in(_under(ground_cell), rise)


func notice_tile(tile: int) -> void:
	if not _packed_tiles.has(tile):
		return
	var corner := tile / DirtTerrain.TILES * TILE * SIZE + tile % DirtTerrain.TILES * TILE
	for z in TILE:
		for x in TILE:
			var cell := corner + z * SIZE + x
			if _packed[cell] <= 0.0:
				continue
			var depth := _depth(cell)
			if depth > _known_depth[cell] + NOTICED:
				_set_cell(cell, _packed[cell] * _known_depth[cell] / depth)
			elif depth < _known_depth[cell]:
				_known_depth[cell] = depth


func _mix_in(cell: int, rise: float) -> void:
	var depth := _depth(cell)
	_set_cell(cell, _packed[cell] * depth / (depth + rise))
	_known_depth[cell] = depth + rise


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
				if pressed.has(at) or _depth(cell) < THIN:
					continue
				var weight := 1.0 - smoothstep(TREAD.x, TREAD.y, Vector2(x - foot.x, z - foot.z).length())
				var soil := _kind(cell)
				var gain := (firmness * Soil.FIRMEST[soil] - _packed[cell]) * minf(share * Soil.PACK_RATE[soil], 1.0) * weight
				if gain < 0.002:
					continue
				var sink := minf(_depth(cell), REACH) * gain * Soil.GIVE[soil]
				pressed[at] = true
				pushed += sink
				_sink[cell] += sink
				_set_cell(cell, _packed[cell] + gain)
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
			loose = loose or _depth(_cell(x, z)) >= THIN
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
		if _depth(cell) < THIN:
			continue
		_set_cell(cell, maxf(_packed[cell], lerpf(_packed[cell], firmness * Soil.FIRMEST[_kind(cell)], share)))
		if excess > FLAT:
			pressed[at] = true
			_sink[cell] += minf(excess, _depth(cell)) * share
	if not pressed.is_empty() and not edges.is_empty():
		_move([drum.origin - right * half.x, drum.origin, drum.origin + right * half.x], pressed, edges, 0.0)
	return compactness / heights.size()


func _move(feet: Array[Vector3], pressed: Dictionary, edges: Dictionary, crumble: float) -> float:
	for at: Vector2i in pressed:
		edges.erase(at)
	var sinking := pressed.keys().filter(func(at: Vector2i) -> bool: return _sink[_cell(at.x, at.y)] >= STEP)
	if sinking.is_empty():
		return 0.0
	var taken := 0.0
	var kind := _kind(_cell(sinking[0].x, sinking[0].y))
	for at: Vector2i in sinking:
		var cell := _cell(at.x, at.y)
		taken -= _terrain.raise_spot(at.x, at.y, -_sink[cell])
		_sink[cell] = 0.0
		_set_cell(cell, _packed[cell])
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
			if _depth(cell) <= 0.0:
				covered = Vector3(at.x, feet[0].y, at.y)
			_mix_in(cell, _rise[cell])
			_terrain.raise_spot(at.x, at.y, _rise[cell], kind)
			_rise[cell] = 0.0
	if covered != Vector3.INF:
		_terrain.changed.emit(covered, 1.0)
	return crumbs * DirtTerrain.LOOSE_FILL


func _cell(x: int, z: int) -> int:
	return (z + HALF) * SIZE + x + HALF if x >= -HALF and x < HALF and z >= -HALF and z < HALF else -1


func _under(ground_cell: int) -> int:
	return ground_cell / DirtTerrain.GRID / 2 * SIZE + ground_cell % DirtTerrain.GRID / 2


func _over(cell: int) -> int:
	return cell / SIZE * 2 * DirtTerrain.GRID + cell % SIZE * 2


func _depth(cell: int) -> float:
	return _terrain.cells[_over(cell)].y


func _kind(cell: int) -> int:
	return _terrain.loose_kind(_over(cell))


func _set_cell(cell: int, packed: float) -> void:
	_packed[cell] = packed
	_known_depth[cell] = _depth(cell)
	if packed > 0.0:
		_packed_tiles[cell / SIZE / TILE * DirtTerrain.TILES + cell % SIZE / TILE] = true
	_image.set_pixel(cell % SIZE, cell / SIZE, Color(packed, 0.0, 0.0))
	_stale = true

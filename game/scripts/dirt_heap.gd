class_name DirtHeap
extends Node3D
## Loose dirt in a bucket or truck bed. Chunks that land roll over the heap, come to rest and sink
## into it, which raises the heap at that spot. The heap is a grid of columns that slumps when it
## gets too steep, and runs out over the lowest edge when tipped.
## Positions are in the space of the container: y is up from its floor when it stands level.

const CELL := 0.42
## Steepest slope, as rise over run, while tipping shakes the dirt loose.
const SHAKEN := 0.3
## Slope a chunk lying on the heap starts to roll down.
const ROLLS := 0.9
## Share of a slope's excess that moves per sweep. Above 0.25 the heap would ripple.
const SLUMP := 0.22
const SWEEPS := 2
const TIPPING_SWEEPS := 3
## Less movement than this in a sweep counts as lying still.
const CREEP := 0.004
## Seconds a chunk lies on the heap before it sinks in, and how long that takes.
const REST := Vector2(0.7, 1.6)
const SINK_TIME := 0.35
## Rolling chunks sink in after this much longer, so none rolls around forever.
const RESTLESS := 2.0
## Loose dirt per poured chunk, roughly. Less than this waits for more.
const CHUNK := 0.012
## The heap stops sliding while this much is still falling, so dirt never vanishes ahead of its chunks.
const MOST_FALLING := 0.12
const BUMP := 0.13
const REDRAW_EVERY := 2
const BARE := 0.03
## Way out over each edge.
const OUT: Array[Vector3] = [Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD, Vector3.BACK]

class Rider:
	var clod: ClodPool.Clod
	var pos: Vector3
	var velocity: Vector3
	var turn: Basis
	var rest: float
	var sinking := 0.0

## Dirt in the heap, chunks lying on it included.
var dirt := 0.0
## Dirt that ran over an edge and still has to fall, and where: [position, way out].
var falling := 0.0
var spots: Array[Array] = []
var riders: Array[Rider] = []
var kind: int = Soil.Kind.DIRT
## Width of the pour compared with the container, and how fast it leaves the edge.
var pour_width := 1.0
var pour_speed := 1.5

var _clods: ClodPool
var _mix := Soil.Mix.new()
## Left, right, front (-Z) and back edges, and the height of the wall at each.
var _low: Vector2
var _size: Vector2
var _rims: Array[float]
## Volume shown for each unit of dirt.
var _bulk: float
var _columns: Vector2i
var _cell: Vector2
var _heights := PackedFloat32Array()
var _bumps := PackedFloat32Array()
var _surface := MeshInstance3D.new()
var _mesh := ArrayMesh.new()
var _lumps := MultiMeshInstance3D.new()
var _lump_spots: Array[Transform3D] = []
var _busy := 0
var _dirty := true
var _drawn := 0
var _flip := false


func _init(area: Rect2, rims: Array[float], bulk: float) -> void:
	_low = area.position
	_size = area.size
	_rims = rims
	_bulk = bulk
	_columns = Vector2i((area.size / CELL).ceil())
	_cell = area.size / Vector2(_columns)
	_heights.resize(_columns.x * _columns.y)
	for i in (_columns.x + 1) * (_columns.y + 1):
		_bumps.append(randf_range(-1.0, 1.0))


func setup(clods: ClodPool) -> void:
	_clods = clods
	_surface.mesh = _mesh
	add_child(_surface)
	var lumps := MultiMesh.new()
	lumps.transform_format = MultiMesh.TRANSFORM_3D
	lumps.mesh = clods.chunk_mesh()
	lumps.instance_count = int(_size.x * _size.y * 4.0)
	for i in lumps.instance_count:
		var spot := Vector3(_low.x + _size.x * randf_range(0.04, 0.96), 0, _low.y + _size.y * randf_range(0.04, 0.96))
		var turn := Basis.from_euler(Vector3(randf(), randf(), randf()) * TAU).scaled(Vector3.ONE * randf_range(0.1, 0.27))
		_lump_spots.append(Transform3D(turn, spot))
	_lumps.multimesh = lumps
	add_child(_lumps)


func _show_kind() -> void:
	if kind != _mix.main():
		kind = _mix.main()
		_surface.set_instance_shader_parameter("kind", float(kind))
		_lumps.set_instance_shader_parameter("kind", float(kind))
		_touch()


func set_rim(edge: int, height: float) -> void:
	_rims[edge] = height


## Height of the dirt at a spot.
func height_at(x: float, z: float) -> float:
	return _heights[_index(x, z)]


func highest() -> float:
	var top := 0.0
	for height in _heights:
		top = maxf(top, height)
	return top


## Volume shown, as dirt. Without the chunks that have not sunk in yet.
func merged_dirt() -> float:
	var total := 0.0
	for height in _heights:
		total += height
	return total * _cell.x * _cell.y / _bulk


func _index(x: float, z: float) -> int:
	return clampi(int((x - _low.x) / _cell.x), 0, _columns.x - 1) + clampi(int((z - _low.y) / _cell.y), 0, _columns.y - 1) * _columns.x


## Takes in the chunks that touch the heap or the floor. `depth` keeps them away from the open front.
## Returns the dirt they hold.
func board(frame: Transform3D, box: AABB, carrier: Vector3, depth := 0.0) -> float:
	var inverse := frame.affine_inverse()
	var gained := 0.0
	for clod in _clods.inside(frame, box):
		var pos: Vector3 = inverse * clod.body.global_position
		if pos.z < _low.y + depth or pos.y > height_at(pos.x, pos.z) + clod.radius * 1.1:
			continue
		var rider := Rider.new()
		rider.clod = clod
		rider.pos = pos
		rider.velocity = inverse.basis * (clod.body.linear_velocity - carrier)
		rider.turn = inverse.basis * clod.body.global_basis
		rider.rest = randf_range(REST.x, REST.y)
		_clods.pick_up(clod)
		riders.append(rider)
		_mix.add(clod.kind, clod.dirt, dirt)
		_show_kind()
		dirt += clod.dirt
		gained += clod.dirt
	return gained


## Moves the heap by one tick. Returns the dirt of chunks that rolled off it.
func step(frame: Transform3D, carrier: Vector3, gravity: float, delta: float, shaken: bool) -> float:
	var before := dirt
	var rolled_off := 0.0
	var up := frame.basis.inverse() * Vector3.UP
	if not riders.is_empty():
		_roll(frame, carrier, up, gravity, delta, shaken)
		rolled_off = before - dirt
	if (_busy > 0 or shaken) and dirt > 0.0 and up.y > 0.2 and falling < MOST_FALLING:
		_busy -= 1
		for i in TIPPING_SWEEPS if shaken else SWEEPS:
			_slump(up, shaken)
	if shaken and riders.is_empty() and merged_dirt() < 0.0001:
		# Rounding must not leave a trace of dirt in an empty container.
		falling += dirt
		dirt = 0.0
		_heights.fill(0.0)
		_dirty = true
	return rolled_off


## Turns fallen dirt back into chunks. Returns the dirt that left.
func pour(count: int, frame: Transform3D, carrier: Vector3) -> float:
	var gone := 0.0
	for i in count:
		# Slivers wait until they make a chunk, or the heap is empty.
		if falling <= 0.0 or (falling < CHUNK and dirt > 0.0):
			break
		if spots.is_empty():
			spots.append([Vector3(_low.x + _size.x / 2.0, 0.1, _low.y) if _rims[2] <= _rims[3] else Vector3(_low.x + _size.x / 2.0, 0.1, _low.y + _size.y), Vector3.FORWARD if _rims[2] <= _rims[3] else Vector3.BACK])
		var spot: Array = spots.pick_random()
		var pos: Vector3 = spot[0] + Vector3(randf_range(-0.2, 0.2), randf_range(0.0, 0.25), randf_range(-0.2, 0.2))
		pos.x *= pour_width
		var used := _clods.crumble_out(falling, frame * pos, carrier + frame.basis * (spot[1] as Vector3) * pour_speed * randf_range(0.7, 1.3), Vector3.ZERO, ClodPool.CHUNK_RADIUS, kind)
		if used <= 0.0:
			break
		falling = maxf(0.0, falling - used)
		gone += used
	if falling < 0.000001:
		spots.clear()
	return gone


func _touch() -> void:
	_busy = 40
	_dirty = true


## Chunks roll downhill over the heap, slow down, and sink into it.
func _roll(frame: Transform3D, carrier: Vector3, up: Vector3, gravity: float, delta: float, shaken: bool) -> void:
	var high := _low + _size
	for i in range(riders.size() - 1, -1, -1):
		var rider := riders[i]
		var clod := rider.clod
		var pos := rider.pos
		if rider.sinking <= 0.0:
			var here := height_at(pos.x, pos.z)
			var slope := Vector2(
				(height_at(pos.x + _cell.x, pos.z) - height_at(pos.x - _cell.x, pos.z)) / (2.0 * _cell.x) * up.y + up.x,
				(height_at(pos.x, pos.z + _cell.y) - height_at(pos.x, pos.z - _cell.y)) / (2.0 * _cell.y) * up.y + up.z)
			var flat := Vector2(rider.velocity.x, rider.velocity.z)
			if slope.length() > (SHAKEN if shaken else ROLLS):
				flat -= slope * gravity * delta * 0.6
			flat *= exp(-delta * (1.5 if shaken else 5.0))
			pos.x += flat.x * delta
			pos.z += flat.y * delta
			var over := -1
			for edge in 4:
				var past: float = [_low.x - pos.x, pos.x - high.x, _low.y - pos.z, pos.z - high.y][edge]
				if past > -clod.radius * 0.5 and here < _rims[edge]:
					# Against the wall.
					if edge < 2:
						pos.x = _low.x + clod.radius * 0.5 if edge == 0 else high.x - clod.radius * 0.5
						flat.x = 0.0
					else:
						pos.z = _low.y + clod.radius * 0.5 if edge == 2 else high.y - clod.radius * 0.5
						flat.y = 0.0
				elif past > 0.0:
					over = edge
			if over >= 0:
				# Rolled off: a loose clod again.
				dirt = maxf(0.0, dirt - clod.dirt)
				riders.remove_at(i)
				if shaken:
					pos.x *= pour_width
				_clods.put_down(clod, frame * pos, carrier + frame.basis * Vector3(flat.x, 0.0, flat.y), not shaken)
				continue
			# Falls the last bit onto the surface instead of jumping there.
			pos.y = move_toward(pos.y, here + clod.radius * 0.45, 6.0 * delta)
			rider.velocity = Vector3(flat.x, 0.0, flat.y)
			if flat.length() > 0.05:
				rider.turn = Basis(Vector3(flat.y, 0, -flat.x).normalized(), flat.length() * delta / clod.radius) * rider.turn
			rider.rest -= delta
			if not shaken and rider.rest <= (0.0 if flat.length() < 0.6 else -RESTLESS):
				rider.sinking = SINK_TIME
				_add(pos, clod)
		else:
			rider.sinking -= delta
			pos.y -= clod.radius * delta / SINK_TIME
			if rider.sinking <= 0.0:
				riders.remove_at(i)
				_clods.absorb(clod)
				continue
		rider.pos = pos
		clod.body.global_transform = Transform3D(frame.basis * rider.turn, frame * pos).orthonormalized()


## Raises the heap under a chunk that sinks in, over about the chunk's width.
func _add(pos: Vector3, clod: ClodPool.Clod) -> void:
	var tries: Array[int] = []
	for x: float in [-0.6, 0.0, 0.6]:
		for z: float in [-0.6, 0.0, 0.6]:
			tries.append(_index(pos.x + x * clod.radius, pos.z + z * clod.radius))
	for i in tries:
		_heights[i] += clod.dirt * _bulk / (_cell.x * _cell.y * tries.size())
	_touch()


func _run_out(volume: float, from: int, edge: int) -> void:
	var amount := volume * _cell.x * _cell.y / _bulk
	dirt = maxf(0.0, dirt - amount)
	falling += amount
	var x := _low.x + (from % _columns.x + 0.5) * _cell.x
	var z := _low.y + (from / _columns.x + 0.5) * _cell.y
	var out: Vector3 = OUT[edge]
	var spot := Vector3(x, maxf(_rims[edge], 0.0) + 0.15, z) + out * 0.65
	if spots.size() < 12:
		spots.append([spot, out])
	else:
		spots[randi() % 12] = [spot, out]


## One sweep: columns too steep for their neighbour, or too high for the wall, give dirt away.
func _slump(up: Vector3, shaken: bool) -> void:
	var repose := SHAKEN if shaken else Soil.REPOSE[kind]
	var wide := _columns.x
	var deep := _columns.y
	var step_x := up.x * _cell.x
	var step_z := up.z * _cell.y
	var limit_x := repose * _cell.x * up.y
	var limit_z := repose * _cell.y * up.y
	var moved := 0.0
	_flip = not _flip
	for n in _heights.size():
		var i := _heights.size() - 1 - n if _flip else n
		var x := i % wide
		var z := i / wide
		if x < wide - 1:
			moved += _level(i, i + 1, step_x, limit_x, up.y)
		if z < deep - 1:
			moved += _level(i, i + wide, step_z, limit_z, up.y)
		var height := _heights[i]
		if height <= 0.0 or (x > 0 and x < wide - 1 and z > 0 and z < deep - 1):
			continue
		for edge in 4:
			if not [x == 0, x == wide - 1, z == 0, z == deep - 1][edge]:
				continue
			var lean: float = [step_x, -step_x, step_z, -step_z][edge] * 0.5
			var limit := (limit_x if edge < 2 else limit_z) * 0.5
			var excess := ((height - _rims[edge]) * up.y + lean - limit) / up.y
			if excess > 0.0 and height > _rims[edge] and falling < MOST_FALLING:
				var out := minf(minf(height - _rims[edge], excess * SLUMP * (2.0 if shaken else 1.0)), height)
				if height - out < 0.004:
					out = height
				_heights[i] -= out
				height -= out
				moved += out
				_run_out(out, i, edge)
	if moved > CREEP:
		_touch()


func _level(a: int, b: int, rise: float, limit: float, steep: float) -> float:
	var drop := (_heights[a] - _heights[b]) * steep - rise
	if absf(drop) <= limit:
		return 0.0
	var amount := (absf(drop) - limit) / steep * SLUMP
	var from := a if drop > 0.0 else b
	amount = minf(amount, _heights[from])
	_heights[from] -= amount
	_heights[b if drop > 0.0 else a] += amount
	return amount


func _process(_delta: float) -> void:
	_drawn += 1
	if _dirty and _drawn >= REDRAW_EVERY:
		_drawn = 0
		_dirty = false
		_draw()


## Height at a corner between columns.
func _corner(x: int, z: int) -> float:
	var total := 0.0
	for dz: int in [-1, 0]:
		for dx: int in [-1, 0]:
			total += _heights[clampi(x + dx, 0, _columns.x - 1) + clampi(z + dz, 0, _columns.y - 1) * _columns.x]
	total /= 4.0
	return total + _bumps[x + z * (_columns.x + 1)] * BUMP * clampf(total * 2.0, 0.0, 1.0)


func _draw() -> void:
	_mesh.clear_surfaces()
	var bare := highest() < BARE
	_lumps.visible = not bare
	if bare:
		return
	var across := _columns.x + 1
	var down := _columns.y + 1
	var tops := PackedFloat32Array()
	for z in down:
		for x in across:
			var height := _corner(x, z)
			# Thin dirt dips under the floor, so the heap ends in a ragged edge.
			tops.append(height if height > BARE else -0.05)
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	for z in down:
		for x in across:
			var i := x + z * across
			points.append(Vector3(_low.x + x * _cell.x, tops[i], _low.y + z * _cell.y))
			var left := tops[maxi(x - 1, 0) + z * across]
			var right := tops[mini(x + 1, across - 1) + z * across]
			var front := tops[x + maxi(z - 1, 0) * across]
			var back := tops[x + mini(z + 1, down - 1) * across]
			normals.append(Vector3((left - right) / (2.0 * _cell.x), 1.0, (front - back) / (2.0 * _cell.y)).normalized())
			colors.append(Color(0.35 + 0.3 * _bumps[i], 0, 0))
			if x < across - 1 and z < down - 1:
				indices.append_array([i, i + 1, i + across, i + 1, i + across + 1, i + across])
	# Sides, down to the floor.
	var rows := [[0, 1, across, Vector3.FORWARD], [(down - 1) * across, 1, across, Vector3.BACK], [0, across, down, Vector3.LEFT], [across - 1, across, down, Vector3.RIGHT]]
	for side in 4:
		var start := points.size()
		for n: int in rows[side][2]:
			var top := points[rows[side][0] + n * rows[side][1]]
			points.append_array([top, Vector3(top.x, -0.05, top.z)])
			normals.append_array([rows[side][3], rows[side][3]])
			colors.append_array([Color(0.4, 0, 0), Color(0.2, 0, 0)])
			if n > 0:
				var k := start + n * 2
				if side == 0 or side == 3:
					indices.append_array([k - 2, k - 1, k, k, k - 1, k + 1])
				else:
					indices.append_array([k - 2, k, k - 1, k, k + 1, k - 1])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_mesh.surface_set_material(0, _clods.material)
	for i in _lump_spots.size():
		_lumps.multimesh.set_instance_transform(i, _lump_at(i))


## Lumps lie half buried in the surface. Where there is hardly any dirt they are hidden.
func _lump_at(i: int) -> Transform3D:
	var lump := _lump_spots[i]
	var height := height_at(lump.origin.x, lump.origin.z)
	lump.origin.y = height
	return lump if height > 0.12 else Transform3D(Basis.from_scale(Vector3.ZERO), lump.origin)

class_name DirtTerrain
extends VoxelTerrain
## Diggable ground. One world unit is one voxel and stands for 0.5 m.

## Dirt was dug from or dumped on the ground within `radius` of `center`.
signal changed(center: Vector3, radius: float)
signal cut(area: AABB)

const LAYER := 1
const HALF := 96
const BOTTOM := -32
const HEIGHT := 64
const BEDROCK := -26.0
const MOUND_SLOPE := 0.5
const MOUND_EDGE := 1.3
const MOUND_DEPTH := 4.0
const THICKEST_LIP := 3
const THIN_FILM := 0.02

var tool: VoxelTool
var loose := LooseGround.new(self)
var dug_kind: int = Soil.Kind.DIRT
var _crumb_tasks: Array[int] = []
var _probe := SphereShape3D.new()
var _probe_query := PhysicsShapeQueryParameters3D.new()


func _init() -> void:
	generator = HillsGenerator.new(HALF)
	var transvoxel := VoxelMesherTransvoxel.new()
	transvoxel.transitions_enabled = false
	mesher = transvoxel
	bounds = AABB(Vector3(-HALF, BOTTOM, -HALF), Vector3(HALF * 2, HEIGHT, HALF * 2))
	max_view_distance = 160
	collision_layer = LAYER
	collision_mask = 0


func _ready() -> void:
	# A fixed viewer keeps the whole arena loaded with colliders, wherever the camera is.
	var viewer := VoxelViewer.new()
	viewer.view_distance = 160
	add_child(viewer)
	tool = get_voxel_tool()
	tool.channel = VoxelBuffer.CHANNEL_SDF
	_probe_query.shape = _probe
	_probe_query.collision_mask = LAYER


func _process(_delta: float) -> void:
	loose.refresh()


func is_ready() -> bool:
	return is_area_meshed(bounds) and not raycast_down(Vector3(0, 30, 0), 60.0).is_empty()


func contains(pos: Vector3, margin: float) -> bool:
	return bounds.grow(-margin).has_point(pos)


func is_solid(pos: Vector3) -> bool:
	return tool.get_voxel_f(Vector3i(pos.round())) < 0.0


## Removes a lumpy bowl of dirt.
func carve(center: Vector3, radius: float) -> void:
	tool.mode = VoxelTool.MODE_REMOVE
	tool.do_sphere(center, radius)
	for i in 6:
		var angle := (i + randf()) * TAU / 6.0
		var side := Vector3(cos(angle), randf_range(-0.35, 0.25), sin(angle))
		tool.do_sphere(center + side * radius * 0.72, radius * randf_range(0.3, 0.45))
	_remove_crumbs(center, ceili(radius) + 5)
	loose.clear(center, radius)
	changed.emit(center, radius * 1.15)
	cut.emit(AABB(center, Vector3.ZERO).grow(radius * 1.15))


## Removes the dirt inside a box and returns its volume. Nothing below the bedrock is cut.
func scoop(frame: Transform3D, half: Vector3) -> float:
	var area := (frame * AABB(-half, half * 2.0)).grow(1.0)
	var origin := Vector3i(area.position.floor())
	var size := Vector3i(area.size.ceil()) + Vector3i.ONE
	var buffer := VoxelBuffer.new()
	buffer.create(size.x, size.y, size.z)
	tool.copy(origin, buffer, 1 << VoxelBuffer.CHANNEL_SDF, false)
	var inverse := frame.affine_inverse()
	var volume := 0.0
	var mix := Soil.Mix.new()
	for z in size.z:
		for x in size.x:
			var column := 0.0
			for y in range(maxi(0, int(BEDROCK) - origin.y), size.y):
				var p := (inverse * Vector3(origin + Vector3i(x, y, z))).abs() - half
				var inside := -maxf(p.x, maxf(p.y, p.z))
				if inside < -1.0:
					continue
				var old := buffer.get_voxel_f(x, y, z, VoxelBuffer.CHANNEL_SDF)
				if inside > old:
					column += filled(old) - filled(inside)
					buffer.set_voxel_f(inside, x, y, z, VoxelBuffer.CHANNEL_SDF)
			loose.dig(origin.x + x, origin.z + z, column, mix)
			volume += column
	if volume > 0.0:
		dug_kind = mix.main()
		tool.paste(origin, buffer, 1 << VoxelBuffer.CHANNEL_SDF)
		changed.emit(frame.origin, half.x)
		cut.emit(frame * AABB(-half, half * 2.0))
	return volume


## Share of a voxel that is dirt.
static func filled(distance: float) -> float:
	return clampf(0.5 - distance, 0.0, 1.0)


## Clears slivers left hanging by digging.
func tidy(center: Vector3) -> void:
	_remove_crumbs(center, 9)


## Overlapping craters can leave slivers hanging in the air. Finds them on a worker thread.
func _remove_crumbs(center: Vector3, half: int) -> void:
	var origin := Vector3i(center.round()) - Vector3i.ONE * half
	var buffer := VoxelBuffer.new()
	buffer.create(half * 2, half * 2, half * 2)
	tool.copy(origin, buffer, 1 << VoxelBuffer.CHANNEL_SDF)
	_crumb_tasks = _crumb_tasks.filter(func(id: int) -> bool:
		if WorkerThreadPool.is_task_completed(id):
			WorkerThreadPool.wait_for_task_completion(id)
			return false
		return true)
	_crumb_tasks.append(WorkerThreadPool.add_task(func() -> void:
		_erase.call_deferred(_find_crumbs(buffer, half * 2), origin)))


func _erase(crumbs: Array[Vector3i], origin: Vector3i) -> void:
	tool.mode = VoxelTool.MODE_SET
	for p in crumbs:
		tool.set_voxel_f(origin + p, 1.0)
		loose.shift(origin.x + p.x, origin.z + p.z, -1.0)


func _exit_tree() -> void:
	for id in _crumb_tasks:
		WorkerThreadPool.wait_for_task_completion(id)
	_crumb_tasks.clear()


## Solid voxels not connected to the edge of the buffer.
static func _find_crumbs(buffer: VoxelBuffer, size: int) -> Array[Vector3i]:
	var solid := {}
	var stack: Array[Vector3i] = []
	for z in size:
		for x in size:
			for y in size:
				if buffer.get_voxel_f(x, y, z, VoxelBuffer.CHANNEL_SDF) <= 0.0:
					var p := Vector3i(x, y, z)
					if mini(x, mini(y, z)) == 0 or maxi(x, maxi(y, z)) == size - 1:
						stack.append(p)
					else:
						solid[p] = true
	while not stack.is_empty():
		var p: Vector3i = stack.pop_back()
		for d: Vector3i in [Vector3i.UP, Vector3i.DOWN, Vector3i.LEFT, Vector3i.RIGHT, Vector3i.FORWARD, Vector3i.BACK]:
			if solid.erase(p + d):
				stack.append(p + d)
	var crumbs: Array[Vector3i] = []
	crumbs.assign(solid.keys())
	return crumbs


static func mound_reach(radius: float, kind: int) -> float:
	return maxf(1.0, radius * pow(16.0 / (3.0 * MOUND_SLOPE * Soil.REPOSE[kind]), 1.0 / 3.0) * MOUND_EDGE)


func raise_mound(ground: Vector3, radius: float, volume: float, kind: int) -> float:
	var reach := mound_reach(radius, kind)
	var curve := MOUND_SLOPE * Soil.REPOSE[kind] * MOUND_EDGE / (2.0 * reach)
	var from := Vector3i((ground - Vector3(reach, MOUND_DEPTH, reach)).floor())
	var size := Vector3i((ground + Vector3(reach, MOUND_DEPTH, reach)).ceil()) - from + Vector3i.ONE
	var buffer := VoxelBuffer.new()
	buffer.create(size.x, size.y, size.z)
	tool.copy(from, buffer, 1 << VoxelBuffer.CHANNEL_SDF, false)
	var tops: Array[Vector3] = []
	for z in size.z:
		for x in size.x:
			if Vector2(from.x + x - ground.x, from.z + z - ground.z).length_squared() > reach * reach:
				continue
			var top := top_of_column(buffer, x, z, roundi(ground.y) - from.y + 1)
			if top > -INF:
				tops.append(Vector3(x, top, z))
	var lean := _lean_of(tops)
	lean *= clampf(1.0 - lean.length() / Soil.REPOSE[kind], 0.0, 1.0)
	var columns: Array[Vector3] = []
	for top in tops:
		var away := Vector2(from.x + top.x - ground.x, from.z + top.z - ground.z)
		columns.append(Vector3(top.y + away.length_squared() * curve - lean.dot(away), top.x, top.z))
	columns.sort()
	var level := _fill_level(columns, volume)
	var added := 0.0
	for column in columns:
		if column.x >= level:
			break
		var x := int(column.y)
		var z := int(column.z)
		var away := Vector2(from.x + x - ground.x, from.z + z - ground.z)
		var rise := _raise_column(buffer, x, z, column.x - away.length_squared() * curve + lean.dot(away), minf(level - column.x, 1.0))
		loose.shift(from.x + x, from.z + z, rise, kind)
		added += rise
	if added > 0.0:
		tool.paste(from, buffer, 1 << VoxelBuffer.CHANNEL_SDF)
	return added


static func _lean_of(tops: Array[Vector3]) -> Vector2:
	var middle := Vector3.ZERO
	for top in tops:
		middle += top / tops.size()
	var spread := Vector2.ZERO
	var climb := Vector2.ZERO
	for top in tops:
		var away := top - middle
		spread += Vector2(away.x * away.x, away.z * away.z)
		climb += Vector2(away.x, away.z) * away.y
	return climb / spread if spread.x > 0.0 and spread.y > 0.0 else Vector2.ZERO


static func _fill_level(columns: Array[Vector3], volume: float) -> float:
	var total := volume
	for i in columns.size():
		total += columns[i].x
		var level := total / (i + 1)
		if i == columns.size() - 1 or level <= columns[i + 1].x:
			return level
	return -INF


static func top_of_column(buffer: VoxelBuffer, x: int, z: int, start: int) -> float:
	var last := buffer.get_size().y - 1
	var y := clampi(start, 0, last)
	while y < last and buffer.get_voxel_f(x, y, z, VoxelBuffer.CHANNEL_SDF) < THIN_FILM:
		y += 1
	while y > 0 and buffer.get_voxel_f(x, y, z, VoxelBuffer.CHANNEL_SDF) >= THIN_FILM:
		y -= 1
	var below := buffer.get_voxel_f(x, y, z, VoxelBuffer.CHANNEL_SDF)
	if y == last or below >= THIN_FILM:
		return -INF
	return y + below / (below - buffer.get_voxel_f(x, y + 1, z, VoxelBuffer.CHANNEL_SDF))


static func _raise_column(buffer: VoxelBuffer, x: int, z: int, top: float, rise: float) -> float:
	var added := 0.0
	for y in range(mini(ceili(top) + 3, buffer.get_size().y - 1), maxi(floori(top) - 2, 1) - 1, -1):
		var old := buffer.get_voxel_f(x, y, z, VoxelBuffer.CHANNEL_SDF)
		var raised := lerpf(old, buffer.get_voxel_f(x, y - 1, z, VoxelBuffer.CHANNEL_SDF), rise)
		if raised < old:
			buffer.set_voxel_f(raised, x, y, z, VoxelBuffer.CHANNEL_SDF)
			added += filled(buffer.get_voxel_f(x, y, z, VoxelBuffer.CHANNEL_SDF)) - filled(old)
	return added


static func shift_column(buffer: VoxelBuffer, x: int, z: int, start: int, change: float) -> float:
	var top := top_of_column(buffer, x, z, start)
	var foot := _foot_of_lip(buffer, x, z, floori(top)) if top > -INF else 0
	if foot == 0:
		return 0.0
	var last := mini(ceili(top + maxf(change, 0.0)) + 3, buffer.get_size().y - 1)
	var height := foot - 0.5 + change
	var added := 0.0
	for y in range(foot, last + 1):
		height += filled(buffer.get_voxel_f(x, y, z, VoxelBuffer.CHANNEL_SDF))
	for y in range(maxi(mini(foot, floori(height) - 1), 0), last + 1):
		var distance := y - height
		var old := buffer.get_voxel_f(x, y, z, VoxelBuffer.CHANNEL_SDF)
		if distance > 0.5:
			distance = maxf(old, minf(distance, 1.0))
		elif distance < -0.5:
			distance = minf(old, maxf(distance, -1.0))
		buffer.set_voxel_f(distance, x, y, z, VoxelBuffer.CHANNEL_SDF)
		added += filled(buffer.get_voxel_f(x, y, z, VoxelBuffer.CHANNEL_SDF)) - filled(old)
	return added


static func _foot_of_lip(buffer: VoxelBuffer, x: int, z: int, top: int) -> int:
	var foot := maxi(top - THICKEST_LIP, 0)
	for y in range(top, foot - 1, -1):
		if buffer.get_voxel_f(x, y, z, VoxelBuffer.CHANNEL_SDF) < THIN_FILM:
			continue
		var ground := y
		while ground > 0 and buffer.get_voxel_f(x, ground, z, VoxelBuffer.CHANNEL_SDF) > -0.5:
			ground -= 1
		return ground
	return foot


## Signed distance blended between the eight voxels around a point. Negative is dirt.
func distance_at(pos: Vector3) -> float:
	var corner := Vector3i(pos.floor())
	var t := pos - Vector3(corner)
	var total := 0.0
	for i in 8:
		var bit := Vector3i(i & 1, (i >> 1) & 1, i >> 2)
		var near := Vector3(bit) * t + Vector3(Vector3i.ONE - bit) * (Vector3.ONE - t)
		total += tool.get_voxel_f(corner + bit) * near.x * near.y * near.z
	return total


## The surface right above a point inside the dirt. Points in the open are returned unchanged.
func surface_above(pos: Vector3) -> Vector3:
	while pos.y < BOTTOM + HEIGHT - 4:
		var distance := distance_at(pos)
		if distance >= -0.02:
			break
		pos.y += clampf(-distance, 0.05, 1.0)
	return pos


func raycast_down(from: Vector3, distance: float) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * distance, LAYER)
	return get_world_3d().direct_space_state.intersect_ray(query)


func touches(pos: Vector3, radius: float) -> bool:
	_probe.radius = radius
	_probe_query.transform.origin = pos
	return not get_world_3d().direct_space_state.intersect_shape(_probe_query, 1).is_empty()

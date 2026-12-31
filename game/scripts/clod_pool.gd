class_name ClodPool
extends Node3D
## Flying chunks of dirt. Each one becomes terrain again once it stops moving.
## Every pooled body has its own fixed size and shape, spread the way soil breaks up:
## many crumbs, fewer lumps, a handful of slabs.

## A slab hit the ground. `normal` points out of the ground.
signal struck(pos: Vector3, normal: Vector3, energy: float, velocity: Vector3)
signal dusted(pos: Vector3, velocity: Vector3, dirt: float, kind: int)
signal shattered(pos: Vector3, velocity: Vector3, kind: int)

enum Size { CRUMB, LUMP, SLAB }

const BIG: Array[Size] = [Size.SLAB, Size.LUMP]
const EVERY_SIZE: Array[Size] = [Size.SLAB, Size.LUMP, Size.CRUMB]

const LAYER := 2
const CRUMB_LAYER := 8
const MIN_RADIUS := 0.126
const MAX_RADIUS := 1.12
const LUMP_RADIUS := 0.28
const SLAB_RADIUS := 0.63
const DIRT_PER_CUBED_RADIUS := 1.4575
## Higher means more crumbs for each slab.
const FRAGMENTATION := 1.6
const STILL_SPEED := 0.6
const STILL_TIME := 0.35
const RUBBLE_TIME := Vector2(2.0, 5.0)
const PLENTY_OF_LUMPS := 0.6
const RUBBLE_AGE := 6.5
## Terrain colliders rebuild a few frames after carving; ignore the old ones until then.
const GRACE := 0.12
## Waking bodies is slow, so a blast launches over a few ticks instead of dropping a frame.
const LAUNCHES_PER_TICK := 80
const MAX_AGE := 12.0
## Still for this long without touching the ground: lying on the dozer. It merges into the ground below.
const PERCHED_TIME := 1.5
## A chunk that rolled off a heap cannot land in one again for this long. Longer than PERCHED_TIME,
## so a chunk caught on the edge merges instead of rolling on and off forever.
const ROLLED_OFF_TIME := 2.0
## A slab breaks when a hit changes its speed by more than this in one tick.
const BREAK_SPEED := 9.0
const LANDING_SPEED := 5.0
const LANDING_DUST := 0.5
const MERGING_DUST := 0.3
## Seconds of typical pushing a slab survives; lumps last LUMP_TOUGHNESS times longer.
const SLAB_STRENGTH := Vector2(1.0, 3.0)
const LUMP_TOUGHNESS := 2.5
const PUSHING_SPEED := 0.7
## Pushed dirt that grinds clods at full rate.
const GRINDING_LOAD := 15.0
## Clods stop crumbling when less than this share of the pool is free.
const CRUMBLE_RESERVE := 0.15
## Merges are applied in batches so neighbours share one terrain rebuild.
const BATCH_INTERVAL := 0.1
const BATCH_SIZE := 12
## Crumbs are smaller than a voxel, so those landing in the same cell form one mound.
const CELL := 2.0
const CELL_VOLUME := 0.25
const CELL_WAIT := 0.8
## Raising the limit builds bodies over several ticks instead of freezing the game.
const BUILDS_PER_TICK := 25
## Loose dirt is about 60% solid, so a pile looks as big as the hole it came from.
const PACKING := 1.6
## Weight of a ball holding 1 dirt. Each clod weighs this times its dirt and the fullness of its shape.
const DENSITY := 2.0
## Biggest clod that ground breaks into when it is cut or hit. Only blasts tear out slabs.
const EARTH_RADIUS := 0.56
## Share of crumbs in broken ground, by number.
const EARTH_CRUMBS := 0.3
const PICKS := 4
## Biggest chunk when ground is loaded or poured out.
const CHUNK_RADIUS := LUMP_RADIUS
const LOOSE_PER_TICK := 24
## Broken dirt still waiting to become clods. Past this no more ground breaks.
const MAX_LOOSE := 6.0
const MOUND_STEPS := 16
const TALLEST_MOUND_STEPS := 22
const TICKS_PER_MOUND_STEP := 2
const MOUND_FILLED := 0.95
const SINK_DEPTH := 1.4

class Clod:
	var index: int
	var body: RigidBody3D
	var mesh: MeshInstance3D
	var radius: float
	var size: Size
	var kind: int = Soil.Kind.DIRT
	var shown_kind: int = Soil.Kind.DIRT
	## Dirt carried, see `dirt_in`. Pieces of a broken slab share the slab's dirt.
	var dirt: float
	var age: float
	var still: float
	var rested: float
	var rest: float
	var rests_until: float
	var queued: bool
	var velocity: Vector3
	## Grinding in front of the blade. The clod crumbles when wear passes strength.
	var wear: float
	var strength: float
	## Age from which a heap may take it.
	var lands_from: float

## Dirt broken out of a box of ground, on its way to becoming clods.
class Loose:
	var dirt: float
	var frame: Transform3D
	var half: Vector3
	var velocity: Vector3
	var limit: float
	var kind: int

class Mound:
	var ground: Vector3
	var radius: float
	var kind: int
	var wanted: float
	var added := 0.0
	var steps := 0

	func is_grown() -> bool:
		return added >= wanted * MOUND_FILLED or steps >= TALLEST_MOUND_STEPS

	func area() -> AABB:
		return AABB(ground, Vector3.ZERO).grow(DirtTerrain.mound_reach(radius, kind))

class Heap:
	var clods: Array[Clod] = []
	var dirt := 0.0
	var age := 0.0

var capacity := 0
var terrain: DirtTerrain
var live: Array[Clod] = []
var launched := 0
var merged := 0
## Fell through the ground. Should stay 0.
var lost := 0
## Thrown over the edge of the arena.
var flung_out := 0
var split := 0
## Part of split: ground down by the dozer instead of broken by a landing.
var crumbled := 0
var mounds := 0
var dirt_launched := 0.0
var dirt_returned := 0.0
## Carried over the edge by clods that were flung out.
var dirt_flung_out := 0.0
## Taken away by a truck.
var collected := 0
var dirt_collected := 0.0
## Chunks lying on a heap in a vehicle.
var riding := 0
var material: Material
var _shapes: ClodShapes
var _loose: Array[Loose] = []
var _loose_dirt := 0.0
## Dirt that mounds have added to the ground beyond what their clods carried.
var _surplus := 0.0
var _physics_material := PhysicsMaterial.new()
## Every clod that exists, by index. Indices past the limit are deleted once idle.
var _all := {}
var _next_missing := 0
var _lumps := 0
var _free: Array[Array] = [[], [], []]
var _queue: Array[Clod] = []
## [clod, position, velocity, dirt] still to be launched.
var _pending: Array[Array] = []
var _heaps := {}
var _growing: Array[Mound] = []
var _ticks_to_mound_step := TICKS_PER_MOUND_STEP
var _batch_timer := 0.0
var _last_load := 0.0
var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")


func setup(ground: DirtTerrain, dirt_material: Material, limit: int) -> void:
	terrain = ground
	material = dirt_material
	terrain.cut.connect(_stop_mounds_in)
	capacity = limit
	_shapes = ClodShapes.new(material)
	_physics_material.friction = 0.95
	_physics_material.bounce = 0.05
	_build(limit)


## Changes how many clods may exist. Clods in use past a lower limit finish landing first.
func set_limit(limit: int) -> void:
	capacity = limit
	_next_missing = 0
	for list in _free:
		for i in range(list.size() - 1, -1, -1):
			if list[i].index >= capacity:
				_delete(list[i])
				list.remove_at(i)


## Creates up to `count` missing clods.
func _build(count: int) -> void:
	var built := 0
	while _next_missing < capacity and built < count:
		if not _all.has(_next_missing):
			var clod := _make_clod(_next_missing)
			_all[clod.index] = clod
			add_child(clod.body)
			_park(clod)
			_free[clod.size].append(clod)
			built += 1
		_next_missing += 1
	if built > 0:
		for list in _free:
			list.shuffle()


func _delete(clod: Clod) -> void:
	_all.erase(clod.index)
	_lumps -= int(clod.size == Size.LUMP)
	clod.body.queue_free()


## Radius below which a fraction u of all clods fall (power law).
static func _radius_at(u: float) -> float:
	var tail := pow(MIN_RADIUS / MAX_RADIUS, FRAGMENTATION)
	return MIN_RADIUS * pow(1.0 - u * (1.0 - tail), -1.0 / FRAGMENTATION)


static func dirt_in(radius: float) -> float:
	return DIRT_PER_CUBED_RADIUS * pow(radius, 3.0)


func _make_clod(index: int) -> Clod:
	# Golden ratio steps spread the sizes evenly, whatever the limit is.
	var radius := _radius_at(fposmod((index + 0.5) * 0.618034, 1.0))
	var shape := index % ClodShapes.COUNT
	var clod := Clod.new()
	clod.index = index
	clod.radius = radius
	clod.size = Size.CRUMB if radius < LUMP_RADIUS else (Size.LUMP if radius < SLAB_RADIUS else Size.SLAB)
	_lumps += int(clod.size == Size.LUMP)
	clod.mesh = MeshInstance3D.new()
	clod.mesh.mesh = _shapes.meshes[clod.size][shape]
	clod.mesh.scale = Vector3.ONE * radius
	clod.mesh.set_instance_shader_parameter("tint", randf_range(0.75, 1.2))
	var hull := ConvexPolygonShape3D.new()
	var points: PackedVector3Array = _shapes.hulls[0 if clod.size == Size.CRUMB else 1][shape]
	hull.points = points * Transform3D(Basis.from_scale(Vector3.ONE * radius), Vector3.ZERO)
	hull.margin = minf(0.04, radius * 0.1)
	var collider := CollisionShape3D.new()
	collider.shape = hull
	clod.body = RigidBody3D.new()
	clod.body.physics_material_override = _physics_material
	clod.body.mass = DENSITY * dirt_in(radius) * _shapes.volumes[clod.size][shape]
	clod.body.angular_damp = 3.0
	# Air slows small pieces much more than big ones.
	clod.body.linear_damp = clampf(0.063 / radius, 0.05, 0.5)
	# A sleeping clod would hang in the air when the one under it merges.
	clod.body.can_sleep = false
	clod.body.add_child(collider)
	clod.body.add_child(clod.mesh)
	return clod


func queue_size() -> int:
	return _queue.size()


func available(sizes := EVERY_SIZE) -> int:
	var count := 0
	for size in sizes:
		count += _free[size].size()
	return count


## True once every clod has turned back into terrain.
func is_settled() -> bool:
	return riding == 0 and _loose.is_empty() and _pending.is_empty() and live.is_empty() and _heaps.is_empty() and _growing.is_empty()


## Takes up to `count` idle clods in natural proportions, biggest first.
func take(count: int, sizes := EVERY_SIZE) -> Array[Clod]:
	var share := float(count) / maxi(1, available(sizes))
	var taken: Array[Clod] = []
	for size in sizes:
		for i in mini(ceili(_free[size].size() * share), count - taken.size()):
			taken.append(_free[size].pop_back())
	return taken


func give_back(clod: Clod) -> void:
	if clod.index >= capacity:
		_delete(clod)
	else:
		_free[clod.size].append(clod)


func launch_soon(clod: Clod, pos: Vector3, velocity: Vector3, dirt: float) -> void:
	dirt_launched += dirt
	_pending.append([clod, pos, velocity, dirt])


func launch(clod: Clod, pos: Vector3, velocity: Vector3, dirt := -1.0) -> void:
	clod.dirt = dirt if dirt > 0.0 else dirt_in(clod.radius)
	if dirt <= 0.0:
		dirt_launched += clod.dirt
	clod.age = 0.0
	clod.lands_from = 0.0
	clod.still = 0.0
	clod.rested = 0.0
	clod.rest = randf_range(RUBBLE_TIME.x, RUBBLE_TIME.y)
	clod.rests_until = RUBBLE_AGE
	clod.queued = false
	clod.velocity = velocity
	clod.wear = 0.0
	clod.strength = randf_range(SLAB_STRENGTH.x, SLAB_STRENGTH.y) * (1.0 if clod.size == Size.SLAB else LUMP_TOUGHNESS)
	if clod.shown_kind != clod.kind:
		clod.shown_kind = clod.kind
		clod.mesh.set_instance_shader_parameter("kind", float(clod.kind))
	clod.mesh.scale = Vector3.ONE * clod.radius
	clod.body.global_transform = Transform3D(Basis.from_euler(Vector3(randf(), randf(), randf()) * TAU), pos)
	clod.body.collision_layer = CRUMB_LAYER if clod.size == Size.CRUMB else LAYER
	clod.body.collision_mask = 0
	clod.body.freeze = false
	clod.body.linear_velocity = velocity
	clod.body.angular_velocity = Vector3(randfn(0, 1), randfn(0, 1), randfn(0, 1)) * minf(2.45 / clod.radius, 12.0)
	clod.body.show()
	clod.body.reset_physics_interpolation()
	live.append(clod)
	launched += 1


## Turns up to `dirt` into one loose clod. Returns the dirt used, 0 if none is free.
func spill(dirt: float, pos: Vector3, velocity: Vector3, kind := Soil.Kind.DIRT) -> float:
	var roll := randf()
	var first := Size.LUMP if roll < 0.7 else (Size.CRUMB if roll < 0.9 else Size.SLAB)
	for size: int in [first, Size.LUMP, Size.CRUMB, Size.SLAB]:
		if _free[size].is_empty():
			continue
		var clod: Clod = _free[size].back()
		var full := dirt_in(clod.radius) / PACKING
		# Leftovers too small for a big clod go into a crumb.
		if dirt < full and size != Size.CRUMB and not _free[Size.CRUMB].is_empty():
			continue
		_free[size].pop_back()
		var used := minf(full, dirt)
		dirt_launched += used
		clod.kind = kind
		launch(clod, pos + Vector3.UP * clod.radius, velocity, used)
		return used
	return 0.0


## Like spill, for ground that breaks: a random, smaller size, starting right at `pos`. With `away`
## the clod touches `pos` from that side instead of being centered on it.
func crumble_out(dirt: float, pos: Vector3, velocity: Vector3, away := Vector3.ZERO, limit := EARTH_RADIUS, kind: int = Soil.Kind.DIRT) -> float:
	limit = minf(limit, Soil.CHUNK_LIMIT[kind])
	var first := Size.CRUMB if limit <= LUMP_RADIUS or randf() < EARTH_CRUMBS else Size.LUMP
	var clod: Clod = null
	for size: int in [first, Size.LUMP, Size.CRUMB]:
		clod = _take_idle(size, limit, dirt)
		if clod != null:
			break
	if clod == null:
		return 0.0
	var used := minf(dirt_in(clod.radius) / PACKING, dirt)
	dirt_launched += used
	clod.kind = kind
	launch(clod, pos + away * clod.radius, velocity, used)
	dusted.emit(pos, velocity, used, kind)
	return used


## Like crumble_out, for a small chunk thrown so that it reaches `target` after `time` seconds.
func throw_chunk(dirt: float, from: Vector3, target: Vector3, time: float, kind: int) -> float:
	var used := crumble_out(dirt, from, Vector3.ZERO, Vector3.ZERO, CHUNK_RADIUS, kind)
	if used > 0.0:
		var clod: Clod = live.back()
		# Flight with air drag, solved for the starting speed.
		var drag := clod.body.linear_damp
		var fall := Vector3.DOWN * _gravity / drag
		clod.velocity = (target - from - fall * time) * drag / (1.0 - exp(-drag * time)) + fall
		clod.body.linear_velocity = clod.velocity
	return used


## An idle clod of this size below a radius, or null: the biggest of a few crumbs, or a random lump that `dirt` fills.
func _take_idle(size: Size, limit: float, dirt: float) -> Clod:
	var list := _free[size]
	var best := -1
	for attempt in mini(PICKS, list.size()):
		var i := randi() % list.size()
		var clod: Clod = list[i]
		if clod.radius > limit or (size != Size.CRUMB and dirt < dirt_in(clod.radius) / PACKING):
			continue
		if best < 0 or clod.radius > list[best].radius:
			best = i
		if size != Size.CRUMB:
			break
	if best < 0:
		return null
	var taken: Clod = list[best]
	list[best] = list[-1]
	list.pop_back()
	return taken


func can_loosen() -> bool:
	return _loose_dirt < MAX_LOOSE


## Turns dirt broken out of a box into clods that start where the ground was.
func loosen(dirt: float, frame: Transform3D, half: Vector3, velocity: Vector3, limit := EARTH_RADIUS, kind: int = Soil.Kind.DIRT) -> void:
	if dirt <= 0.0:
		return
	var entry := Loose.new()
	entry.dirt = dirt
	entry.frame = frame
	entry.half = half
	entry.velocity = velocity
	entry.limit = limit
	entry.kind = kind
	_loose.append(entry)
	_loose_dirt += dirt


func _release_loose() -> void:
	for i in LOOSE_PER_TICK:
		if _loose.is_empty():
			_loose_dirt = 0.0
			return
		var entry: Loose = _loose[0]
		var spot := entry.frame * (entry.half * Vector3(randf_range(-0.7, 0.7), randf_range(-0.7, 0.7), randf_range(-0.7, 0.7)))
		var used := crumble_out(entry.dirt, terrain.surface_above(spot), entry.velocity * randf_range(0.6, 1.3), Vector3.ZERO, entry.limit, entry.kind)
		if used <= 0.0:
			return
		entry.dirt -= used
		_loose_dirt -= used
		if entry.dirt < 0.0001:
			_loose.pop_front()


## Dirt inside a box, given in the space of `frame`. Pushed dirt is kept from merging and wears
## down: faster in a heavy pile or at speed. At most one clod crumbles per call.
func carried(frame: Transform3D, box: AABB, speed: float, delta: float) -> float:
	var pushing := speed > PUSHING_SPEED
	var grind := (0.4 + 0.6 * _last_load / GRINDING_LOAD) * clampf(speed / 3.0, 0.5, 2.0) * delta
	var worn: Clod = null
	var inverse := frame.affine_inverse()
	var total := 0.0
	for clod in live:
		if not clod.queued and box.has_point(inverse * clod.body.global_position):
			total += clod.dirt
			if pushing:
				clod.still = 0.0
				clod.age = minf(clod.age, 3.0)
				if clod.size != Size.CRUMB:
					clod.wear += grind
					if clod.wear > clod.strength:
						worn = clod
	_last_load = total
	if worn != null and available() > capacity * CRUMBLE_RESERVE and _break(worn, worn.body.linear_velocity, 1.0):
		live.erase(worn)
		crumbled += 1
	return total


## Loose clods inside a box, given in the space of `frame`.
func inside(frame: Transform3D, box: AABB) -> Array[Clod]:
	var inverse := frame.affine_inverse()
	var center := frame * box.get_center()
	var reach := box.size.length_squared() / 4.0
	var found: Array[Clod] = []
	for clod in live:
		var pos := clod.body.global_position
		if pos.distance_squared_to(center) < reach and not clod.queued and clod.age > clod.lands_from and box.has_point(inverse * pos):
			found.append(clod)
	return found


## Takes a loose clod out of the simulation. Whoever picks it up moves it, and later calls
## `put_down` or `absorb`.
func pick_up(clod: Clod) -> void:
	live.erase(clod)
	_disable(clod)
	collected += 1
	dirt_collected += clod.dirt
	riding += 1


func put_down(clod: Clod, pos: Vector3, velocity: Vector3, rolled_off: bool) -> void:
	riding -= 1
	dirt_launched += clod.dirt
	launch(clod, pos, velocity, clod.dirt)
	if rolled_off:
		clod.lands_from = ROLLED_OFF_TIME


## The clod became part of a heap.
func absorb(clod: Clod) -> void:
	riding -= 1
	_release(clod)


## A small chunk's shape, to scatter over heaps.
func chunk_mesh() -> Mesh:
	return _shapes.meshes[0][0]


## Pushes clods that are already in the air or not yet merged.
func shove(center: Vector3, radius: float, speed: float) -> void:
	for clod in live:
		var offset := clod.body.global_position - center
		if offset.length() < radius and not clod.queued:
			clod.velocity = clod.body.linear_velocity + (offset.normalized() + Vector3.UP * 0.5) * speed * (1.0 - offset.length() / radius)
			clod.body.linear_velocity = clod.velocity
			clod.still = 0.0


func _physics_process(delta: float) -> void:
	_build(BUILDS_PER_TICK)
	_release_loose()
	for i in mini(maxi(LAUNCHES_PER_TICK, _pending.size() / 6), _pending.size()):
		var next: Array = _pending.pop_back()
		launch(next[0], next[1], next[2], next[3])
	for i in range(live.size() - 1, -1, -1):
		var clod := live[i]
		if clod.queued:
			continue
		var body := clod.body
		var was_loose := clod.age < GRACE
		clod.age += delta
		if clod.age < GRACE:
			continue
		if was_loose:
			# Crumbs hit the ground and big pieces, not each other.
			body.collision_mask = LAYER | DirtTerrain.LAYER
		var pos := body.global_position
		if not terrain.contains(pos, 3.0):
			# Left the arena. Flying high is fine, anything else is gone.
			if pos.y < DirtTerrain.BOTTOM + 3.0 or not terrain.contains(Vector3(pos.x, 0, pos.z), 3.0):
				if pos.y < DirtTerrain.BOTTOM + 3.0:
					lost += 1
					print("clod lost at ", pos, " radius ", clod.radius, " age ", clod.age, " speed ", body.linear_velocity)
				else:
					flung_out += 1
					dirt_flung_out += clod.dirt
				live.remove_at(i)
				_release(clod)
			continue
		var velocity := body.linear_velocity
		if clod.size != Size.CRUMB and not was_loose:
			var jolt := (velocity - clod.velocity + Vector3.DOWN * _gravity * -delta).length()
			var breaks := clod.size == Size.SLAB and jolt > BREAK_SPEED
			if jolt > LANDING_SPEED:
				dusted.emit(pos + Vector3.DOWN * clod.radius, Vector3.UP, clod.dirt * LANDING_DUST, clod.kind)
			if breaks and _touches_ground(clod):
				struck.emit(pos + Vector3.DOWN * clod.radius, Vector3.UP, 0.5 * body.mass * jolt * jolt, clod.velocity)
			if breaks and _break(clod, velocity):
				live.remove_at(i)
				continue
		clod.velocity = velocity
		# Slow rollers count as still after a while, so nothing creeps downhill for ages.
		var limit := STILL_SPEED * maxf(1.0, clod.age - 3.0)
		if velocity.length() < limit:
			clod.still += delta
			clod.rested += delta
		else:
			clod.still = 0.0
		var buried := clod.age > GRACE * 2.0 and terrain.is_solid(pos) and terrain.distance_at(pos) < 0.0
		if buried or clod.age > MAX_AGE or _is_done_resting(clod):
			clod.queued = true
			if buried or clod.size == Size.CRUMB:
				_disable(clod)
			if clod.size == Size.CRUMB:
				live.remove_at(i)
				_add_to_heap(clod, pos)
			else:
				_queue.append(clod)
	for heap: Heap in _heaps.values():
		heap.age += delta
	_grow_mounds()
	_batch_timer += delta
	if _batch_timer >= BATCH_INTERVAL:
		_batch_timer = 0.0
		_merge_batch()


func _is_done_resting(clod: Clod) -> bool:
	if clod.still <= STILL_TIME:
		return false
	var rest := 0.0
	if clod.size != Size.CRUMB and clod.lands_from == 0.0 and clod.age < clod.rests_until:
		rest = clod.rest * clampf(_free[Size.LUMP].size() / (_lumps * PLENTY_OF_LUMPS), 0.0, 1.0)
	return clod.still > rest + PERCHED_TIME or (clod.rested > rest and _touches_ground(clod))


## Clods resting on other clods wait, so no dirt is left hanging in the air.
func _touches_ground(clod: Clod) -> bool:
	return terrain.touches(clod.body.global_position, clod.radius + 0.3)


## Splits a clod into smaller pieces that carry its dirt. False when the pool has none spare.
func _break(clod: Clod, velocity: Vector3, kick := 4.0) -> bool:
	var pieces: Array[Clod] = []
	var weight := 0.0
	var is_slab := clod.size == Size.SLAB
	var lumps := 3 if is_slab else 1
	var crumbs := 0 if is_slab else 4
	for i in lumps + crumbs:
		var piece := _take_smaller(Size.LUMP if i < lumps else Size.CRUMB, clod.radius * 0.8)
		if piece != null:
			pieces.append(piece)
			weight += pow(piece.radius, 3.0)
	if pieces.size() < (2 if is_slab else 3):
		for piece in pieces:
			give_back(piece)
		return false
	var pos := clod.body.global_position
	for piece in pieces:
		var side := Vector3(randfn(0, 1), absf(randfn(0, 1)), randfn(0, 1)).normalized()
		piece.kind = clod.kind
		launch(piece, pos + side * clod.radius * 0.5, velocity + side * kick * randf_range(0.5, 1.5),
			clod.dirt * pow(piece.radius, 3.0) / weight)
		piece.rests_until = clod.rests_until - clod.age
	if is_slab:
		shattered.emit(pos, velocity, clod.kind)
	split += 1
	_release(clod)
	return true


## An idle clod of this size below a radius, or null. Looks at a few only, to stay quick.
func _take_smaller(size: Size, limit: float) -> Clod:
	var list := _free[size]
	for i in range(list.size() - 1, maxi(-1, list.size() - 9), -1):
		if list[i].radius < limit:
			return list.pop_at(i)
	return null


func _add_to_heap(clod: Clod, pos: Vector3) -> void:
	var at := Vector3i((pos / CELL).floor())
	var cell := Vector4i(at.x, at.y, at.z, clod.kind)
	if not _heaps.has(cell):
		_heaps[cell] = Heap.new()
	var heap: Heap = _heaps[cell]
	heap.clods.append(clod)
	heap.dirt += clod.dirt


func _merge_batch() -> void:
	var budget := BATCH_SIZE
	while budget > 0 and not _queue.is_empty():
		var clod: Clod = _queue.pop_front()
		live.erase(clod)
		_disable(clod)
		_deposit(clod.body.global_position, clod.dirt, clod.kind)
		_sink(clod)
		budget -= 1
	for cell: Vector4i in _heaps.keys():
		if budget <= 0:
			break
		var heap: Heap = _heaps[cell]
		if heap.dirt < CELL_VOLUME and heap.age < CELL_WAIT:
			continue
		var center := Vector3.ZERO
		for clod in heap.clods:
			center += clod.body.global_position * clod.dirt / heap.dirt
			_sink(clod)
		_deposit(center, heap.dirt, cell.w)
		_heaps.erase(cell)
		budget -= 1


func _deposit(pos: Vector3, dirt: float, kind: int) -> void:
	mounds += 1
	dirt_returned += dirt
	# What earlier mounds added too much is taken off this one, and the other way round.
	var wanted := minf(dirt - _surplus, dirt * 2.0)
	if wanted < dirt * 0.1:
		_surplus -= dirt
		return
	var radius := pow(wanted, 1.0 / 3.0)
	var surface := terrain.surface_above(pos)
	var normal := Vector3.UP
	if surface == pos:
		# Without a hit it is just under the ground's collider, which lags behind the voxels.
		var hit := terrain.raycast_down(pos + Vector3.UP * 0.2, 100.0)
		if not hit.is_empty():
			surface = hit.position
			normal = hit.normal
	dusted.emit(surface, normal, dirt * MERGING_DUST, kind)
	_surplus += wanted - dirt
	var mound := Mound.new()
	mound.ground = surface
	mound.radius = radius
	mound.kind = kind
	mound.wanted = wanted
	_growing.append(mound)


func _grow_mounds() -> void:
	_ticks_to_mound_step -= 1
	if _ticks_to_mound_step > 0:
		return
	_ticks_to_mound_step = TICKS_PER_MOUND_STEP
	for i in range(_growing.size() - 1, -1, -1):
		var mound := _growing[i]
		mound.steps += 1
		var share := minf(float(mound.steps) / MOUND_STEPS, 1.0)
		var due := mound.wanted * share * share - mound.added
		if due > 0.0:
			mound.added += terrain.raise_mound(mound.ground, mound.radius, due * Vehicle.VOLUME_PER_DIRT, mound.kind) / Vehicle.VOLUME_PER_DIRT
		if mound.is_grown():
			_finish_mound(i)


func _finish_mound(index: int) -> void:
	var mound: Mound = _growing.pop_at(index)
	_surplus += mound.added - mound.wanted
	terrain.changed.emit(mound.ground, DirtTerrain.mound_reach(mound.radius, mound.kind))


func _stop_mounds_in(area: AABB) -> void:
	for i in range(_growing.size() - 1, -1, -1):
		if _growing[i].area().intersects(area):
			_finish_mound(i)


func _sink(clod: Clod) -> void:
	merged += 1
	var tween := create_tween().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
	if _rests_on_ground(clod):
		var seconds := float(MOUND_STEPS * TICKS_PER_MOUND_STEP) / Engine.physics_ticks_per_second
		var buried := clod.body.global_position.y - clod.radius * SINK_DEPTH
		tween.tween_property(clod.body, "global_position:y", buried, seconds)
		tween.parallel().tween_method(_melt.bind(clod), 0.0, 1.0, seconds)
	else:
		tween.tween_property(clod.mesh, "scale", Vector3.ONE * clod.radius * 0.05, 0.25)
	tween.tween_callback(_release.bind(clod))


func _melt(amount: float, clod: Clod) -> void:
	clod.mesh.set_instance_shader_parameter("melt", amount)


func _rests_on_ground(clod: Clod) -> bool:
	return terrain.distance_at(clod.body.global_position) < clod.radius + 0.5


func _release(clod: Clod) -> void:
	_melt(0.0, clod)
	clod.kind = Soil.Kind.DIRT
	_park(clod)
	give_back(clod)


func _park(clod: Clod) -> void:
	_disable(clod)
	clod.body.hide()


func _disable(clod: Clod) -> void:
	clod.body.freeze = true
	clod.body.collision_layer = 0
	clod.body.collision_mask = 0

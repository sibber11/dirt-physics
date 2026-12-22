class_name Trees
extends Node3D
## Low poly trees. A standing tree is one instance in a MultiMesh and a static trunk. Blasts, the
## dozer and digging under it turn it into a loose log, which sinks away after a while.
## This node must stay at the origin.

## Solid trunks. Apart from the ground's layer, so rays at the ground pass through trees.
const LAYER := 16
const COUNT := 80
const SEED := 12
const SCALE := Vector2(0.78, 1.24)
const SPACING := 4.5
## Trees per clump, and how far they scatter around its middle.
const CLUMP := 6
const SPREAD := 6.0
## Every this many clumps, one goes on the plateau.
const PLATEAU_EVERY := 4
const MAX_SLOPE := 0.6
const CLIFF_GAP := 3.0
## Sizes of a tree of scale 1.
const HEIGHT := 9.5
const TRUNK_RADIUS := 0.42
const CROWN_FROM := 2.0
const BALANCE := 3.8
const LOG_MASS := 12.0
## Digging deeper than this under the trunk makes it fall.
const ROOTS := 1.0
## Reach of a blast, in blast radii.
const BLAST_REACH := 2.0
const RAM_SPEED := 1.5
## Seconds the dozer's way is looked ahead, so a rammed tree gives way before it is touched.
const LOOK_AHEAD := 0.06
const RAM_GAP := 0.15
## Outlines of the dozer seen from above: tracks, then blade.
const DOZER_PARTS: Array[Rect2] = [Rect2(-2.9, -3.95, 5.8, 7.9), Rect2(-3.8, -6.7, 7.6, 1.6)]
const DOZER_RANGE := 9.0
## A falling tree ignores the dozer until it lies down, or the blade would trip it backwards.
const FALL_TIME := 1.6
const LYING := 0.35
const LIFETIME := 20.0
const SINK_TIME := 1.5
## Squeezed logs would shoot away otherwise.
const MAX_LOG_SPEED := 18.0

const BARK := Color(0.33, 0.21, 0.12)
const PALE_BARK := Color(0.5, 0.42, 0.33)
const ROOT := Color(0.2, 0.12, 0.07)

class Trunk:
	var kind: int
	## Place in the MultiMesh of its kind.
	var instance: int
	var base: Vector3
	var turn: float
	var size: float
	var body: StaticBody3D

class Log:
	var body: RigidBody3D
	var mesh: MeshInstance3D
	var age := 0.0
	var landed := false

var _terrain: DirtTerrain
var _dozer: Dozer
var _standing: Array[Trunk] = []
var _logs: Array[Log] = []
var _meshes: Array[ArrayMesh] = []
var _forests: Array[MultiMesh] = []
## Collision points of each kind's crown.
var _crowns: Array[PackedVector3Array] = []
var _poly := LowPoly.new()
var _slippery := PhysicsMaterial.new()
var _rough := PhysicsMaterial.new()


func setup(terrain: DirtTerrain, dozer: Dozer) -> void:
	_terrain = terrain
	_dozer = dozer
	_slippery.friction = 0.0
	_rough.friction = 0.9
	_poly.material.roughness = 1.0
	_meshes = [
		_poly.build(_pine.bind(1.0, Color(0.1, 0.27, 0.15))),
		_poly.build(_pine.bind(0.8, Color(0.16, 0.34, 0.16))),
		_poly.build(_round.bind(1.0, BARK, Color(0.24, 0.42, 0.13))),
		_poly.build(_round.bind(0.8, PALE_BARK, Color(0.42, 0.5, 0.14)))]
	for mesh in _meshes:
		_crowns.append(_crown_points(mesh))
	_plant()
	_terrain.changed.connect(_on_ground_changed)


func standing() -> int:
	return _standing.size()


## Where the standing trees meet the ground.
func positions() -> Array[Vector3]:
	var list: Array[Vector3] = []
	for tree in _standing:
		list.append(tree.base)
	return list


## Fells the trees around a blast and throws logs that are already down.
func hit_by_blast(pos: Vector3, radius: float) -> void:
	var reach := radius * BLAST_REACH
	for entry in _logs:
		var offset := entry.body.to_global(entry.body.center_of_mass) - pos
		if offset.length() < reach:
			entry.body.linear_velocity += (offset.normalized() + Vector3.UP * 0.6) * 9.0 * (1.0 - offset.length() / reach)
	for i in range(_standing.size() - 1, -1, -1):
		var tree := _standing[i]
		# Nearest point of the trunk, so a blast at the foot of the cliff spares the trees on top.
		var near := Vector3(tree.base.x, clampf(pos.y, tree.base.y, tree.base.y + HEIGHT * tree.size * 0.5), tree.base.z)
		var strength := 1.0 - near.distance_to(pos) / reach
		if strength > 0.0:
			var away := _away(tree, pos)
			_topple(i, away, (away * 7.0 + Vector3.UP * 5.0) * strength, 0.8 + 1.2 * strength)


func _physics_process(delta: float) -> void:
	_check_dozer()
	for i in range(_logs.size() - 1, -1, -1):
		var entry := _logs[i]
		var body := entry.body
		entry.age += delta
		body.linear_velocity = body.linear_velocity.limit_length(MAX_LOG_SPEED)
		if not entry.landed and (body.basis.y.y < LYING or entry.age > FALL_TIME):
			entry.landed = true
			body.physics_material_override = _rough
			# Like clods: the dozer pushes logs but does not feel them.
			body.collision_layer = ClodPool.LAYER
			body.collision_mask = DirtTerrain.LAYER | ClodPool.LAYER
		if body.position.y < DirtTerrain.BOTTOM:
			_logs.remove_at(i)
			body.queue_free()
		elif entry.age > LIFETIME:
			_logs.remove_at(i)
			_sink(entry)


## Fells trees the dozer is about to hit. A slower dozer is stopped by the solid trunk instead.
func _check_dozer() -> void:
	if _dozer.freeze:
		return
	var frame := _dozer.global_transform
	var center := frame * _dozer.center_of_mass
	for i in range(_standing.size() - 1, -1, -1):
		var tree := _standing[i]
		var top := tree.base.y + HEIGHT * tree.size * 0.7
		if absf(tree.base.x - center.x) > DOZER_RANGE or absf(tree.base.z - center.z) > DOZER_RANGE \
				or center.y > top or center.y < tree.base.y - 3.0:
			continue
		var point := Vector3(tree.base.x, clampf(center.y, tree.base.y, top), tree.base.z)
		# Speed of the dozer at the trunk, so turning on the spot counts too.
		var velocity := _dozer.linear_velocity + _dozer.angular_velocity.cross(point - center)
		var here := frame.affine_inverse() * point
		var soon := frame.affine_inverse() * (point - velocity * LOOK_AHEAD)
		for part in DOZER_PARTS:
			var gap := _gap(part, here)
			var next := _gap(part, soon)
			if next < TRUNK_RADIUS * tree.size + RAM_GAP and gap - next > RAM_SPEED * LOOK_AHEAD:
				velocity.y = 0.0
				# Moves along just ahead of the blade while it falls.
				_topple(i, velocity.normalized(), velocity * 1.15, 1.0)
				break


## Distance from a point to a rectangle seen from above, negative inside.
static func _gap(part: Rect2, point: Vector3) -> float:
	var d := (Vector2(point.x, point.z) - part.get_center()).abs() - part.size / 2.0
	return d.max(Vector2.ZERO).length() + minf(maxf(d.x, d.y), 0.0)


## Fires for every scoop and every clod that lands, so almost all calls must end at the distance.
func _on_ground_changed(center: Vector3, radius: float) -> void:
	var reach := radius + 1.0
	for i in range(_standing.size() - 1, -1, -1):
		var base := _standing[i].base
		if absf(base.x - center.x) > reach or absf(base.z - center.z) > reach:
			continue
		# Voxels, because the collider is rebuilt a few frames later.
		if _terrain.distance_at(base + Vector3.DOWN * ROOTS) > 0.0:
			_topple(i, _away(_standing[i], center), Vector3.ZERO, 0.8)


static func _away(tree: Trunk, from: Vector3) -> Vector3:
	var offset := Vector3(tree.base.x - from.x, 0, tree.base.z - from.z)
	return offset.normalized() if offset.length() > 0.1 else Vector3.RIGHT.rotated(Vector3.UP, tree.turn)


## Swaps a standing tree for a log that tips over towards `away`, its foot moving at `velocity`.
func _topple(index: int, away: Vector3, velocity: Vector3, spin: float) -> void:
	var tree := _standing[index]
	_standing.remove_at(index)
	_forests[tree.kind].set_instance_transform(tree.instance, Transform3D(Basis.from_scale(Vector3.ZERO), tree.base))
	tree.body.queue_free()
	# Freeing waits for the end of the frame; the dozer must not touch the trunk until then.
	tree.body.collision_layer = 0

	var entry := Log.new()
	entry.mesh = MeshInstance3D.new()
	entry.mesh.mesh = _meshes[tree.kind]
	entry.mesh.scale = Vector3.ONE * tree.size
	var crown := ConvexPolygonShape3D.new()
	crown.points = _crowns[tree.kind] * Transform3D(Basis.from_scale(Vector3.ONE * tree.size), Vector3.ZERO)
	var body := RigidBody3D.new()
	entry.body = body
	body.mass = LOG_MASS * pow(tree.size, 3.0)
	body.center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	body.center_of_mass = Vector3.UP * BALANCE * tree.size
	body.angular_damp = 0.6
	# A sleeping log would hang in the air when the ground under it is dug away.
	body.can_sleep = false
	body.physics_material_override = _slippery
	body.collision_layer = 0
	body.collision_mask = DirtTerrain.LAYER
	body.add_child(_trunk_collider(tree.size))
	var collider := CollisionShape3D.new()
	collider.shape = crown
	body.add_child(collider)
	body.add_child(entry.mesh)
	body.transform = Transform3D(Basis(Vector3.UP, tree.turn), tree.base)
	body.angular_velocity = Vector3.UP.cross(away) * spin
	body.linear_velocity = velocity + body.angular_velocity.cross(body.center_of_mass)
	add_child(body)
	_logs.append(entry)


## Lets a log shrink into the ground.
func _sink(entry: Log) -> void:
	entry.body.freeze = true
	entry.body.collision_layer = 0
	entry.body.collision_mask = 0
	var tween := entry.body.create_tween().set_parallel()
	tween.tween_property(entry.mesh, "scale", entry.mesh.scale * 0.05, SINK_TIME)
	tween.tween_property(entry.mesh, "global_position", entry.body.global_position + Vector3.DOWN * 1.5, SINK_TIME)
	tween.chain().tween_callback(entry.body.queue_free)


static func _trunk_collider(size: float) -> CollisionShape3D:
	var shape := CylinderShape3D.new()
	shape.radius = TRUNK_RADIUS * size
	# Starts a little above the ground, so a falling tree is not stuck in it.
	shape.height = HEIGHT * size * 0.7
	var collider := CollisionShape3D.new()
	collider.shape = shape
	collider.position.y = shape.height / 2.0 + 0.3
	return collider


## The foliage, thinned because branches give way when a tree lies on them.
static func _crown_points(mesh: ArrayMesh) -> PackedVector3Array:
	var points := {}
	for p in mesh.get_faces():
		if p.y > CROWN_FROM:
			points[Vector3(p.x * 0.7, p.y, p.z * 0.7)] = true
	return PackedVector3Array(points.keys())


func _plant() -> void:
	# Its own generator, so planting leaves the global random numbers alone.
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	var spots := _find_spots(rng)
	var transforms: Array[Array] = [[], [], [], []]
	for spot in spots:
		var tree := Trunk.new()
		tree.kind = rng.randi_range(0, _meshes.size() - 1)
		tree.instance = transforms[tree.kind].size()
		tree.base = Vector3(spot.x, WorldMap.height_at(spot.x, spot.y), spot.y)
		tree.turn = rng.randf() * TAU
		tree.size = rng.randf_range(SCALE.x, SCALE.y)
		tree.body = StaticBody3D.new()
		tree.body.collision_layer = LAYER
		tree.body.collision_mask = 0
		tree.body.position = tree.base
		tree.body.add_child(_trunk_collider(tree.size))
		add_child(tree.body)
		_standing.append(tree)
		transforms[tree.kind].append(Transform3D(Basis(Vector3.UP, tree.turn).scaled(Vector3.ONE * tree.size), tree.base))
	for kind in _meshes.size():
		var forest := MultiMesh.new()
		forest.transform_format = MultiMesh.TRANSFORM_3D
		forest.mesh = _meshes[kind]
		forest.instance_count = transforms[kind].size()
		for i in forest.instance_count:
			forest.set_instance_transform(i, transforms[kind][i])
		_forests.append(forest)
		var instance := MultiMeshInstance3D.new()
		instance.multimesh = forest
		instance.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		add_child(instance)


## Clumps of spots, as (x, z).
func _find_spots(rng: RandomNumberGenerator) -> Array[Vector2]:
	var spots: Array[Vector2] = []
	var edge := DirtTerrain.HALF - 6.0
	var clumps := 0
	# The limit only matters if the map changes and leaves no room.
	for attempt in 2000:
		var high := clumps % PLATEAU_EVERY == 0
		var middle := Vector2(rng.randf_range(-edge, edge), rng.randf_range(-edge, -80.0) if high else rng.randf_range(-50.0, edge))
		if not can_grow(middle.x, middle.y):
			continue
		clumps += 1
		var size := rng.randi_range(CLUMP - 3, CLUMP + 3)
		for i in size * 3:
			var spot := middle + Vector2(rng.randfn(), rng.randfn()) * SPREAD
			if size > 0 and can_grow(spot.x, spot.y) and spots.all(func(other: Vector2) -> bool: return other.distance_to(spot) >= SPACING):
				spots.append(spot)
				size -= 1
				if spots.size() == COUNT:
					return spots
	return spots


## Whether a tree may stand here: dry, fairly flat ground, away from where people dig and drive.
static func can_grow(x: float, z: float) -> bool:
	var edge := DirtTerrain.HALF - 6.0
	if absf(x) > edge or absf(z) > edge:
		return false
	# The dig site, the start of the dozer and the strip to the eastern edge stay open.
	if (absf(x) < 34.0 and absf(z) < 50.0) or Vector2(x - 18.0, z - 16.0).length() < 14.0 or (x > 70.0 and absf(z) < 8.0):
		return false
	var bank := WorldMap.FORD_BANK_HALF + 3.0 if WorldMap.ford_at(x, z) > 0.0 else WorldMap.BANK_HALF + 1.5
	if WorldMap.channel_distance(x, z) < bank or WorldMap.on_ramp(x, z) or WorldMap.slope_at(x, z) > MAX_SLOPE:
		return false
	if z < WorldMap.CLIFF_Z + 8.0:
		for i in 8:
			var side := Vector2.from_angle(i * TAU / 8.0) * CLIFF_GAP
			if WorldMap.slope_at(x + side.x, z + side.y) > MAX_SLOPE:
				return false
	return true


## Three stacked cones. `width` makes it slimmer.
func _pine(width: float, color: Color) -> void:
	_trunk(BARK, 2.5)
	for i in 3:
		var low := 1.8 + i * 2.1
		var tier := PackedVector2Array([Vector2((2.4 - i * 0.55) * width, low), Vector2(0.0, low + 3.5)])
		_poly.lathe(Vector3.ZERO, tier, 7, color.lightened(i * 0.07), true, i * 0.5)


## A big ball of leaves with two smaller ones on its sides.
func _round(width: float, bark: Color, color: Color) -> void:
	_trunk(bark, 4.0)
	_ball(Vector3(0, 6.3, 0), Vector2(2.6 * width, 3.2), color)
	_ball(Vector3(1.7 * width, 4.9, 0.6), Vector2(1.5 * width, 1.4), color.darkened(0.12))
	_ball(Vector3(-1.4 * width, 5.6, -1.2), Vector2(1.6 * width, 1.6), color.lightened(0.06))


func _ball(center: Vector3, radii: Vector2, color: Color) -> void:
	var profile := PackedVector2Array()
	for p: Vector2 in [Vector2(0.5, -0.85), Vector2(1.0, -0.2), Vector2(0.85, 0.5), Vector2(0.35, 1.0)]:
		profile.append(p * radii)
	_poly.lathe(center, profile, 7, color, true, center.x)


## Reaches below the ground, so no gap shows on a slope.
func _trunk(bark: Color, top: float) -> void:
	_poly.lathe(Vector3.DOWN, [Vector2(TRUNK_RADIUS * 0.8, 0.0), Vector2(TRUNK_RADIUS * 1.2, 1.0)], 6, ROOT, true)
	_poly.lathe(Vector3.ZERO, [Vector2(TRUNK_RADIUS * 1.2, 0.0), Vector2(TRUNK_RADIUS * 0.7, top)], 6, bark)

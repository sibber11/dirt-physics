class_name Dozer
extends RigidBody3D
## Tracked bulldozer. The blade cuts real terrain and turns it into loose clods, which it pushes
## until they come to rest and become terrain again. Forward is -Z, y = 0 is the track bottom.

const TURN_SPEED := 1.1
const LOWERED := -0.9
const LEVEL := 0.0
const RAISED := 2.0
## Above this the blade only pushes; below it, it cuts.
const CUTTING := 0.8
const MAX_CUT := 1.2
const BLADE_Z := -5.7
const BLADE_WIDTH := 7.4
const LIFT_SPEED := 2.5
## Distance the blade travels between cuts.
const CUT_STEP := 0.6
## Dirt here is radius cubed, as in ClodPool, so a sphere's volume is this many times larger.
const VOLUME_PER_DIRT := 4.18879
## Dirt cut but not yet turned into clods. Past this the blade stops until clods are free.
const MAX_SPOIL := 6.0
const SPILLS_PER_TICK := 8
## Less than this waits in the blade while moving, so it becomes lumps and not a dribble of crumbs.
const SHAVINGS := 0.4
## Dirt in front of the blade that slows turning and grinds clods the most.
const FULL_LOAD := 22.0
const GRIP := 1.1
const RESPONSE := 12.0
const REACH := 0.35
## Slowdown per unit of water over the tracks. It levels off, so deep water never stops the dozer.
const WADING_DRAG := 0.67
## Outlines seen from above: tracks, then blade.
const PARTS: Array[Rect2] = [Rect2(-2.9, -3.95, 5.8, 7.9), Rect2(-3.8, -6.7, 7.6, 1.6)]
const RAYS_Z: Array[float] = [-3.2, -1.1, 1.1, 3.2]

## Driver input, each from -1 to 1.
var throttle := 0.0
var steer := 0.0
var lift := 0.0
## Blade height the driver asked for, relative to the bottom of the tracks.
var blade_setting := 1.5
var blade_height := 1.5
var load_dirt := 0.0
var cut_dirt := 0.0
var spoil := 0.0
var blocked := false
var grounded := 0
## Depth of the track bottoms below the water, 0 on dry land.
var wading := 0.0

var engine := DozerEngine.new()
var _terrain: DirtTerrain
var _clods: ClodPool
var _start: Vector3
var _model := DozerModel.new()
var _pusher := AnimatableBody3D.new()
var _last_cut := Vector3.INF
var _waiting := true
var _tick := 0
var _tidy_at := 0
var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")


func setup(terrain: DirtTerrain, clods: ClodPool, start: Vector3) -> void:
	_terrain = terrain
	_clods = clods
	_start = start
	position = start


func _init() -> void:
	mass = 300.0
	center_of_mass_mode = CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0, 1.2, 0)
	angular_damp = 1.0
	can_sleep = false
	freeze = true
	# Clods bounce off the dozer but cannot push it; their weight is felt through load_dirt.
	collision_layer = ClodPool.LAYER
	collision_mask = DirtTerrain.LAYER | Trees.LAYER
	physics_material_override = PhysicsMaterial.new()
	physics_material_override.friction = 0.3
	_add_box(self, Vector3(0, 1.8, 0), Vector3(5.6, 1.6, 7.2))
	_add_box(self, Vector3(0, 3.9, 1.9), Vector3(2.8, 2.6, 3.0))
	add_child(_model)
	_pusher.top_level = true
	_pusher.sync_to_physics = false
	_pusher.collision_layer = ClodPool.LAYER
	_pusher.collision_mask = 0
	_add_box(_pusher, Vector3(0, 1.55, 0.2), Vector3(BLADE_WIDTH, 3.1, 0.7))
	for side: float in [-1.0, 1.0]:
		_add_box(_pusher, Vector3(side * BLADE_WIDTH / 2.0, 1.4, -0.4), Vector3(0.2, 2.8, 1.0))
	add_child(_pusher)


static func _add_box(body: PhysicsBody3D, center: Vector3, size: Vector3) -> void:
	var box := BoxShape3D.new()
	box.size = size
	var collider := CollisionShape3D.new()
	collider.shape = box
	collider.position = center
	body.add_child(collider)


## Distance from a point to a rectangle seen from above, negative inside.
static func gap(part: Rect2, point: Vector3) -> float:
	var d := (Vector2(point.x, point.z) - part.get_center()).abs() - part.size / 2.0
	return d.max(Vector2.ZERO).length() + minf(maxf(d.x, d.y), 0.0)


func forward() -> Vector3:
	return -global_basis.z


func forward_speed() -> float:
	return linear_velocity.dot(forward())


## Puts the dozer back on its tracks where it stands, or at the start if it fell out of the arena.
func flip_upright() -> void:
	var pos := global_position
	if not _terrain.contains(Vector3(pos.x, 0, pos.z), 8.0) or pos.y < DirtTerrain.BOTTOM:
		pos = _start
	var hit := _terrain.raycast_down(Vector3(pos.x, DirtTerrain.BOTTOM + DirtTerrain.HEIGHT - 1.0, pos.z), DirtTerrain.HEIGHT)
	if not hit.is_empty():
		pos = hit.position
	var heading := forward()
	heading.y = 0.0
	if heading.length() < 0.1:
		heading = Vector3.FORWARD
	global_transform = Transform3D(Basis.looking_at(heading.normalized()), pos + Vector3.UP * 1.0)
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	_last_cut = Vector3.INF
	reset_physics_interpolation()


## Throws the dozer without destroying it.
func hit_by_blast(pos: Vector3, radius: float) -> void:
	var offset := global_transform * center_of_mass - pos
	var strength := 1.0 - offset.length() / (radius * 2.2)
	if strength <= 0.0 or freeze:
		return
	var push := (offset.normalized() + Vector3.UP * 0.8).normalized() * 24.0 * strength
	apply_central_impulse(push * mass)
	angular_velocity += Vector3.UP.cross(offset.normalized()) * 2.5 * strength


func _physics_process(delta: float) -> void:
	if _waiting:
		if not _terrain.is_ready():
			return
		_waiting = false
		freeze = false
		flip_upright()
	_tick += 1
	engine.run(throttle, load_dirt, delta)
	_drive()
	_stay_in_arena()
	_move_blade(delta)
	_dig()
	if _tick % 4 == 0:
		var box := AABB(Vector3(-BLADE_WIDTH / 2.0 - 0.3, -1.0, -5.5), Vector3(BLADE_WIDTH + 0.6, 5.5, 5.7))
		load_dirt = _clods.carried(_blade_frame(), box, linear_velocity.length(), delta * 4.0)


## Sprung contact points under both tracks. Each pulls towards the speed its track should have.
func _drive() -> void:
	var up := global_basis.y
	var push := clampf(load_dirt / FULL_LOAD, 0.0, 1.0)
	var target := engine.track_speed(throttle, load_dirt)
	if blocked and target > 0.0:
		target = 0.0
	wading = Water.depth_at(global_position)
	target /= 1.0 + WADING_DRAG * wading
	var spin := 0.0 if engine.stalled else -steer * TURN_SPEED * (1.0 - 0.4 * push)
	var share := mass / (RAYS_Z.size() * 2.0)
	var center := global_transform * center_of_mass
	var space := get_world_3d().direct_space_state
	grounded = 0
	for side: float in [-1.0, 1.0]:
		for z in RAYS_Z:
			var foot := global_transform * Vector3(side * DozerModel.TRACK_X, 0, z)
			var query := PhysicsRayQueryParameters3D.create(foot + up * 1.6, foot - up * REACH, DirtTerrain.LAYER)
			var hit := space.intersect_ray(query)
			if hit.is_empty() or up.dot(hit.normal) < 0.2:
				continue
			grounded += 1
			var arm: Vector3 = hit.position - center
			var velocity := linear_velocity + angular_velocity.cross(arm)
			var normal: Vector3 = hit.normal
			var squeeze := minf(REACH + up.dot(hit.position - foot), 1.2)
			var support := maxf(0.0, share * (_gravity * squeeze / REACH - 14.0 * velocity.dot(normal)))
			support = minf(support, share * _gravity * 5.0)
			var wanted := forward().slide(normal).normalized() * target + (up * spin).cross(arm)
			var pull := (wanted - velocity).slide(normal) * RESPONSE + (Vector3.UP * _gravity).slide(normal)
			pull = (pull * share).limit_length(support * GRIP)
			apply_force(normal * support + pull, hit.position - global_position)


func _stay_in_arena() -> void:
	var edge := DirtTerrain.HALF - 10.0
	for axis: int in [Vector3.AXIS_X, Vector3.AXIS_Z]:
		if absf(global_position[axis]) > edge and signf(global_position[axis]) == signf(linear_velocity[axis]):
			linear_velocity[axis] = 0.0
	if global_position.y < DirtTerrain.BOTTOM:
		flip_upright()


func _blade_frame() -> Transform3D:
	return global_transform * Transform3D(Basis.IDENTITY, Vector3(0, blade_height, BLADE_Z))


func _move_blade(delta: float) -> void:
	blade_setting = clampf(blade_setting + lift * LIFT_SPEED * delta, LOWERED, RAISED)
	var wanted := blade_setting
	if blade_setting < CUTTING:
		# Ride over the ground ahead instead of digging ever deeper with the nose.
		var ahead := 0.0
		var hits := 0
		for x: float in [-2.8, 0.0, 2.8]:
			var hit := _terrain.raycast_down(global_transform * Vector3(x, 6.0, BLADE_Z - 1.4), 12.0)
			if not hit.is_empty():
				ahead += to_local(hit.position).y
				hits += 1
		if hits > 0:
			wanted = clampf(ahead / hits - MAX_CUT, blade_setting, blade_setting + 1.5)
	blade_height = move_toward(blade_height, wanted, LIFT_SPEED * 1.5 * delta)
	var frame := _blade_frame()
	# The collider reaches its place at the end of this step, so aim where the dozer will be.
	frame.origin += (linear_velocity + angular_velocity.cross(frame.origin - global_transform * center_of_mass)) * delta
	_pusher.global_transform = frame


func _dig() -> void:
	var frame := _blade_frame()
	# Parked or braking, the blade leaves the ground alone, even when the dozer rocks or dirt shifts it.
	var working := forward_speed() > 0.5 or steer != 0.0 or lift < 0.0
	if working and blade_setting < CUTTING and forward_speed() > -0.3 and (_last_cut == Vector3.INF or frame.origin.distance_to(_last_cut) > CUT_STEP):
		blocked = spoil > MAX_SPOIL
		if not blocked:
			_last_cut = frame.origin
			var dirt := _terrain.scoop(frame * Transform3D(Basis.IDENTITY, Vector3(0, 2.2, 0.1)), Vector3(BLADE_WIDTH / 2.0, 2.2, 0.9)) / VOLUME_PER_DIRT
			spoil += dirt
			cut_dirt += dirt
			if dirt > 0.05 and _tidy_at < _tick:
				_tidy_at = _tick + 45
	elif blocked and spoil <= MAX_SPOIL:
		blocked = false
	if _tick == _tidy_at:
		_terrain.tidy(frame.origin)
	for i in SPILLS_PER_TICK:
		if spoil < (SHAVINGS if linear_velocity.length() > 0.7 else 0.0001):
			break
		var spot := frame * Vector3(randf_range(-3.2, 3.2), 0.3, randf_range(-2.6, -1.0))
		spot = _terrain.surface_above(spot) + Vector3.UP * randf_range(0.0, 1.4)
		var used := _clods.spill(spoil, spot, linear_velocity + Vector3.UP * 1.5)
		if used <= 0.0:
			break
		spoil -= used


func _process(delta: float) -> void:
	_model.blade.position = Vector3(0, blade_height, BLADE_Z)
	if grounded > 0:
		var spin := angular_velocity.dot(global_basis.y) * DozerModel.TRACK_X
		_model.roll((forward_speed() - spin) * delta, (forward_speed() + spin) * delta)

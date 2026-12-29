class_name Player
extends CharacterBody3D
## The person on foot. Walks, jumps, gets thrown by blasts and climbs into vehicles.
## Origin is under the boots; the model turns inside the body.

signal stepped(speed: float)
signal landed(speed: float)

const LAYER := 64
const HEIGHT := 3.6
const RADIUS := 0.7
const WALK_SPEED := 8.0
const RUN_SPEED := 15.0
const JUMP_SPEED := 10.5
## How fast the speed follows the keys, on the ground and in the air.
const GROUND_PULL := 70.0
const AIR_PULL := 16.0
## A sliding, knocked down body slows down this fast.
const SLIDE_PULL := 22.0
## A jump still counts this long after the ground is gone. Dug ground is bumpy.
const LATE_JUMP := 0.12
## Blasts leave walls too high to jump, so pushing against dirt climbs it.
const CLIMB_SPEED := 5.0
## Keeps climbing over small gaps in the wall.
const CLIMB_HOLD := 0.12
const STOPPED_SPEED := 0.5
const LANDING_SPEED := 4.0
const DOWN_TIME := 1.1
## Weaker blasts only push.
const KNOCKDOWN := 0.12
## Furthest a vehicle's outline may be to get in.
const REACH := 4.0
const REACH_UP := 6.0
const EDGE := DirtTerrain.HALF - 6.0
## Speed given to loose clods in the way.
const KICK := 3.0
const SOLID := DirtTerrain.LAYER | Trees.LAYER | Vehicle.LAYER

## Where the keys point, flat and in world space, up to length 1.
var walk := Vector3.ZERO
var running := false
var wading := 0.0

var _terrain: DirtTerrain
var _start: Vector3
var _waiting := true
var _model := PlayerModel.new()
var _shape := CapsuleShape3D.new()
var _collider := CollisionShape3D.new()
var _since_floor := 0.0
## Seconds left on the ground after a blast.
var _down := 0.0
## Seconds left of climbing since the last touch of a wall.
var _climbing := 0.0
var _stride := 0.0
var _airborne := 0.0
var _lying := 0.0
var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")


func _init() -> void:
	collision_layer = LAYER
	# Crumbs are too small to stop anyone.
	collision_mask = SOLID | ClodPool.LAYER
	floor_max_angle = deg_to_rad(55.0)
	floor_snap_length = 0.5
	# Flying clods must not carry the player along.
	platform_floor_layers = Vehicle.LAYER
	_shape.radius = RADIUS
	_shape.height = HEIGHT
	_collider.shape = _shape
	_collider.position.y = HEIGHT / 2.0
	add_child(_collider)
	add_child(_model)


func setup(terrain: DirtTerrain, start: Vector3) -> void:
	_terrain = terrain
	_start = start
	position = start


func is_down() -> bool:
	return _down > 0.0


func in_vehicle() -> bool:
	return not visible


func release() -> void:
	walk = Vector3.ZERO
	running = false


func jump() -> void:
	if not is_down() and not in_vehicle() and _since_floor <= LATE_JUMP:
		velocity.y = JUMP_SPEED
		_since_floor = INF


## The closest vehicle within reach, or null.
func vehicle_in_reach(vehicles: Array[Vehicle]) -> Vehicle:
	var best: Vehicle = null
	var nearest := REACH
	if is_down():
		return best
	for vehicle in vehicles:
		var here := vehicle.to_local(global_position)
		if absf(here.y) > REACH_UP:
			continue
		for part in vehicle.outlines:
			var distance := Vehicle.gap(part, here)
			if distance < nearest:
				nearest = distance
				best = vehicle
	return best


func get_in() -> void:
	release()
	velocity = Vector3.ZERO
	visible = false
	_collider.disabled = true


## Stands beside the vehicle, on the first side with room: left, right, back, front, then on top.
func get_out(vehicle: Vehicle) -> void:
	var hull := vehicle.outlines[0]
	for part in vehicle.outlines:
		hull = hull.merge(part)
	var room := RADIUS + 0.6
	var spots: Array[Vector3] = [
		Vector3(hull.position.x - room, 0, 0), Vector3(hull.end.x + room, 0, 0),
		Vector3(0, 0, hull.end.y + room), Vector3(0, 0, hull.position.y - room)]
	var place := vehicle.global_position + Vector3.UP * 7.0
	for spot in spots:
		var at := vehicle.global_transform * spot
		at.y = vehicle.global_position.y + 4.0
		var hit := _terrain.raycast_down(at, 9.0)
		if maxf(absf(at.x), absf(at.z)) < EDGE and not hit.is_empty() and _is_free(hit.position):
			place = hit.position
			break
	visible = true
	_collider.disabled = false
	var ahead := vehicle.forward()
	_model.rotation.y = atan2(-ahead.x, -ahead.z)
	_move_to(place)


func _is_free(feet: Vector3) -> bool:
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = _shape
	query.transform.origin = feet + Vector3.UP * (HEIGHT / 2.0 + 0.1)
	query.collision_mask = Trees.LAYER | Vehicle.LAYER
	return get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty()


func _move_to(feet: Vector3) -> void:
	global_position = feet + Vector3.UP * 0.05
	velocity = Vector3.ZERO
	reset_physics_interpolation()


## Throws the player and knocks them down, but never hurts them.
func hit_by_blast(pos: Vector3, radius: float) -> void:
	var offset := global_position + Vector3.UP * HEIGHT / 2.0 - pos
	var strength := Vehicle.blast_strength(offset, radius)
	if strength <= 0.0 or in_vehicle() or _waiting:
		return
	velocity += Vehicle.blast_push(offset, strength)
	_since_floor = INF
	if strength > KNOCKDOWN:
		_down = DOWN_TIME


func _physics_process(delta: float) -> void:
	if _waiting:
		if not _terrain.is_ready():
			return
		_waiting = false
		_return_to_start()
	if in_vehicle():
		return
	wading = Water.depth_at(global_position)
	# Flying dirt would jam a thrown body in its own crater.
	collision_mask = SOLID if is_down() else SOLID | ClodPool.LAYER
	_steer(delta)
	var falling := -velocity.y
	var was_airborne := _since_floor > LATE_JUMP
	move_and_slide()
	_since_floor = 0.0 if is_on_floor() and velocity.y < JUMP_SPEED * 0.5 else _since_floor + delta
	if was_airborne and _since_floor == 0.0 and falling > LANDING_SPEED:
		landed.emit(falling)
	if is_down() and is_on_floor():
		_down = maxf(0.0, _down - delta)
	_climbing = CLIMB_HOLD if _pushes_dirt_wall() else maxf(0.0, _climbing - delta)
	_kick_clods()
	_stay_in_arena()
	_climb_out_of_dirt()
	_animate(delta)


func _steer(delta: float) -> void:
	var speed := (RUN_SPEED if running else WALK_SPEED) / (1.0 + Vehicle.WADING_DRAG * wading)
	var wanted := walk.limit_length() * speed
	var pull := GROUND_PULL if is_on_floor() else AIR_PULL
	if is_down():
		wanted = Vector3.ZERO
		pull = SLIDE_PULL if is_on_floor() else 0.0
	var flat := Vector3(velocity.x, 0, velocity.z).move_toward(wanted, pull * delta)
	velocity = Vector3(flat.x, velocity.y - _gravity * delta, flat.z)
	if _climbing > 0.0 and not is_down() and not walk.is_zero_approx():
		velocity.y = maxf(velocity.y, CLIMB_SPEED)


## Walls are too steep to walk, or stop the player although they are not: bumpy dirt does both.
func _pushes_dirt_wall() -> bool:
	var stopped := get_real_velocity().dot(walk) < STOPPED_SPEED
	for i in get_slide_collision_count():
		var hit := get_slide_collision(i)
		var normal := hit.get_normal()
		if hit.get_collider() == _terrain and normal.dot(walk) < -0.3 \
				and (stopped or normal.angle_to(Vector3.UP) > floor_max_angle):
			return true
	return false


func _kick_clods() -> void:
	for i in get_slide_collision_count():
		var hit := get_slide_collision(i)
		var body := hit.get_collider() as RigidBody3D
		if body == null or body is Vehicle or body.freeze or walk.is_zero_approx():
			continue
		var away := -hit.get_normal()
		away.y = 0.0
		var missing := KICK - body.linear_velocity.dot(away)
		# Heavy slabs and logs give way slowly.
		if missing > 0.0:
			body.linear_velocity += away * missing / maxf(1.0, body.mass)


func _stay_in_arena() -> void:
	for axis: int in [Vector3.AXIS_X, Vector3.AXIS_Z]:
		global_position[axis] = clampf(global_position[axis], -EDGE, EDGE)
	if global_position.y < DirtTerrain.BOTTOM:
		_return_to_start()


func _return_to_start() -> void:
	var hit := _terrain.raycast_down(Vector3(_start.x, DirtTerrain.BOTTOM + DirtTerrain.HEIGHT - 1.0, _start.z), DirtTerrain.HEIGHT)
	_move_to(hit.position if not hit.is_empty() else _start)


## Dirt that lands on the player lifts them to its surface.
func _climb_out_of_dirt() -> void:
	var knee := global_position + Vector3.UP
	if knee.y < DirtTerrain.BOTTOM + DirtTerrain.HEIGHT - 4 and _terrain.distance_at(knee) < 0.0:
		global_position = _terrain.surface_above(knee)
		velocity.y = maxf(velocity.y, 0.0)


static func _foot_down(stride: float) -> bool:
	return stride >= PI / 2.0 and stride < PI * 1.5


func _animate(delta: float) -> void:
	var flat := Vector2(velocity.x, velocity.z)
	var blend := 1.0 - exp(-12.0 * delta)
	if not is_down() and not walk.is_zero_approx():
		_model.rotation.y = lerp_angle(_model.rotation.y, atan2(-walk.x, -walk.z), blend)
	var before := _stride
	_stride = fposmod(_stride + flat.length() * 0.85 * delta, TAU)
	if _foot_down(before) != _foot_down(_stride) and _since_floor == 0.0 and not is_down():
		stepped.emit(flat.length())
	_airborne = lerpf(_airborne, float(_since_floor > LATE_JUMP), blend)
	_lying = lerpf(_lying, float(is_down()), blend)
	_model.pose(_stride, clampf(flat.length() / WALK_SPEED, 0.0, 1.0) * (1.0 - _lying), _airborne, _lying)

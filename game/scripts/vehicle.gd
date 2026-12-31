class_name Vehicle
extends RigidBody3D
## Shared by everything that drives: suspension, water, blasts and the edge of the arena.
## Subclasses add the machine. Forward is -Z, y = 0 is the bottom of the tracks or wheels.

const JUMP := 2.0
const DIRT_REACH := 12.0
const LAYER := 32
const GRIP := 1.1
const RESPONSE := 12.0
## Share of the speed the driver asks for that presses against a bank.
const SHOVE := 0.6
const PRESS_EVERY := 4
const PACK_DISTANCE := 5.0
const CRUMBS := 0.25
## Share of the load a full vehicle must lose before it takes more ground.
const REFILL := 0.4
## Slowdown per unit of water over the tracks. It levels off, so deep water never stops a vehicle.
const WADING_DRAG := 0.67
## Dirt here is radius cubed, so a sphere's volume is this many times larger.
const VOLUME_PER_DIRT := 4.18879

## Driver input, each from -1 to 1.
var throttle := 0.0
var steer := 0.0
var lift := 0.0
## The driver holds the key that tips the bucket.
var tipping := false
## Dirt that holds the vehicle back: carried, or pushed in front of the blade.
var load_dirt := 0.0
var load_kind: int = Soil.Kind.DIRT
var _full := false
## Dirt, as radius cubed, that the vehicle can carry.
var capacity := 0.0
var digs_until := 0.0
var cut_dirt := 0.0
var grounded := 0
## Depth of the vehicle's bottom below the water, 0 on dry land.
var wading := 0.0
var softness := 0.0
var rut_dirt := 0.0
var engine := VehicleEngine.new()
## Outlines seen from above, for trees and shrubs in the way.
var outlines: Array[Rect2] = []
## Distance from the middle to the tracks or wheels.
var side_x := 2.25
var turn_radius := 9.0
var rays_z: Array[float] = [-3.2, -1.1, 1.1, 3.2]
var suspension := 0.35
var damping := 14.0
var firmness := Vector2(0.55, 0.35)
var soft_drag := 0.8
var travel := PackedFloat32Array()

var machine: GpuDirt.Machine
var _pose: Transform3D
var _tool_pose: Transform3D
var _terrain: DirtTerrain
var _start: Vector3
var _waiting := true
var _tick := 0
var _feet: Array[Array] = [[], []]
var _crumbs := 0.0
var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")


func setup(terrain: DirtTerrain, start: Vector3) -> void:
	_terrain = terrain
	_start = start
	position = start


func _init() -> void:
	mass = 300.0
	center_of_mass_mode = CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0, 1.2, 0)
	angular_damp = 1.0
	can_sleep = false
	freeze = true
	# Clods bounce off vehicles but cannot push them; their weight is felt through load_dirt.
	collision_layer = LAYER
	collision_mask = DirtTerrain.LAYER | Trees.LAYER | LAYER
	physics_material_override = PhysicsMaterial.new()
	physics_material_override.friction = 0.3


## Speed the driver asks for, before water slows it.
func _target_speed() -> float:
	return engine.track_speed(throttle, load_dirt)


## Turns like a car: only while rolling, and the other way round in reverse.
func _target_spin() -> float:
	return -steer * clampf(forward_speed() / turn_radius, -1.0, 1.0)


## Extra speed that counts when the vehicle leans on the ground, so it also breaks a bank it is stuck against.
func shove_velocity() -> Vector3:
	return forward() * _target_speed() * SHOVE


## What the machine does each tick after driving.
func _work(_delta: float) -> void:
	pass


## The line of keys for the driver.
func help() -> String:
	return ""


## What the machine is doing, for the driver.
func status() -> String:
	return ""


func engine_text() -> String:
	if engine.is_bogged():
		return "ENGINE BOGGED DOWN: back up, drop some dirt or use a lower gear"
	var strain := engine.strain(load_dirt)
	var text := "gear %d   engine %.0f rpm   load %.0f%%" % [engine.gear, engine.rpm, strain * 100.0]
	return text + ("   TOO HEAVY FOR THIS GEAR" if throttle > 0.0 and strain > 1.1 else "")


## Lets go of the controls.
func release() -> void:
	throttle = 0.0
	steer = 0.0
	lift = 0.0
	tipping = false


func load_name() -> String:
	return " of " + Soil.NAMES[load_kind] if load_dirt > 0.0 else ""


func room() -> float:
	return maxf(0.0, capacity - load_dirt)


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


## Puts the vehicle back on its feet where it stands, or at the start if it fell out of the arena.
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
	reset_physics_interpolation()


## How hard a blast hits something `offset` away from it, from 1 down to 0.
static func blast_strength(offset: Vector3, radius: float) -> float:
	return maxf(0.0, 1.0 - offset.length() / (radius * 2.2))


## Speed a blast adds to something it throws.
static func blast_push(offset: Vector3, strength: float) -> Vector3:
	return (offset.normalized() + Vector3.UP * 0.8).normalized() * 24.0 * strength


## Throws the vehicle without destroying it.
func hit_by_blast(pos: Vector3, radius: float) -> void:
	var offset := global_transform * center_of_mass - pos
	var strength := blast_strength(offset, radius)
	if strength <= 0.0 or freeze:
		return
	apply_central_impulse(blast_push(offset, strength) * mass)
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
	if _tick % PRESS_EVERY == 0:
		_press_ground(delta * PRESS_EVERY)
	_work(delta)
	if machine != null:
		_feel_dirt(delta)
		_meet_dirt(delta)


func _meet_dirt(delta: float) -> void:
	var was_busy := machine.is_busy
	machine.is_busy = _is_busy()
	if not (machine.is_busy or was_busy or machine.reach == 0.0):
		return
	var pose := _next_pose(delta)
	var tool_pose := pose * _tool_frame()
	if not machine.is_busy or pose.origin.distance_to(_pose.origin) > JUMP or tool_pose.origin.distance_to(_tool_pose.origin) > JUMP:
		_pose = pose
		_tool_pose = tool_pose
	machine.center = pose.origin
	machine.reach = DIRT_REACH
	machine.velocity = linear_velocity
	machine.place(_solids(pose), _pile(tool_pose), _blade(tool_pose), _spout(tool_pose))
	_pose = pose
	_tool_pose = tool_pose


func _feel_dirt(_delta: float) -> void:
	cut_dirt += (machine.cut_firm + machine.cut_loose * DirtTerrain.LOOSE_FILL) / VOLUME_PER_DIRT
	if capacity > 0.0:
		load_dirt = machine.load_dirt / VOLUME_PER_DIRT
		load_kind = machine.load_kind
		_full = load_dirt > (capacity * (1.0 - REFILL) if _full else digs_until)


func _tool_frame() -> Transform3D:
	return Transform3D.IDENTITY


func _is_busy() -> bool:
	return linear_velocity.length() > 0.05 or angular_velocity.length() > 0.02 or lift != 0.0


func _next_pose(delta: float) -> Transform3D:
	var spin := angular_velocity.length()
	var turned := Basis(angular_velocity / spin, spin * delta) * global_basis if spin > 0.0001 else global_basis
	var middle := global_transform * center_of_mass + linear_velocity * delta
	return Transform3D(turned, middle - turned * center_of_mass)


func _solids(pose: Transform3D) -> Array[GpuDirt.Solid]:
	return _boxes_of(self, _pose, pose)


func _pile(_tool_at: Transform3D) -> GpuDirt.Solid:
	return GpuDirt.Solid.new()


func _blade(_tool_at: Transform3D) -> GpuDirt.Solid:
	return GpuDirt.Solid.new()


func _spout(_tool_at: Transform3D) -> GpuDirt.Solid:
	return GpuDirt.Solid.new()


static func _container(box: AABB, frame: Transform3D) -> GpuDirt.Solid:
	var solid := GpuDirt.Solid.new(box, frame, frame)
	solid.holds = true
	return solid


static func _boxes_of(body: PhysicsBody3D, before: Transform3D, after: Transform3D) -> Array[GpuDirt.Solid]:
	var solids: Array[GpuDirt.Solid] = []
	for child in body.get_children():
		if child is CollisionShape3D and child.shape is BoxShape3D:
			var size := (child.shape as BoxShape3D).size
			solids.append(GpuDirt.Solid.new(AABB(-size / 2.0, size), before * child.transform, after * child.transform))
	return solids


## Sprung contact points under both sides. Each pulls towards the speed its track or wheel should have.
func _drive() -> void:
	var up := global_basis.y
	wading = Water.depth_at(global_position)
	var target := _target_speed() / (1.0 + WADING_DRAG * wading + soft_drag * softness)
	var spin := _target_spin()
	var share := mass / (rays_z.size() * 2.0)
	var center := global_transform * center_of_mass
	var space := get_world_3d().direct_space_state
	grounded = 0
	_feet = [[], []]
	travel.resize(rays_z.size() * 2)
	for side: float in [-1.0, 1.0]:
		for i in rays_z.size():
			var z := rays_z[i]
			var wheel := i * 2 + int(side > 0.0)
			travel[wheel] = -suspension
			var foot := global_transform * Vector3(side * side_x, 0, z)
			var query := PhysicsRayQueryParameters3D.create(foot + up * 1.6, foot - up * suspension, DirtTerrain.LAYER)
			var hit := space.intersect_ray(query)
			if hit.is_empty() or up.dot(hit.normal) < 0.2:
				continue
			grounded += 1
			travel[wheel] = clampf(up.dot(hit.position - foot), -suspension, suspension)
			_feet[int(side > 0.0)].append(hit.position)
			var arm: Vector3 = hit.position - center
			var velocity := linear_velocity + angular_velocity.cross(arm)
			var normal: Vector3 = hit.normal
			var squeeze := minf(suspension + up.dot(hit.position - foot), 1.2)
			var support := maxf(0.0, share * (_gravity * squeeze / suspension - damping * velocity.dot(normal)))
			support = minf(support, share * _gravity * 5.0)
			var wanted := forward().slide(normal).normalized() * target + (up * spin).cross(arm)
			var pull := (wanted - velocity).slide(normal) * RESPONSE + (Vector3.UP * _gravity).slide(normal)
			pull = (pull * share).limit_length(support * GRIP)
			apply_force(normal * support + pull, hit.position - global_position)


func _measure_softness(limit: float) -> void:
	softness = 0.0
	for side in _feet:
		for foot: Vector3 in side:
			softness += _terrain.loose.softness_at(foot, limit) / (rays_z.size() * 2.0)


func _press_ground(delta: float) -> void:
	var limit := firmness.x + firmness.y * (clampf(load_dirt / capacity, 0.0, 1.0) if capacity > 0.0 else 0.0)
	var share := 1.0 - exp(-linear_velocity.length() * delta / PACK_DISTANCE)
	_measure_softness(limit)
	for i in 2:
		var feet: Array[Vector3] = []
		feet.assign(_feet[i])
		if feet.is_empty():
			continue
		if softness <= 0.0 or share < 0.002:
			continue
		var out := (global_basis.x * (i * 2.0 - 1.0)).slide(Vector3.UP).normalized()
		var ahead := forward().slide(Vector3.UP).normalized()
		if forward_speed() < 0.0:
			feet.reverse()
			ahead = -ahead
		_crumbs += _terrain.loose.press(feet, out, ahead, limit, share)
		if _crumbs > CRUMBS:
			var edge := feet[0] + out * LooseGround.RIM.x + Vector3.UP * 0.4
			rut_dirt += _crumbs / VOLUME_PER_DIRT
			_terrain.shed(_crumbs, Transform3D(Basis.IDENTITY, edge), Vector3(0.4, 0.2, 0.4), out * 1.5 + Vector3.UP * 1.5, _terrain.loose.kind_at(feet[0]))
			_crumbs = 0.0


func _stay_in_arena() -> void:
	var edge := DirtTerrain.HALF - 10.0
	for axis: int in [Vector3.AXIS_X, Vector3.AXIS_Z]:
		if absf(global_position[axis]) > edge and signf(global_position[axis]) == signf(linear_velocity[axis]):
			linear_velocity[axis] = 0.0
	if global_position.y < DirtTerrain.BOTTOM:
		flip_upright()

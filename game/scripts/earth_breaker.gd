class_name EarthBreaker
extends Node
## Breaks the ground wherever a heavy body hits it hard enough. The dirt knocked out becomes loose clods.
## Works from impact energy, because Jolt only estimates contact impulses and reports large ones at rest.

signal bumped(body: RigidBody3D, pos: Vector3, jolt: float)

## Impact energy the ground takes without breaking. Falling trees and slabs pass it when
## they land hard; vehicles have to run into the ground, not roll over it.
const STRENGTH := 120.0
## Vehicles are wide, which spreads the hit: a bank takes this many times more from them, and the
## ground they land on, which cannot give way sideways, takes more still.
const WIDE_ON_BANK := 5.0
const WIDE_ON_FLOOR := 20.0
## Ground flatter than this is floor.
const FLOOR := 0.7
## A vehicle that hangs on its belly and gets forward slower than this while driving grinds the
## crest under it away. It may rock faster than that.
const HUNG_UP := 1.0
## Ticks it must be stuck first, so setting off or changing direction grinds nothing.
const HUNG_TICKS := 30
## A hit at a flatter angle than this (sine) skids over the ground instead of breaking it.
const SKID := 0.5
## Half size of the hole at STRENGTH and at its largest. A voxel is 1 wide, so smaller holes would not show.
const HOLE := Vector2(0.6, 1.4)
## Holes one hit can make, and how far apart they are.
const HOLES_PER_HIT := 3
const HOLE_GAP := 2.0
## Each hole rebuilds some ground, so only a few are allowed per tick. Hits past that leave no mark.
const HOLES_PER_TICK := 3
## Ticks a body waits between hits, while the ground collider is rebuilt.
const REST := 5
const MAX_CONTACTS := 12
## Part of the hitting speed that broken dirt keeps.
const CARRY := 0.3
const TIDY_AFTER := 45
const TIDY_GAP := 5.0
const BUMP_SPEED := 2.5
const BUMP_REST := 20

class Watched:
	var body: RigidBody3D
	## Speeds before the last physics step, so before any hit in it slowed the body down.
	var velocity := Vector3.ZERO
	var spin := Vector3.ZERO
	var ready_at := 0
	var bump_at := 0
	## Ticks a vehicle has been driving without getting anywhere.
	var stuck := 0

var broken := 0
var dirt_broken := 0.0
var _terrain: DirtTerrain
var _clods: ClodPool
var _watched: Array[Watched] = []
var _tick := 0
var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var _holes_left := HOLES_PER_TICK
## Holes to clear of hanging slivers, as [tick, position].
var _untidy: Array[Array] = []


func setup(terrain: DirtTerrain, clods: ClodPool) -> void:
	_terrain = terrain
	_clods = clods
	clods.struck.connect(strike)


func watch(body: RigidBody3D) -> void:
	body.contact_monitor = true
	body.max_contacts_reported = MAX_CONTACTS
	var entry := Watched.new()
	entry.body = body
	_watched.append(entry)


func _physics_process(delta: float) -> void:
	_tick += 1
	_holes_left = HOLES_PER_TICK
	for i in range(_watched.size() - 1, -1, -1):
		var entry := _watched[i]
		if not is_instance_valid(entry.body) or entry.body.is_queued_for_deletion():
			_watched.remove_at(i)
			continue
		if entry.body is Vehicle:
			entry.stuck = entry.stuck + 1 if _gets_nowhere(entry.body as Vehicle) else 0
		if not entry.body.freeze and _tick >= entry.ready_at:
			_check(entry)
		_feel_bump(entry, delta)
		entry.velocity = entry.body.linear_velocity
		entry.spin = entry.body.angular_velocity
	while not _untidy.is_empty() and _untidy[0][0] <= _tick:
		_terrain.tidy(_untidy.pop_front()[1])


func _feel_bump(entry: Watched, delta: float) -> void:
	var body := entry.body
	var jolt := (body.linear_velocity - entry.velocity + Vector3.UP * _gravity * delta).length()
	if jolt < BUMP_SPEED or body.freeze or _tick < entry.bump_at:
		return
	var state := PhysicsServer3D.body_get_direct_state(body.get_rid())
	if state.get_contact_count() == 0:
		return
	entry.bump_at = _tick + BUMP_REST
	bumped.emit(body, state.get_contact_local_position(0), jolt)


func _check(entry: Watched) -> void:
	var body := entry.body
	var state := PhysicsServer3D.body_get_direct_state(body.get_rid())
	var count := state.get_contact_count()
	if count == 0:
		return
	var velocity := entry.velocity
	if body is Vehicle:
		velocity += (body as Vehicle).shove_velocity()
	var center := body.global_transform * body.center_of_mass
	var turning := body.get_inverse_inertia_tensor()
	var hits: Array[Vector3] = []
	# Tracks and wheels carry a vehicle without contacts, so floor that touches it is under its belly.
	var hung := entry.stuck > HUNG_TICKS
	for i in count:
		if hits.size() >= HOLES_PER_HIT:
			break
		if state.get_contact_collider_object(i) != _terrain:
			continue
		var pos := state.get_contact_local_position(i)
		var normal := state.get_contact_local_normal(i)
		if hung and normal.y > FLOOR:
			if strike(pos, normal, STRENGTH, Vector3.ZERO):
				hits.append(pos)
			continue
		var arm := pos - center
		var point_velocity := velocity + entry.spin.cross(arm)
		var speed := -point_velocity.dot(normal)
		if speed <= point_velocity.length() * SKID or hits.any(func(other: Vector3) -> bool: return other.distance_to(pos) < HOLE_GAP):
			continue
		# A hit far from the middle turns the body more than it stops it, so less mass is behind it.
		var lever := arm.cross(normal)
		var energy := 0.5 * speed * speed / (1.0 / body.mass + lever.dot(turning * lever))
		if body is Vehicle:
			energy /= WIDE_ON_FLOOR if normal.y > FLOOR else WIDE_ON_BANK
		if strike(pos, normal, energy, point_velocity):
			hits.append(pos)
	if not hits.is_empty():
		entry.ready_at = _tick + REST


func _gets_nowhere(vehicle: Vehicle) -> bool:
	return vehicle.throttle != 0.0 and vehicle.global_basis.y.y >= 0.5 and absf(vehicle.forward_speed()) < HUNG_UP


## Breaks the ground at a point if the hit is hard enough. `normal` points out of the ground.
func strike(pos: Vector3, normal: Vector3, energy: float, velocity: Vector3) -> bool:
	if energy < STRENGTH or _holes_left <= 0 or not _clods.can_loosen():
		return false
	# The collider lags behind the voxels: skip ground that is already gone.
	if not _terrain.is_solid(pos - normal * 0.7) or not _terrain.contains(pos, 5.0):
		return false
	var size := minf(HOLE.x * pow(energy / STRENGTH, 1.0 / 3.0), HOLE.y)
	var half := Vector3(randf_range(0.85, 1.2), randf_range(0.8, 1.0), randf_range(0.85, 1.2)) * size
	var turn := Basis.from_euler(Vector3(randf_range(-0.4, 0.4), randf() * TAU, randf_range(-0.4, 0.4)))
	var frame := Transform3D(turn, pos - normal * size * 0.4)
	var dirt := _terrain.scoop(frame, half) / Vehicle.VOLUME_PER_DIRT
	if dirt <= 0.0:
		return false
	_holes_left -= 1
	broken += 1
	dirt_broken += dirt
	_clods.loosen(dirt, frame, half, velocity.slide(normal) * CARRY + normal * 2.0, ClodPool.EARTH_RADIUS, _terrain.dug_kind)
	if _untidy.all(func(due: Array) -> bool: return due[1].distance_to(pos) > TIDY_GAP):
		_untidy.append([_tick + TIDY_AFTER, pos])
	return true

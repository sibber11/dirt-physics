class_name Crawler
extends Vehicle
## A vehicle on tracks with a solid tool in front: the dozer's blade, the loader's bucket.

const TURN_SPEED := 1.1
## Dirt that slows turning the most.
const FULL_LOAD := 22.0
## Distance the tool travels between cuts.
const CUT_STEP := 0.6

var _tool := AnimatableBody3D.new()
var _last_cut := Vector3.INF


func _init() -> void:
	super()
	side_x = Tracks.X
	_tool.top_level = true
	_tool.sync_to_physics = false
	_tool.collision_layer = ClodPool.LAYER | LAYER
	_tool.collision_mask = 0
	add_child(_tool)
	# The tool blocks other vehicles, not its own.
	add_collision_exception_with(_tool)


func flip_upright() -> void:
	super()
	_last_cut = Vector3.INF


## Tracks turn on the spot, slower with a heavy load.
func _target_spin() -> float:
	var push := clampf(load_dirt / FULL_LOAD, 0.0, 1.0)
	return -steer * TURN_SPEED * (1.0 - 0.4 * push)


## Average height of the ground at `z` above the bottom of the tracks, or -INF if there is none.
func _ground_at(z: float) -> float:
	var total := 0.0
	var hits := 0
	for x: float in [-2.8, 0.0, 2.8]:
		var hit := _terrain.raycast_down(global_transform * Vector3(x, 6.0, z), 12.0)
		if not hit.is_empty():
			total += to_local(hit.position).y
			hits += 1
	return total / hits if hits > 0 else -INF


func _place_tool(frame: Transform3D, delta: float) -> void:
	# The collider reaches its place at the end of this step, so aim where the vehicle will be.
	frame.origin += (linear_velocity + angular_velocity.cross(frame.origin - global_transform * center_of_mass)) * delta
	_tool.global_transform = frame


## Whether the tool has moved far enough since the last cut for another one.
func _cut_due(spot: Vector3) -> bool:
	# A cut reaches up from the tool, which is down into the ground when the vehicle is overturned.
	if global_basis.y.y < 0.5:
		return false
	return _last_cut == Vector3.INF or spot.distance_to(_last_cut) > CUT_STEP


## Whether the tool is being pushed into ground, `width` wide and in front of its frame at `z`.
func _tool_in_ground(frame: Transform3D, width: float, z: float) -> bool:
	for y: float in [0.5, 1.6]:
		for x: float in [-0.4, 0.0, 0.4]:
			if _terrain.is_solid(frame * Vector3(x * width, y, z)):
				return true
	return false


func track_speeds() -> Vector2:
	if grounded == 0:
		return Vector2.ZERO
	var spin := angular_velocity.dot(global_basis.y) * Tracks.X
	return Vector2(forward_speed() - spin, forward_speed() + spin)


func _roll(tracks: Tracks, delta: float) -> void:
	if grounded > 0:
		var moved := track_speeds() * delta
		tracks.roll(moved.x, moved.y)

class_name Crawler
extends Vehicle
## A vehicle on tracks with a solid tool in front: the dozer's blade, the loader's bucket.

const TURN_SPEED := 1.1
const TRACKS := AABB(Vector3(-2.9, 0, -3.95), Vector3(5.8, 2.6, 7.9))
## Dirt that slows turning the most.
const FULL_LOAD := 22.0

var deepest_cut := 0.0
var _tool := AnimatableBody3D.new()


func _init() -> void:
	super()
	side_x = Tracks.X
	_tool.top_level = true
	_tool.sync_to_physics = false
	_tool.collision_layer = LAYER
	_tool.collision_mask = 0
	add_child(_tool)
	# The tool blocks other vehicles, not its own.
	add_collision_exception_with(_tool)


## Tracks turn on the spot, slower with a heavy load.
func _target_spin() -> float:
	var push := clampf(load_dirt / FULL_LOAD, 0.0, 1.0)
	return -steer * TURN_SPEED * (1.0 - 0.4 * push)


func _solids(pose: Transform3D) -> Array[GpuDirt.Solid]:
	var solids := super(pose)
	solids.append(GpuDirt.Solid.new(TRACKS, _pose, pose))
	solids.append_array(_boxes_of(_tool, _tool_pose, pose * _tool_frame()))
	return solids


func _is_cutting() -> bool:
	return forward_speed() > -0.3 and (forward_speed() > 0.5 or throttle > 0.0 or steer != 0.0 or lift < 0.0)


func _ground_at(z: float) -> float:
	var total := 0.0
	for x: float in [-2.8, 0.0, 2.8]:
		var spot := global_transform * Vector3(x, 0.0, z)
		var floor_height := _terrain.floor_of(DirtTerrain.cell_at(spot.x, spot.z))
		spot.y = maxf(_terrain.height_at(spot.x, spot.z), floor_height + deepest_cut)
		total += to_local(spot).y / 3.0
	return total


func _place_tool(frame: Transform3D, delta: float) -> void:
	# The collider reaches its place at the end of this step, so aim where the vehicle will be.
	frame.origin += (linear_velocity + angular_velocity.cross(frame.origin - global_transform * center_of_mass)) * delta
	_tool.global_transform = frame


func track_speeds() -> Vector2:
	if grounded == 0:
		return Vector2.ZERO
	var spin := angular_velocity.dot(global_basis.y) * Tracks.X
	return Vector2(forward_speed() - spin, forward_speed() + spin)


func _roll(tracks: Tracks, delta: float) -> void:
	if grounded > 0:
		var moved := track_speeds() * delta
		tracks.roll(moved.x, moved.y)

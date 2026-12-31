class_name ProtoDozer
extends Dozer

const TRACK_SIZE := Vector3(5.8, 2.6, 7.9)
const REACH := 10.0
const PILE := AABB(Vector3(-4, -1, -5.5), Vector3(8, 5.5, 5.7))
const CUT_AREA := AABB(Vector3(-3.75, 0, -0.7), Vector3(7.5, 1, 1.1))
const LOAD_SMOOTHING := 0.25
const CUT_SMOOTHING := 0.04
const FIRM_DRAG := 1.2
const LOOSE_DRAG := 0.3
const SLOWEST_CUT := 0.5

var gpu_clods: GpuClods
var ground: GpuGround
var _cut_rate := 0.0
var _pose: Transform3D
var _blade_pose: Transform3D


func place(at: Vector3) -> void:
	position = at
	_start = at
	_pose = Transform3D(Basis.IDENTITY, at)
	_blade_pose = _pose * _blade_offset()


func _ready() -> void:
	freeze = false


func flip_upright() -> void:
	global_transform = Transform3D(Basis.IDENTITY, _start)
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	reset_physics_interpolation()


func _physics_process(delta: float) -> void:
	_feel_dirt(delta)
	engine.run(throttle, load_dirt, delta)
	_drive()
	_stay_in_arena()
	_move_blade(delta)
	_push_clods(delta)


func _feel_dirt(delta: float) -> void:
	var cut := (gpu_clods.cut_firm * FIRM_DRAG + gpu_clods.cut_loose * LOOSE_DRAG) / delta
	_cut_rate = lerpf(_cut_rate, cut, CUT_SMOOTHING)
	var drag := _cut_rate / maxf(SLOWEST_CUT, forward_speed())
	load_dirt = lerpf(load_dirt, gpu_clods.load_dirt + drag, LOAD_SMOOTHING)


func _ground_at(z: float) -> float:
	var total := 0.0
	for x: float in [-2.8, 0.0, 2.8]:
		var spot := global_transform * Vector3(x, 0.0, z)
		spot.y = maxf(ground.height_at(spot), ground.floor_at(spot) + MAX_CUT)
		total += to_local(spot).y / 3.0
	return total


func _is_cutting() -> bool:
	return forward_speed() > -0.3 and (forward_speed() > 0.5 or throttle > 0.0 or steer != 0.0 or lift < 0.0)


func _blade_offset() -> Transform3D:
	return Transform3D(Basis.IDENTITY, Vector3(0, blade_height, BLADE_Z))


func _next_pose(delta: float) -> Transform3D:
	var spin := angular_velocity.length()
	var turned := Basis(angular_velocity / spin, spin * delta) * global_basis if spin > 0.0001 else global_basis
	var middle := global_transform * center_of_mass + linear_velocity * delta
	return Transform3D(turned, middle - turned * center_of_mass)


func _push_clods(delta: float) -> void:
	var pose := _next_pose(delta)
	var blade_pose := pose * _blade_offset()
	var tracks := Transform3D(Basis.IDENTITY, Vector3(0, TRACK_SIZE.y / 2.0, 0))
	var machine := GpuClods.Machine.new()
	machine.center = pose.origin
	machine.reach = REACH
	machine.is_busy = linear_velocity.length() > 0.05 or absf(angular_velocity.y) > 0.02 or lift != 0.0
	machine.solids.append(GpuClods.Solid.new(TRACK_SIZE, _pose * tracks, pose * tracks))
	_add_solids(machine.solids, self, _pose, pose)
	_add_solids(machine.solids, _tool, _blade_pose, blade_pose)
	var pile_frame := blade_pose * Transform3D(Basis.IDENTITY, PILE.get_center())
	machine.pile = GpuClods.Solid.new(PILE.size, pile_frame, pile_frame)
	var middle := CUT_AREA.get_center()
	var cut_frame := blade_pose * Transform3D(Basis.IDENTITY, Vector3(middle.x, 0.0, middle.z))
	machine.blade = GpuClods.Solid.new(CUT_AREA.size if _is_cutting() else Vector3.ZERO, cut_frame, cut_frame)
	gpu_clods.step(machine, delta)
	_pose = pose
	_blade_pose = blade_pose


static func _add_solids(solids: Array[GpuClods.Solid], body: PhysicsBody3D, before: Transform3D, after: Transform3D) -> void:
	for child in body.get_children():
		if child is CollisionShape3D:
			solids.append(GpuClods.Solid.new((child.shape as BoxShape3D).size, before * child.transform, after * child.transform))

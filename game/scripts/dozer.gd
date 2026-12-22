class_name Dozer
extends Vehicle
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
## Dirt cut but not yet turned into clods. Past this the blade stops until clods are free.
const MAX_SPOIL := 6.0
const SPILLS_PER_TICK := 8
## Less than this waits in the blade while moving, so it becomes lumps and not a dribble of crumbs.
const SHAVINGS := 0.4
## Dirt in front of the blade that slows turning and grinds clods the most.
const FULL_LOAD := 22.0

## Blade height the driver asked for, relative to the bottom of the tracks.
var blade_setting := 1.5
var blade_height := 1.5
var cut_dirt := 0.0
var spoil := 0.0
var blocked := false

var _model := DozerModel.new()
var _pusher := AnimatableBody3D.new()
var _last_cut := Vector3.INF
var _tidy_at := 0


func _init() -> void:
	super()
	side_x = DozerModel.TRACK_X
	# Tracks, then blade.
	outlines = [Rect2(-2.9, -3.95, 5.8, 7.9), Rect2(-3.8, -6.7, 7.6, 1.6)]
	_add_box(self, Vector3(0, 1.8, 0), Vector3(5.6, 1.6, 7.2))
	_add_box(self, Vector3(0, 3.9, 1.9), Vector3(2.8, 2.6, 3.0))
	add_child(_model)
	_pusher.top_level = true
	_pusher.sync_to_physics = false
	_pusher.collision_layer = ClodPool.LAYER | LAYER
	_pusher.collision_mask = 0
	_add_box(_pusher, Vector3(0, 1.55, 0.2), Vector3(BLADE_WIDTH, 3.1, 0.7))
	for side: float in [-1.0, 1.0]:
		_add_box(_pusher, Vector3(side * BLADE_WIDTH / 2.0, 1.4, -0.4), Vector3(0.2, 2.8, 1.0))
	add_child(_pusher)
	# The blade blocks other vehicles, not its own.
	add_collision_exception_with(_pusher)


func flip_upright() -> void:
	super()
	_last_cut = Vector3.INF


func _target_speed() -> float:
	var target := super()
	return 0.0 if blocked and target > 0.0 else target


## Tracks turn on the spot, slower with a pile in front of the blade.
func _target_spin() -> float:
	var push := clampf(load_dirt / FULL_LOAD, 0.0, 1.0)
	return 0.0 if engine.stalled else -steer * TURN_SPEED * (1.0 - 0.4 * push)


func help() -> String:
	return "WASD drive   Q lower blade   E raise blade   X flip upright   1 2 3 gears   G start engine"


func status() -> String:
	return "blade %s   %s%s" % [_blade_text(), engine_text(), "   WAITING FOR FREE CLODS" if blocked else ""]


func _blade_text() -> String:
	if blade_setting >= CUTTING:
		return "raised"
	return "digging" if blade_setting < -0.2 else "level"


func _work(delta: float) -> void:
	_move_blade(delta)
	_dig()
	if _tick % 4 == 0:
		var box := AABB(Vector3(-BLADE_WIDTH / 2.0 - 0.3, -1.0, -5.5), Vector3(BLADE_WIDTH + 0.6, 5.5, 5.7))
		load_dirt = _clods.carried(_blade_frame(), box, linear_velocity.length(), delta * 4.0)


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

class_name Dozer
extends Crawler
## Tracked bulldozer. The blade cuts real terrain and turns it into loose clods, which it pushes
## until they come to rest and become terrain again. Forward is -Z, y = 0 is the track bottom.

const LOWERED := -0.9
const LEVEL := 0.0
const RAISED := 2.0
## Above this the blade only pushes; below it, it cuts.
const CUTTING := 0.8
const MAX_CUT := 1.2
const BLADE_Z := -5.7
const BLADE_WIDTH := 7.4
const LIFT_SPEED := 2.5
## Dirt cut but not yet turned into clods. Past this the blade stops until clods are free.
const MAX_SPOIL := 6.0
const SPILLS_PER_TICK := 8
## Front of the blade. Cut dirt breaks up between here and BREAK_DEPTH further ahead.
const BLADE_FACE := -0.15
const BREAK_DEPTH := 0.5
## Speed at which the cut follows the blade's movement instead of just falling out.
const CUTTING_SPEED := 0.7
## The curved blade lifts dirt: a fixed speed, plus a share of the dozer's.
const CURL := Vector2(1.5, 0.35)

## Blade height the driver asked for, relative to the bottom of the tracks.
var blade_setting := 1.5
var blade_height := 1.5
var cut_dirt := 0.0
var spoil := 0.0
var blocked := false
## Dirt from the last cut, and how much of it should have come loose by now.
var _last_spoil := 0.0
var _due := 0.0
var _spoil_mix := Soil.Mix.new()

var _model := DozerModel.new()


func _init() -> void:
	super()
	# Tracks, then blade.
	outlines = [Rect2(-2.9, -3.95, 5.8, 7.9), Rect2(-3.8, -6.7, 7.6, 1.6)]
	_add_box(self, Vector3(0, 1.8, 0), Vector3(5.6, 1.6, 7.2))
	_add_box(self, Vector3(0, 3.9, 1.9), Vector3(2.8, 2.6, 3.0))
	add_child(_model)
	_add_box(_tool, Vector3(0, 1.55, 0.2), Vector3(BLADE_WIDTH, 3.1, 0.7))
	for side: float in [-1.0, 1.0]:
		_add_box(_tool, Vector3(side * BLADE_WIDTH / 2.0, 1.4, -0.4), Vector3(0.2, 2.8, 1.0))


func _target_speed() -> float:
	var target := super()
	return 0.0 if blocked and target > 0.0 else target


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
	_dig(delta)
	if _tick % 4 == 0:
		var box := AABB(Vector3(-BLADE_WIDTH / 2.0 - 0.3, -1.0, -5.5), Vector3(BLADE_WIDTH + 0.6, 5.5, 5.7))
		load_dirt = _clods.carried(_blade_frame(), box, maxf(0.0, forward_speed()), delta * 4.0)


func _blade_frame() -> Transform3D:
	return global_transform * Transform3D(Basis.IDENTITY, Vector3(0, blade_height, BLADE_Z))


func _move_blade(delta: float) -> void:
	blade_setting = clampf(blade_setting + lift * LIFT_SPEED * delta, LOWERED, RAISED)
	var wanted := blade_setting
	if blade_setting < CUTTING:
		# Ride over the ground ahead instead of digging ever deeper with the nose.
		wanted = clampf(_ground_at(BLADE_Z - 1.4) - MAX_CUT, blade_setting, blade_setting + 1.5)
	blade_height = move_toward(blade_height, wanted, LIFT_SPEED * 1.5 * delta)
	_place_tool(_blade_frame(), delta)


func _work_spot() -> Vector3:
	return _blade_frame().origin


func _dig(delta: float) -> void:
	var frame := _blade_frame()
	# Parked or braking, the blade leaves the ground alone, even when the dozer rocks or dirt shifts it.
	var working := forward_speed() > 0.5 or steer != 0.0 or lift < 0.0
	if working and forward_speed() > -0.3 and _cut_due(frame.origin) \
			and (blade_setting < CUTTING or _tool_in_ground(frame, BLADE_WIDTH, -0.6)):
		blocked = spoil > MAX_SPOIL
		if not blocked:
			_last_cut = frame.origin
			var dirt := _cut(frame * Transform3D(Basis.IDENTITY, Vector3(0, 2.2, 0.1)), Vector3(BLADE_WIDTH / 2.0, 2.2, 0.9))
			if dirt > 0.0:
				_spoil_mix.add(_terrain.dug_kind, dirt, spoil)
			spoil += dirt
			cut_dirt += dirt
			_last_spoil = spoil
	elif blocked and spoil <= MAX_SPOIL:
		blocked = false
	_break_up(frame, delta)


## Lets the cut ground come loose along the blade's edge, as fast as the blade moves through it.
func _break_up(frame: Transform3D, delta: float) -> void:
	var speed := forward_speed()
	if speed > CUTTING_SPEED:
		_due = minf(spoil, _due + _last_spoil * speed * delta / CUT_STEP)
	elif throttle >= 0.0 and speed > -0.3:
		_due = spoil
	else:
		# Backing off: the rest stays in the blade until the next push.
		_due = 0.0
	for i in SPILLS_PER_TICK:
		if _due <= 0.0001:
			break
		var x := randf_range(-0.44, 0.44) * BLADE_WIDTH
		# Anywhere in the cut face, from the blade's edge up to the old surface just ahead.
		var ahead := frame * Vector3(x, 0.1, BLADE_FACE - BREAK_DEPTH * 2.5)
		var height := _terrain.surface_above(ahead).y - ahead.y
		var spot := frame * Vector3(x, 0.1 + height * randf(), BLADE_FACE - randf() * BREAK_DEPTH)
		var lift_speed := (CURL.x + CURL.y * maxf(0.0, speed)) * randf_range(0.6, 1.3)
		var used := _clods.crumble_out(spoil, spot, linear_velocity + Vector3.UP * lift_speed, forward() + global_basis.y * 0.6, ClodPool.EARTH_RADIUS, _spoil_mix.main())
		if used <= 0.0:
			break
		spoil -= used
		_due -= used


func _process(delta: float) -> void:
	_model.blade.position = Vector3(0, blade_height, BLADE_Z)
	_roll(_model.tracks, delta)

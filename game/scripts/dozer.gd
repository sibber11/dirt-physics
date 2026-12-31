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
const PILE := AABB(Vector3(-4, -1, -5.5), Vector3(8, 5.5, 5.7))
const CUT := AABB(Vector3(-3.75, 0, -0.7), Vector3(7.5, 0, 1.1))
const LOAD_SMOOTHING := 0.25
const CUT_SMOOTHING := 0.04
const PILE_DRAG := 0.261
const FIRM_DRAG := 1.2
const LOOSE_DRAG := 0.3
const SLOWEST_CUT := 0.5

## Blade height the driver asked for, relative to the bottom of the tracks.
var blade_setting := 1.5
var blade_height := 1.5
var _cut_rate := 0.0

var _model := DozerModel.new()


func _init() -> void:
	super()
	deepest_cut = MAX_CUT
	# Tracks, then blade.
	outlines = [Rect2(-2.9, -3.95, 5.8, 7.9), Rect2(-3.8, -6.7, 7.6, 1.6)]
	_add_box(self, Vector3(0, 1.8, 0), Vector3(5.6, 1.6, 7.2))
	_add_box(self, Vector3(0, 3.9, 1.9), Vector3(2.8, 2.6, 3.0))
	add_child(_model)
	_add_box(_tool, Vector3(0, 1.55, 0.2), Vector3(BLADE_WIDTH, 3.1, 0.7))
	for side: float in [-1.0, 1.0]:
		_add_box(_tool, Vector3(side * BLADE_WIDTH / 2.0, 1.4, -0.4), Vector3(0.2, 2.8, 1.0))


func help() -> String:
	return "WASD drive   Q lower blade   E raise blade   X flip upright   1 2 3 gears"


func status() -> String:
	return "blade %s   %s" % [_blade_text(), engine_text()]


func _blade_text() -> String:
	if blade_setting >= CUTTING:
		return "raised"
	return "digging" if blade_setting < -0.2 else "level"


func _work(delta: float) -> void:
	_move_blade(delta)


func _feel_dirt(delta: float) -> void:
	super(delta)
	_cut_rate = lerpf(_cut_rate, (machine.cut_firm * FIRM_DRAG + machine.cut_loose * LOOSE_DRAG) / delta, CUT_SMOOTHING)
	var drag := _cut_rate / maxf(SLOWEST_CUT, forward_speed())
	load_dirt = lerpf(load_dirt, machine.load_dirt * PILE_DRAG + drag, LOAD_SMOOTHING)


func _tool_frame() -> Transform3D:
	return Transform3D(Basis.IDENTITY, Vector3(0, blade_height, BLADE_Z))


func _pile(tool_at: Transform3D) -> GpuDirt.Solid:
	return GpuDirt.Solid.new(PILE, tool_at, tool_at)


func _blade(tool_at: Transform3D) -> GpuDirt.Solid:
	return GpuDirt.Solid.new(CUT, tool_at, tool_at) if _is_cutting() else super(tool_at)


func _blade_frame() -> Transform3D:
	return global_transform * _tool_frame()


func _move_blade(delta: float) -> void:
	blade_setting = clampf(blade_setting + lift * LIFT_SPEED * delta, LOWERED, RAISED)
	var wanted := blade_setting
	if blade_setting < CUTTING:
		# Ride over the ground ahead instead of digging ever deeper with the nose.
		wanted = clampf(_ground_at(BLADE_Z - 1.4) - MAX_CUT, blade_setting, blade_setting + 1.5)
	blade_height = move_toward(blade_height, wanted, LIFT_SPEED * 1.5 * delta)
	_place_tool(_blade_frame(), delta)


func _process(delta: float) -> void:
	_model.blade.position = Vector3(0, blade_height, BLADE_Z)
	_roll(_model.tracks, delta)

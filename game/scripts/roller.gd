class_name Roller
extends Vehicle

const DRUM_FIRMNESS := 0.98
const ROLL_DISTANCE := 3.0
const FOOTPRINT := Vector2(RollerModel.DRUM_WIDTH / 2.0, 0.9)

var ground_packed := 1.0

var _model := RollerModel.new()


func _init() -> void:
	super()
	mass = 450.0
	side_x = 2.0
	turn_radius = 8.0
	engine.top_speed = [2.5, 4.5, 7.0]
	engine.tone = 1.35
	outlines = [Rect2(-2.7, -4.3, 5.4, 8.6)]
	_add_box(self, Vector3(0, 2.5, 0), Vector3(4.0, 1.4, 5.0))
	for z in RollerModel.DRUMS_Z:
		_add_box(self, Vector3(0, 1.75, z), Vector3(RollerModel.DRUM_WIDTH, 1.5, 2.2))
	add_child(_model)


func help() -> String:
	return "WASD drive over loose dirt to flatten and pack it   X flip upright   1 2 3 gears"


func status() -> String:
	return "%s %.0f%% packed   %s" % [Soil.NAMES[_terrain.loose.kind_at(global_position)] if ground_packed < 1.0 else "ground", ground_packed * 100.0, engine_text()]


func _press_ground(delta: float) -> void:
	_measure_softness(DRUM_FIRMNESS)
	if grounded < rays_z.size():
		return
	var share := 1.0 - exp(-linear_velocity.length() * delta / ROLL_DISTANCE)
	ground_packed = 0.0
	for z in RollerModel.DRUMS_Z:
		var drum := Transform3D(global_basis, global_transform * Vector3(0, 0, z))
		ground_packed += _terrain.loose.roll(drum, FOOTPRINT, DRUM_FIRMNESS, share) / RollerModel.DRUMS_Z.size()


func _process(delta: float) -> void:
	if grounded > 0:
		_model.roll(forward_speed() * delta)

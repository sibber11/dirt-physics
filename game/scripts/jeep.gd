class_name Jeep
extends Vehicle

var _model := JeepModel.new()


func _init() -> void:
	super()
	mass = 120.0
	center_of_mass = Vector3(0, 0.9, 0)
	side_x = JeepModel.WHEEL_X
	rays_z = JeepModel.AXLES_Z
	turn_radius = 6.5
	suspension = 0.7
	damping = 6.0
	firmness = Vector2(0.3, 0.0)
	soft_drag = 1.8
	engine.top_speed = [10.0, 18.0, 28.0]
	engine.fuel = &"petrol"
	engine.tone = 2.3
	outlines = [Rect2(-1.7, -3.5, 3.4, 7.0)]
	_add_box(self, Vector3(0, 1.8, 0), Vector3(3.0, 1.1, 6.6))
	_add_box(self, Vector3(0, 3.1, 0.3), Vector3(2.8, 1.6, 2.4))
	add_child(_model)


func help() -> String:
	return "WASD drive   X flip upright   1 2 3 gears"


func status() -> String:
	return "%.0f km/h%s   %s" % [absf(forward_speed()) * 1.8, "   SOFT GROUND" if softness > 0.3 else "", engine_text()]


func _process(delta: float) -> void:
	_model.wheels.steer(steer)
	if grounded > 0:
		_model.wheels.roll(forward_speed() * delta)
	for i in travel.size():
		_model.wheels.ride(i, travel[i])

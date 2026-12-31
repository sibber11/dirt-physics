extends Node3D

const BED := Vector2(74, 56)
const SPACING := 0.57
const FULL_BED := 100000.0
const CAMERA_SPOT := Vector3(0, 13, 21)

const LIMITS: Dictionary[String, Vector2i] = {"Linux": Vector2i(30000, 10000), "macOS": Vector2i(100000, 40000)}

var ground := GpuGround.new()
var clods := GpuClods.new()
var dozer := ProtoDozer.new()
var limits: Vector2i = LIMITS.get(OS.get_name(), LIMITS["Linux"])
var is_flat := false
var pile_count := 0
var slope := 0.6
var bed := BED
var has_driver := true
var _camera := Camera3D.new()
var _label := Label.new()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	clods.process_mode = Node.PROCESS_MODE_PAUSABLE
	dozer.process_mode = Node.PROCESS_MODE_PAUSABLE
	Engine.max_physics_steps_per_frame = 2
	_add_light()
	var size := bed * pow(pile_count / FULL_BED, 1.0 / 3.0)
	var start := Vector2(0, size.y / 2.0 + 14.0) if is_flat else WorldMap.DOZER_START
	ground.setup(is_flat, Vector3(start.x, 0, start.y))
	add_child(ground)
	add_child(clods)
	clods.awake_limit = limits.y
	clods.setup(ground, limits.x, _pile(pile_count, size, slope))
	dozer.gpu_clods = clods
	dozer.ground = ground
	dozer.place(Vector3(start.x, ground.start_height(start) + 0.3, start.y))
	add_child(dozer)
	_camera.far = 400.0
	_camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(_camera)
	_camera.make_current()
	var layer := CanvasLayer.new()
	add_child(layer)
	_label.position = Vector2(14, 10)
	_label.add_theme_constant_override("outline_size", 6)
	_label.add_theme_color_override("font_outline_color", Color.BLACK)
	layer.add_child(_label)


static func _pile(amount: int, size: Vector2, steepness: float) -> PackedVector4Array:
	var places := PackedVector4Array()
	var y := 0.3
	while places.size() < amount:
		var reach := (size / 2.0 - Vector2.ONE * y / steepness).max(Vector2.ONE)
		var x := -reach.x
		while x < reach.x and places.size() < amount:
			var z := -reach.y
			while z < reach.y and places.size() < amount:
				places.append(Vector4(x + randf_range(-0.05, 0.05), y, z + randf_range(-0.05, 0.05), randf_range(GpuClods.RADII.x, GpuClods.RADII.y)))
				z += SPACING
			x += SPACING
		y += SPACING
	return places


func _add_light() -> void:
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -35, 0)
	sun.shadow_enabled = true
	add_child(sun)
	var surroundings := Environment.new()
	surroundings.background_mode = Environment.BG_COLOR
	surroundings.background_color = Color(0.62, 0.74, 0.84)
	surroundings.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	surroundings.ambient_light_color = Color(0.7, 0.75, 0.8)
	surroundings.ambient_light_energy = 0.5
	var world := WorldEnvironment.new()
	world.environment = surroundings
	add_child(world)


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	match event.physical_keycode:
		KEY_1, KEY_2, KEY_3: dozer.engine.shift(event.physical_keycode - KEY_0)
		KEY_X: dozer.flip_upright()
		KEY_R: get_tree().reload_current_scene()
		KEY_ESCAPE: get_tree().quit()


func _physics_process(_delta: float) -> void:
	if not has_driver:
		return
	dozer.throttle = _axis(KEY_S, KEY_W)
	dozer.steer = _axis(KEY_A, KEY_D)
	dozer.lift = _axis(KEY_Q, KEY_E)


static func _axis(less: Key, more: Key) -> float:
	return float(Input.is_physical_key_pressed(more)) - float(Input.is_physical_key_pressed(less))


func _process(_delta: float) -> void:
	get_tree().paused = not DisplayServer.window_can_draw()
	var shown := dozer.get_global_transform_interpolated()
	var heading := Basis(Vector3.UP, shown.basis.get_euler().y)
	_camera.position = shown.origin + heading * CAMERA_SPOT
	_camera.look_at(shown.origin + heading * Vector3(0, 1.5, -6))
	_label.text = "%d clods   %d awake   %d moving   %d fps\n%s\nWASD drive   Q/E lower, raise blade   1 2 3 gears   X back to start   R restart   Esc quit" % [
		clods.live, clods.awake, clods.moving, Engine.get_frames_per_second(), dozer.status()]

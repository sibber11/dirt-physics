extends Node3D
## Wires the sandbox together: scene, controls, blasts and the on-screen numbers.

const CRATER_RADIUS := 7.0
const CLODS_PER_BLAST := 400
const BLAST_SPEED := 27.0
const DOZER_START := Vector3(18, 14, 16)
const CHASE_DISTANCE := 19.0

var terrain := DirtTerrain.new()
var clods := ClodPool.new()
var camera := Camera3D.new()
var dozer := Dozer.new()
var trees := Trees.new()
var grass := Grass.new()
var shrubs := Shrubs.new()
var limit_panel := LimitPanel.new()
var driving := false
## Chase camera angles, relative to where the dozer points.
var _orbit := Vector2(0.0, -0.35)
var _heading := 0.0
var _sticks := Node3D.new()
var _label := Label.new()
var _worst_ms := 0.0
var _worst_shown := 0.0
var _worst_timer := 0.0


func _ready() -> void:
	# The mouse stays free until the window is clicked.
	_build_world()


func _build_world() -> void:
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42, 35, 0)
	sun.light_energy = 1.5
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = 140.0
	add_child(sun)
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = Sky.new()
	env.sky.sky_material = ProceduralSkyMaterial.new()
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var world := WorldEnvironment.new()
	world.environment = env
	add_child(world)

	var noise := FastNoiseLite.new()
	noise.frequency = 0.03
	var grain := NoiseTexture2D.new()
	grain.seamless = true
	grain.generate_mipmaps = true
	grain.noise = noise
	var ground := ShaderMaterial.new()
	ground.shader = preload("res://shaders/dirt.gdshader")
	ground.set_shader_parameter("grain", grain)
	var heights := (terrain.generator as HillsGenerator).height_image(DirtTerrain.HALF)
	ground.set_shader_parameter("original_height", ImageTexture.create_from_image(heights))
	ground.set_shader_parameter("half_size", float(DirtTerrain.HALF))
	var lump: ShaderMaterial = ground.duplicate()
	lump.set_shader_parameter("is_clod", true)

	terrain.material_override = ground
	add_child(terrain)
	add_child(clods)
	clods.setup(terrain, lump, LimitPanel.starting_limit())
	dozer.setup(terrain, clods, DOZER_START)
	add_child(dozer)
	trees.setup(terrain, dozer)
	add_child(trees)
	grass.setup(terrain)
	add_child(grass)
	shrubs.settle_among(trees, dozer)
	shrubs.setup(terrain)
	add_child(shrubs)
	add_child(Water.new())
	add_child(_sticks)

	camera.position = Vector3(0, 16, 38)
	camera.rotation_degrees.x = -20
	camera.far = 400.0
	camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(camera)
	camera.make_current()

	var layer := CanvasLayer.new()
	add_child(layer)
	_label.position = Vector2(14, 10)
	_label.add_theme_constant_override("outline_size", 6)
	_label.add_theme_color_override("font_outline_color", Color.BLACK)
	layer.add_child(_label)
	var cross := Label.new()
	cross.text = "+"
	cross.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	layer.add_child(cross)
	layer.add_child(limit_panel)
	limit_panel.setup(clods)


func blast(pos: Vector3) -> void:
	var center := pos + Vector3.DOWN * CRATER_RADIUS * 0.25
	center.y = maxf(center.y, DirtTerrain.BEDROCK + CRATER_RADIUS)
	if not terrain.contains(center, CRATER_RADIUS + 5.0):
		return
	clods.shove(pos, CRATER_RADIUS * 2.0, BLAST_SPEED * 0.6)
	# Pick solid spots before carving. Simultaneous blasts share what is left in the pool.
	var batch := clods.take(mini(CLODS_PER_BLAST, ceili(clods.available() * 0.45)))
	var spots: Array[Vector3] = []
	var pieces: Array[ClodPool.Clod] = []
	for clod in batch:
		var spot := _find_spot(center, clod, spots, pieces)
		if spot == Vector3.INF:
			clods.give_back(clod)
		else:
			spots.append(spot)
			pieces.append(clod)
	terrain.carve(center, CRATER_RADIUS)
	var origin := center + Vector3.DOWN * CRATER_RADIUS * 0.5
	for i in spots.size():
		var offset := spots[i] - origin
		var falloff := 1.0 / (1.0 + pow(offset.length() / CRATER_RADIUS, 2.0))
		var dir := (offset.normalized() + Vector3.UP * 0.9).normalized()
		# Nothing is driven down into the ground.
		dir = Vector3(dir.x, maxf(dir.y, 0.25), dir.z).normalized()
		# Light pieces are thrown far, heavy slabs heave up and drop close by.
		var throw := clampf(pow(0.5 / pieces[i].radius, 0.4), 0.6, 1.4)
		clods.launch_soon(pieces[i], spots[i], dir * BLAST_SPEED * falloff * throw * randf_range(0.7, 1.3))
	dozer.hit_by_blast(pos, CRATER_RADIUS)
	trees.hit_by_blast(pos, CRATER_RADIUS)
	_flash(pos)
	for stick: Dynamite in _sticks.get_children():
		if stick.global_position.distance_to(pos) < CRATER_RADIUS * 1.6:
			stick.detonate(randf_range(0.06, 0.2))


func _random_in_ball() -> Vector3:
	var v := Vector3(randfn(0, 1), randfn(0, 1), randfn(0, 1)).normalized()
	return v * pow(randf(), 1.0 / 3.0)


## A buried point with room for the clod, or Vector3.INF. Crumbs may overlap: they never collide.
func _find_spot(center: Vector3, clod: ClodPool.Clod, spots: Array[Vector3], pieces: Array[ClodPool.Clod]) -> Vector3:
	for attempt in 8:
		var spot := center + _random_in_ball() * CRATER_RADIUS * 0.95
		if not terrain.is_solid(spot):
			continue
		if clod.size == ClodPool.Size.CRUMB:
			return spot
		var free := true
		for i in spots.size():
			if spot.distance_to(spots[i]) < (clod.radius + pieces[i].radius) * 0.8:
				free = false
				break
		if free:
			return spot
	return Vector3.INF


func _flash(pos: Vector3) -> void:
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.65, 0.3)
	light.omni_range = 45.0
	light.light_energy = 14.0
	light.position = pos + Vector3.UP * 3.0
	add_child(light)
	var tween := create_tween()
	tween.tween_property(light, "light_energy", 0.0, 0.25)
	tween.tween_callback(light.queue_free)


func place_dynamite(pos: Vector3) -> void:
	var stick := Dynamite.new()
	stick.position = pos + Vector3.UP * 0.8
	stick.rotation = Vector3(PI / 2, randf() * TAU, 0)
	stick.exploded.connect(blast)
	_sticks.add_child(stick)


func detonate_all() -> void:
	for stick: Dynamite in _sticks.get_children():
		stick.detonate()


## Ten blasts in the same frame.
func stress_test() -> void:
	for i in 10:
		var angle := i * TAU / 10.0
		var hit := terrain.raycast_down(Vector3(cos(angle) * 28, 31, sin(angle) * 28), 62.0)
		if not hit.is_empty():
			blast(hit.position)


func _aim() -> Dictionary:
	var from := camera.global_position
	var to := from - camera.global_basis.z * 250.0
	return get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, to, DirtTerrain.LAYER))


func _unhandled_input(event: InputEvent) -> void:
	var captured := Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	if event is InputEventMouseMotion and captured:
		var turn: Vector2 = event.relative * -0.0025
		if driving:
			_orbit = Vector2(_orbit.x + turn.x, clampf(_orbit.y + turn.y, -1.4, 0.3))
		else:
			camera.rotation.y += turn.x
			camera.rotation.x = clampf(camera.rotation.x + turn.y, -1.55, 1.55)
	elif event is InputEventMouseButton and event.pressed:
		if not captured:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			return
		var hit := _aim()
		if hit.is_empty():
			return
		if event.button_index == MOUSE_BUTTON_LEFT:
			place_dynamite(hit.position)
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			blast(hit.position)
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_SPACE: detonate_all()
			KEY_T: stress_test()
			KEY_F: set_driving(not driving)
			KEY_X: dozer.flip_upright()
			KEY_G: dozer.engine.start()
			KEY_1, KEY_2, KEY_3:
				if driving:
					dozer.engine.shift(event.physical_keycode - KEY_0)
			KEY_R: get_tree().reload_current_scene()
			KEY_ESCAPE: Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func set_driving(on: bool) -> void:
	driving = on
	dozer.throttle = 0.0
	dozer.steer = 0.0
	dozer.lift = 0.0
	if on:
		_orbit = Vector2(0.0, -0.35)
		_heading = _dozer_heading()


func _dozer_heading() -> float:
	var ahead := dozer.forward()
	# Pointing straight up or down has no heading; keep the last one.
	return atan2(-ahead.x, -ahead.z) if Vector2(ahead.x, ahead.z).length() > 0.3 else _heading


func _chase(delta: float) -> void:
	_heading = lerp_angle(_heading, _dozer_heading(), 1.0 - exp(-4.0 * delta))
	var focus := dozer.get_global_transform_interpolated().origin + Vector3.UP * 5.0
	camera.basis = Basis.from_euler(Vector3(_orbit.y, _heading + _orbit.x, 0.0))
	var spot := focus + camera.basis.z * CHASE_DISTANCE
	var hit := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(focus, spot, DirtTerrain.LAYER))
	# Stay in front of any hill between the camera and the dozer.
	camera.position = hit.position.lerp(focus, 0.08) if not hit.is_empty() else spot


func _engine_text() -> String:
	var engine := dozer.engine
	if engine.is_starting():
		return "engine starting..."
	if engine.stalled:
		return "ENGINE STALLED: press G. Back up, raise the blade or use a lower gear"
	var text := "gear %d   engine %.0f rpm   load %.0f%%" % [engine.gear, engine.rpm, engine.strain(dozer.load_dirt) * 100.0]
	return text + ("   TOO HEAVY FOR THIS GEAR" if dozer.throttle > 0.0 and engine.strain(dozer.load_dirt) > 1.1 else "")


func _blade_text() -> String:
	if dozer.blade_setting >= Dozer.CUTTING:
		return "raised"
	return "digging" if dozer.blade_setting < -0.2 else "level"


func _process(delta: float) -> void:
	var axis := func(neg: Key, pos: Key) -> float:
		return float(Input.is_physical_key_pressed(pos)) - float(Input.is_physical_key_pressed(neg))
	var move := Vector3(axis.call(KEY_A, KEY_D), axis.call(KEY_Q, KEY_E), axis.call(KEY_W, KEY_S))
	if driving:
		dozer.throttle = -move.z
		dozer.steer = move.x
		dozer.lift = move.y
		_chase(delta)
	else:
		var speed := 60.0 if Input.is_physical_key_pressed(KEY_SHIFT) else 25.0
		camera.position += camera.basis * move * speed * delta

	_worst_ms = maxf(_worst_ms, delta * 1000.0)
	_worst_timer += delta
	if _worst_timer > 1.0:
		_worst_shown = _worst_ms
		_worst_ms = 0.0
		_worst_timer = 0.0
	_label.text = "%d FPS   worst frame %.1f ms   physics %.1f ms\nclods %d / %d   merge queue %d   merged %d   broken %d\n\nClick to capture mouse   WASD QE move, Shift fast   LMB place dynamite   Space detonate\nRMB instant blast   T ten blasts   R reset   Esc free mouse   F %s dozer%s" % [
		Engine.get_frames_per_second(), _worst_shown,
		Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
		clods.live.size(), clods.capacity, clods.queue_size(), clods.merged, clods.split,
		"leave" if driving else "drive",
		"\nWASD drive   Q lower blade   E raise blade   X flip upright   1 2 3 gears   G start engine\nblade %s   %s%s" % [
			_blade_text(), _engine_text(),
			"   WAITING FOR FREE CLODS" if dozer.blocked else ""] if driving else ""]

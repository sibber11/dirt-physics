class_name WorldSound
extends Node3D

const REACH := 14.0
const TREE_REACH := 24.0
const STEP_VOLUME := Vector2(0.16, 0.34)
const HARDEST_LANDING := 18.0
const SPLASH_SPEED := 2.0
const FULL_SPLASH := 16.0
const SPLASH_REST := 30
const LOG_SPLASH := 0.8
const HARDEST_CRASH := 12.0
const TIPPED := 0.85
const MIDDLE_MASS := 300.0
const WIND_VOLUME := Vector2(0.05, 0.14)
const WINDY_HEIGHT := 40.0
const GUST_SECONDS := Vector2(11.0, 4.3)

class Swimmer:
	var body: PhysicsBody3D
	var size: float
	var wet := true
	var ready_at := 0

var steps_played := 0
var splashes_played := 0
var crashes_played := 0
var falls_played := 0
var landings_played := 0
var _sound: Sound
var _terrain: DirtTerrain
var _player: Player
var _feet: AudioStreamPlayer3D
var _wind := AudioStreamPlayer.new()
var _swimmers: Array[Swimmer] = []
var _falling: Array[RigidBody3D] = []
var _random := RandomNumberGenerator.new()
var _tick := 0


func setup(sound: Sound, terrain: DirtTerrain, player: Player, vehicles: Array[Vehicle]) -> void:
	_sound = sound
	_terrain = terrain
	_player = player
	_feet = sound.make_player(REACH)
	_feet.max_polyphony = 3
	add_child(_wind)
	player.stepped.connect(_step)
	player.landed.connect(_land)
	_watch(player, 0.45)
	for vehicle in vehicles:
		_watch(vehicle, 1.0)


func is_windy() -> bool:
	return _wind.playing


func fell(trunk: RigidBody3D) -> void:
	_watch(trunk, LOG_SPLASH)
	_falling.append(trunk)
	if _sound.is_ready():
		falls_played += int(_sound.play(SoundMaker.streams().tree_fall, trunk.global_position + Vector3.UP * 2.0, 0.6, _tree_pitch(trunk), TREE_REACH))


func bump(body: RigidBody3D, pos: Vector3, jolt: float) -> void:
	if not _sound.is_ready():
		return
	var streams := SoundMaker.streams()
	var hit := sqrt(minf(jolt / HARDEST_CRASH, 1.0))
	if body is Vehicle:
		crashes_played += int(_sound.play(streams.crash, pos, hit * 0.9, pow(MIDDLE_MASS / body.mass, 0.25) * _random.randf_range(0.92, 1.08), TREE_REACH))
	elif body in _falling and body.global_basis.y.y < TIPPED:
		_falling.erase(body)
		landings_played += int(_sound.play(streams.tree_landing, pos, hit * 0.8, _tree_pitch(body), TREE_REACH))


func _tree_pitch(trunk: RigidBody3D) -> float:
	return pow(Trees.LOG_MASS / trunk.mass, 1.0 / 3.0) * _random.randf_range(0.94, 1.06)


func _watch(body: PhysicsBody3D, size: float) -> void:
	var swimmer := Swimmer.new()
	swimmer.body = body
	swimmer.size = size
	_swimmers.append(swimmer)


func _step(speed: float) -> void:
	_tread(lerpf(STEP_VOLUME.x, STEP_VOLUME.y, clampf(inverse_lerp(Player.WALK_SPEED, Player.RUN_SPEED, speed), 0.0, 1.0)))


func _land(speed: float) -> void:
	_tread(lerpf(STEP_VOLUME.y, 0.8, minf(speed / HARDEST_LANDING, 1.0)))


func _tread(volume: float) -> void:
	if not _sound.is_ready():
		return
	var pos := _player.global_position
	var streams := SoundMaker.streams()
	_feet.stream = streams.wade if _player.wading > 0.0 else streams.steps[_terrain.loose.kind_at(pos)]
	_feet.global_position = pos
	_feet.volume_linear = volume
	_feet.play()
	steps_played += 1


func _physics_process(_delta: float) -> void:
	_tick += 1
	for i in range(_swimmers.size() - 1, -1, -1):
		if is_instance_valid(_swimmers[i].body):
			_check_water(_swimmers[i])
		else:
			_swimmers.remove_at(i)
	if _sound.is_ready():
		_blow()


func _check_water(swimmer: Swimmer) -> void:
	var body := swimmer.body
	var was_wet := swimmer.wet
	swimmer.wet = Water.depth_at(body.global_position) > 0.0
	if was_wet or not swimmer.wet or not body.visible or _tick < swimmer.ready_at:
		return
	var velocity: Vector3 = body.velocity if body is Player else body.linear_velocity
	if velocity.length() < SPLASH_SPEED or not _sound.is_ready():
		return
	swimmer.ready_at = _tick + SPLASH_REST
	splashes_played += int(_sound.splash(body.global_position, swimmer.size * sqrt(minf(velocity.length() / FULL_SPLASH, 1.0))))


func _blow() -> void:
	var camera := get_viewport().get_camera_3d()
	var height := clampf(camera.global_position.y / WINDY_HEIGHT, 0.0, 1.0) if camera != null else 0.0
	var seconds := _tick / float(Engine.physics_ticks_per_second)
	var gust := 0.7 + 0.2 * sin(TAU * seconds / GUST_SECONDS.x) + 0.1 * sin(TAU * seconds / GUST_SECONDS.y)
	_wind.volume_linear = lerpf(WIND_VOLUME.x, WIND_VOLUME.y, height) * gust
	if not _wind.playing:
		_wind.stream = SoundMaker.streams().wind
		_wind.play()

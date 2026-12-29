class_name EngineSound
extends Node3D

const REACH := 14.0
const HEIGHT := 1.5
const FADE_SECONDS := 0.5
const IDLE_VOLUME := 0.3
const FAST_VOLUME := 0.5
const LOAD_VOLUME := 0.4
const LOAD_SHAKE := 0.05
const LOAD_RESPONSE := 6.0
const LOW_ONLY := 900.0
const HIGH_ONLY := 1700.0
const PAD_LENGTH := (Tracks.RUN * 2.0 + TAU * Tracks.WHEEL) / Tracks.PADS
const CLANKS_AT_ONCE := 6
const CLANK_VOLUME := Vector2(0.12, 0.4)
const FASTEST_TRACK := 13.0

var clanks_played := 0
var level := 0.0
var strain := 0.0
var _sound: Sound
var _vehicle: Vehicle
var _running := false
var _low: AudioStreamPlayer3D
var _high: AudioStreamPlayer3D
var _tracks: AudioStreamPlayer3D
var _rolled := Vector2(0.0, PAD_LENGTH / 2.0)
var _random := RandomNumberGenerator.new()


func setup(sound: Sound) -> void:
	_sound = sound
	_low = sound.make_player(REACH)
	_high = sound.make_player(REACH)
	_tracks = sound.make_player(REACH)
	_tracks.max_polyphony = CLANKS_AT_ONCE


func start(vehicle: Vehicle) -> void:
	if vehicle != _vehicle:
		_silence()
	_vehicle = vehicle
	_running = true


func stop() -> void:
	_running = false


func is_playing() -> bool:
	return _low.playing


func pitch() -> float:
	return _low.pitch_scale


func volume() -> float:
	return Vector2(_low.volume_linear, _high.volume_linear).length()


func _silence() -> void:
	level = 0.0
	strain = 0.0
	_low.stop()
	_high.stop()


func _physics_process(delta: float) -> void:
	if _vehicle == null or not _sound.is_ready():
		return
	level = move_toward(level, float(_running), delta / FADE_SECONDS)
	if level == 0.0:
		_silence()
		_vehicle = null
		return
	if not _low.playing:
		_start_loops()
	_follow_engine(delta)
	_clatter(delta)


func _start_loops() -> void:
	var streams := SoundMaker.streams()
	var loops: Array[AudioStreamWAV] = streams.engines[_vehicle.engine.fuel]
	_low.stream = loops[0]
	_high.stream = loops[1]
	_tracks.stream = streams.clanks
	_low.play()
	_high.play()


func _follow_engine(delta: float) -> void:
	var engine := _vehicle.engine
	var wanted := clampf(engine.strain(_vehicle.load_dirt), 0.0, 1.0) if _vehicle.throttle > 0.0 else 0.0
	strain = lerpf(strain, wanted, 1.0 - exp(-LOAD_RESPONSE * delta))
	var revs := inverse_lerp(VehicleEngine.IDLE, VehicleEngine.FULL, maxf(engine.rpm, VehicleEngine.IDLE))
	var loudness := level * (lerpf(IDLE_VOLUME, FAST_VOLUME, revs) + LOAD_VOLUME * strain)
	var turn := engine.tone * (1.0 + _random.randf_range(-LOAD_SHAKE, LOAD_SHAKE) * strain)
	var blend := smoothstep(LOW_ONLY, HIGH_ONLY, engine.rpm) * PI / 2.0
	for player: AudioStreamPlayer3D in [_low, _high]:
		player.global_position = _vehicle.global_position + Vector3.UP * HEIGHT
	_low.pitch_scale = turn * engine.rpm / VehicleEngine.IDLE
	_high.pitch_scale = turn * engine.rpm / VehicleEngine.FULL
	_low.volume_linear = loudness * cos(blend)
	_high.volume_linear = loudness * sin(blend)


func _clatter(delta: float) -> void:
	var crawler := _vehicle as Crawler
	if crawler == null:
		return
	var speeds := crawler.track_speeds().abs()
	_rolled += speeds * delta
	var passed := int(_rolled.x >= PAD_LENGTH) + int(_rolled.y >= PAD_LENGTH)
	_rolled = _rolled.posmod(PAD_LENGTH)
	if passed == 0:
		return
	clanks_played += passed
	_tracks.global_position = crawler.global_position
	_tracks.volume_linear = level * lerpf(CLANK_VOLUME.x, CLANK_VOLUME.y, minf(maxf(speeds.x, speeds.y) / FASTEST_TRACK, 1.0))
	_tracks.play()

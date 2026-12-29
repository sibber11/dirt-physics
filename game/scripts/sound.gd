class_name Sound
extends Node3D

const VOICES := 16
const BLAST_REACH := 60.0
const DIRT_REACH := 14.0
const HARDEST_HIT := 1500.0
const FULL_FLOW := 14.0
const POUR_VOLUME := 0.8
const SWELL := 14.0
const FADE := 5.0
const SILENT := 0.02

class Pour:
	var player: AudioStreamPlayer3D
	var dirt := 0.0
	var spot := Vector3.ZERO
	var level := 0.0

var blasts_played := 0
var thuds_played := 0
var crumbles_played := 0
var skipped := 0
var _streams := {}
var _making := -1
var _voices: Array[AudioStreamPlayer3D] = []
var _pours: Array[Pour] = []
var _random := RandomNumberGenerator.new()


func setup(clods: ClodPool) -> void:
	_making = WorkerThreadPool.add_task(SoundMaker.make)
	for i in VOICES:
		_voices.append(make_player(DIRT_REACH))
	for kind in Soil.NAMES.size():
		var pour := Pour.new()
		pour.player = make_player(DIRT_REACH)
		_pours.append(pour)
	clods.struck.connect(_thud)
	clods.shattered.connect(_crumble)
	clods.dusted.connect(shift_dirt)


func _exit_tree() -> void:
	if _making >= 0:
		WorkerThreadPool.wait_for_task_completion(_making)


func is_ready() -> bool:
	return not _streams.is_empty()


func blast(pos: Vector3) -> void:
	if not is_ready():
		return
	var stream: AudioStreamWAV = _streams.sunken_blast if Water.depth_at(pos) > 0.0 else _streams.blast
	blasts_played += int(play(stream, pos, 1.0, _random.randf_range(0.9, 1.08), BLAST_REACH))


func voices_in_use() -> int:
	return _voices.filter(func(voice: AudioStreamPlayer3D) -> bool: return voice.playing).size()


func is_pouring(kind: int) -> bool:
	return _pours[kind].player.playing


func is_quiet() -> bool:
	return voices_in_use() == 0 and not _pours.any(func(pour: Pour) -> bool: return pour.player.playing)


func make_player(reach: float) -> AudioStreamPlayer3D:
	var player := AudioStreamPlayer3D.new()
	player.unit_size = reach
	add_child(player)
	return player


func _thud(pos: Vector3, _normal: Vector3, energy: float, _velocity: Vector3) -> void:
	if not is_ready():
		return
	if Water.depth_at(pos) > 0.0:
		splash(pos, 0.5)
		return
	var hit := sqrt(minf(energy / HARDEST_HIT, 1.0))
	thuds_played += int(play(_streams.thud, pos, lerpf(0.25, 0.9, hit), lerpf(1.35, 0.75, hit) * _random.randf_range(0.93, 1.07), DIRT_REACH))


func _crumble(pos: Vector3, _velocity: Vector3, kind: int) -> void:
	if not is_ready():
		return
	var streams: Array[AudioStreamWAV] = _streams.crumbles
	var pitch := 0.7 if kind == Soil.Kind.WET else 1.0
	crumbles_played += int(play(streams[_random.randi() % streams.size()], pos, 0.5, pitch * _random.randf_range(0.85, 1.15), DIRT_REACH))


func splash(pos: Vector3, volume: float) -> bool:
	return play(_streams.splash, pos, volume, lerpf(1.4, 0.8, minf(volume, 1.0)) * _random.randf_range(0.92, 1.08), DIRT_REACH)


func play(stream: AudioStreamWAV, pos: Vector3, volume: float, pitch: float, reach: float) -> bool:
	var voice := _free_voice(volume)
	if voice == null:
		skipped += 1
		return false
	voice.stream = stream
	voice.global_position = pos
	voice.volume_linear = volume
	voice.pitch_scale = pitch
	voice.unit_size = reach
	voice.play()
	return true


func _free_voice(volume: float) -> AudioStreamPlayer3D:
	var quietest: AudioStreamPlayer3D = null
	for voice in _voices:
		if not voice.playing:
			return voice
		if voice.volume_linear < volume - 0.01 and (quietest == null or voice.volume_linear < quietest.volume_linear):
			quietest = voice
	return quietest


func shift_dirt(pos: Vector3, _velocity: Vector3, dirt: float, kind: int) -> void:
	if Water.depth_at(pos) > 0.0:
		return
	var pour := _pours[kind]
	pour.dirt += dirt
	pour.spot += pos * dirt


func _take_streams() -> void:
	if _making < 0 or not WorkerThreadPool.is_task_completed(_making):
		return
	WorkerThreadPool.wait_for_task_completion(_making)
	_making = -1
	_streams = SoundMaker.streams()
	for kind in _pours.size():
		_pours[kind].player.stream = _streams.pours[kind]


func _physics_process(delta: float) -> void:
	if not is_ready():
		_take_streams()
		return
	for pour in _pours:
		var wanted := sqrt(minf(pour.dirt / delta / FULL_FLOW, 1.0))
		pour.level = lerpf(pour.level, wanted, 1.0 - exp(-(SWELL if wanted > pour.level else FADE) * delta))
		if pour.dirt > 0.0:
			var spot := pour.spot / pour.dirt
			pour.player.global_position = pour.player.global_position.lerp(spot, 0.2) if pour.player.playing else spot
		pour.dirt = 0.0
		pour.spot = Vector3.ZERO
		pour.player.volume_linear = pour.level * POUR_VOLUME
		if pour.level < SILENT:
			pour.player.stop()
		elif not pour.player.playing:
			pour.player.play(_random.randf() * SoundMaker.POUR_SECONDS)

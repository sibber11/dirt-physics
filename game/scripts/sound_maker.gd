class_name SoundMaker
extends RefCounted

const RATE := 22050
const CRUMBLES := 4
const POUR_SECONDS := 2.0
const POURS: Array[Dictionary] = [
	{grains = 420, pitch = Vector2(250, 1400), seconds = 0.014, ring = 0.0, hiss = 0.25, hiss_pitch = 700.0},
	{grains = 150, pitch = Vector2(110, 450), seconds = 0.035, ring = 0.0, hiss = 0.15, hiss_pitch = 260.0},
	{grains = 900, pitch = Vector2(1800, 5000), seconds = 0.004, ring = 0.0, hiss = 0.5, hiss_pitch = 3500.0},
	{grains = 380, pitch = Vector2(1300, 4200), seconds = 0.007, ring = 0.8, hiss = 0.12, hiss_pitch = 1200.0},
]

const CLANKS := 5
const ENGINE_SECONDS := 2.1
const ENGINES := {
	diesel = {cylinders = 6, thump = 78.0, thump_seconds = 0.012, knock = Vector2(500, 2200), knock_seconds = 0.006, knock_level = 0.8, uneven = 0.3},
	petrol = {cylinders = 4, thump = 80.0, thump_seconds = 0.010, knock = Vector2(400, 1100), knock_seconds = 0.005, knock_level = 0.18, uneven = 0.15},
}

const STEPS := 3
const WIND_SECONDS := 6.0

static var _made := {}

var _random := RandomNumberGenerator.new()


static func streams() -> Dictionary:
	return _made


static func make() -> void:
	if _made.is_empty():
		_made = SoundMaker.new()._make_all()


func _make_all() -> Dictionary:
	_random.seed = 11
	var blast := _blast()
	var crumbles: Array[AudioStreamWAV] = []
	for i in CRUMBLES:
		crumbles.append(_stream(_crumble()))
	var pours: Array[AudioStreamWAV] = []
	for kind in POURS.size():
		pours.append(_stream(_pour(POURS[kind]), true))
	return {
		blast = _stream(blast),
		sunken_blast = _stream(_lowpass(_lowpass(blast, 260.0), 260.0)),
		thud = _stream(_thud()),
		crumbles = crumbles,
		pours = pours,
		engines = {diesel = _engine_loops(ENGINES.diesel), petrol = _engine_loops(ENGINES.petrol)},
		clanks = _clanks(),
		steps = _steps(),
		wade = _mix(range(STEPS).map(func(_i: int) -> AudioStreamWAV: return _stream(_splash(0.3, 14)))),
		splash = _stream(_splash(1.3, 110)),
		crash = _stream(_crash()),
		tree_fall = _stream(_tree_fall()),
		tree_landing = _stream(_tree_landing()),
		wind = _stream(_wind(), true),
	}


func _blast() -> PackedFloat32Array:
	var samples := _silence(3.0)
	var body := 0.0
	var rumble := 0.0
	var turn := 0.0
	for i in samples.size():
		var t := float(i) / RATE
		var noise := _random.randf_range(-1.0, 1.0)
		var sweep := exp(-t * 6.0)
		body += (noise - body) * _follow(130.0 + 2200.0 * sweep)
		rumble += (noise - rumble) * _follow(85.0)
		turn += TAU * (30.0 + 65.0 * sweep) / RATE
		var crack := noise * exp(-t * 38.0)
		samples[i] = tanh(crack + body * 4.0 * exp(-t * 4.0) + rumble * 9.0 * exp(-t * 1.6) * minf(1.0, t * 12.0) + sin(turn) * 1.1 * exp(-t * 3.2))
	return samples


func _thud() -> PackedFloat32Array:
	var samples := _silence(0.6)
	var dirt := 0.0
	var turn := 0.0
	for i in samples.size():
		var t := float(i) / RATE
		dirt += (_random.randf_range(-1.0, 1.0) - dirt) * _follow(420.0)
		turn += TAU * (48.0 + 90.0 * exp(-t * 28.0)) / RATE
		samples[i] = sin(turn) * exp(-t * 10.0) + dirt * 3.0 * exp(-t * 18.0)
	return samples


func _crumble() -> PackedFloat32Array:
	var samples := _silence(1.0)
	for i in 90:
		var late := pow(_random.randf(), 2.0)
		_add_grain(samples, late * 0.8, _random.randf_range(200.0, 1800.0), _random.randf_range(0.008, 0.03), pow(_random.randf(), 2.0) * (1.0 - late * 0.7), 0.0)
	return samples


func _pour(soil: Dictionary) -> PackedFloat32Array:
	var samples := _silence(POUR_SECONDS)
	for i in samples.size():
		samples[i] = _random.randf_range(-1.0, 1.0)
	samples = _lowpass(samples, soil.hiss_pitch)
	for i in samples.size():
		samples[i] *= soil.hiss
	var pitch: Vector2 = soil.pitch
	for i in int(soil.grains):
		_add_grain(samples, _random.randf() * POUR_SECONDS, _random.randf_range(pitch.x, pitch.y), soil.seconds * _random.randf_range(0.6, 1.6), pow(_random.randf(), 3.0), soil.ring)
	return samples


func _engine_loops(kind: Dictionary) -> Array[AudioStreamWAV]:
	return [_stream(_engine(kind, VehicleEngine.IDLE), true), _stream(_engine(kind, VehicleEngine.FULL), true)]


func _engine(kind: Dictionary, rpm: float) -> PackedFloat32Array:
	var cycle := 2.0 * 60.0 / rpm
	var samples := _silence(ENGINE_SECONDS)
	var strengths: Array[float] = []
	for i in int(kind.cylinders):
		strengths.append(_random.randf_range(1.0 - kind.uneven, 1.0))
	var knock: Vector2 = kind.knock
	for i in roundi(ENGINE_SECONDS / cycle) * int(kind.cylinders):
		var at: float = i * cycle / kind.cylinders
		var strength: float = strengths[i % strengths.size()] * _random.randf_range(0.9, 1.0)
		_add_grain(samples, at, kind.thump, kind.thump_seconds, strength, 1.0)
		_add_grain(samples, at, _random.randf_range(knock.x, knock.y), kind.knock_seconds, strength * kind.knock_level, 0.0)
	return samples


func _clanks() -> AudioStreamRandomizer:
	return _mix(range(CLANKS).map(func(_i: int) -> AudioStreamWAV: return _stream(_clank())))


func _mix(streams: Array) -> AudioStreamRandomizer:
	var mixed := AudioStreamRandomizer.new()
	mixed.random_pitch = 1.08
	mixed.random_volume_offset_db = 2.0
	for stream: AudioStreamWAV in streams:
		mixed.add_stream(-1, stream)
	return mixed


func _steps() -> Array[AudioStreamRandomizer]:
	var steps: Array[AudioStreamRandomizer] = []
	for soil in POURS:
		steps.append(_mix(range(STEPS).map(func(_i: int) -> AudioStreamWAV: return _stream(_step(soil)))))
	return steps


func _step(soil: Dictionary) -> PackedFloat32Array:
	var samples := _silence(0.32)
	var pitch: Vector2 = soil.pitch
	_add_grain(samples, 0.0, 85.0, 0.014, 0.5, 1.0)
	for i in 26:
		var at := _random.randf() * 0.13
		_add_grain(samples, at, _random.randf_range(pitch.x, pitch.y), soil.seconds * 0.7, _random.randf_range(0.2, 0.7) * (1.0 - at * 5.0), soil.ring)
	return samples


func _splash(seconds: float, bubbles: int) -> PackedFloat32Array:
	var samples := _silence(seconds)
	var spray := 0.0
	var body := 0.0
	for i in samples.size():
		var t := float(i) / samples.size()
		var noise := _random.randf_range(-1.0, 1.0)
		spray += (noise - spray) * _follow(lerpf(3200.0, 900.0, t))
		body += (noise - body) * _follow(320.0)
		samples[i] = (spray * exp(-t * 6.0) + body * 2.5 * exp(-t * 9.0)) * minf(1.0, t * 40.0)
	for i in bubbles:
		var late := _random.randf()
		_add_grain(samples, late * seconds * 0.7, _random.randf_range(350.0, 1500.0), _random.randf_range(0.006, 0.018), 0.3 * (1.0 - late), 1.0)
	return samples


func _crash() -> PackedFloat32Array:
	var samples := _silence(0.9)
	_add_grain(samples, 0.0, 70.0, 0.05, 1.0, 1.0)
	_add_grain(samples, 0.0, 900.0, 0.02, 1.0, 0.0)
	for overtone: float in [1.0, 1.62, 2.41, 3.83, 5.17]:
		_add_grain(samples, 0.0, 185.0 * overtone, 0.13 / sqrt(overtone), 0.45 / overtone, 1.0)
	for i in 14:
		var late := pow(_random.randf(), 1.5)
		_add_grain(samples, 0.03 + late * 0.35, _random.randf_range(700.0, 2600.0), 0.012, 0.25 * (1.0 - late), 0.6)
	return samples


func _tree_fall() -> PackedFloat32Array:
	var samples := _silence(1.7)
	for i in 9:
		_add_grain(samples, 0.12 * pow(_random.randf(), 2.0), _random.randf_range(900.0, 3000.0), 0.006, _random.randf_range(0.5, 1.0), 0.0)
	_add_grain(samples, 0.0, 160.0, 0.03, 0.6, 1.0)
	var at := 0.2
	while at < 1.3:
		_add_grain(samples, at, _random.randf_range(380.0, 520.0), 0.007, 0.35 * sin(PI * (at - 0.2) / 1.1), 0.7)
		at += _random.randf_range(0.014, 0.03)
	return samples


func _tree_landing() -> PackedFloat32Array:
	var samples := _silence(1.2)
	var leaves := 0.0
	var slow := 0.0
	for i in samples.size():
		var t := float(i) / RATE
		var noise := _random.randf_range(-1.0, 1.0)
		leaves += (noise - leaves) * _follow(4200.0)
		slow += (noise - slow) * _follow(1100.0)
		samples[i] = (leaves - slow) * 0.7 * exp(-t * 5.0) * minf(1.0, t * 60.0)
	_add_grain(samples, 0.0, 62.0, 0.06, 1.0, 1.0)
	for i in 12:
		_add_grain(samples, _random.randf() * 0.4, _random.randf_range(700.0, 2400.0), 0.005, _random.randf_range(0.1, 0.45), 0.0)
	return samples


func _wind() -> PackedFloat32Array:
	var samples := _silence(WIND_SECONDS)
	for i in samples.size():
		samples[i] = _random.randf_range(-1.0, 1.0)
	var deep := _lowpass(_lowpass(samples, 420.0), 420.0)
	var rumble := _lowpass(deep, 90.0)
	for i in samples.size():
		var turn := TAU * i / samples.size()
		samples[i] = (deep[i] - rumble[i]) * (1.0 + 0.3 * sin(turn * 2.0) + 0.2 * sin(turn * 5.0 + 1.0))
	return samples


func _clank() -> PackedFloat32Array:
	var samples := _silence(0.16)
	var base := _random.randf_range(430.0, 620.0)
	for overtone: float in [1.0, 2.76, 5.4]:
		_add_grain(samples, 0.0, base * overtone, 0.022 / sqrt(overtone), 0.6 / overtone, 1.0)
	_add_grain(samples, 0.0, 2400.0, 0.004, 0.7, 0.0)
	_add_grain(samples, 0.03, 1500.0, 0.006, 0.3, 0.0)
	return samples


func _add_grain(samples: PackedFloat32Array, at: float, pitch: float, seconds: float, loudness: float, ring: float) -> void:
	var start := int(at * RATE)
	var count := int(seconds * 5.0 * RATE)
	var follow := _follow(pitch)
	var slow := _follow(pitch * 0.4)
	var fade := exp(-1.0 / (seconds * RATE))
	var high := 0.0
	var low := 0.0
	var level := loudness
	for i in count:
		var noise := _random.randf_range(-1.0, 1.0)
		high += (noise - high) * follow
		low += (noise - low) * slow
		var at_sample := (start + i) % samples.size()
		samples[at_sample] += lerpf((high - low) * 2.0, sin(TAU * pitch * i / RATE), ring) * level * minf(1.0, i / 12.0)
		level *= fade


func _lowpass(samples: PackedFloat32Array, pitch: float) -> PackedFloat32Array:
	var smooth := samples.duplicate()
	var follow := _follow(pitch)
	var value := 0.0
	for lap in 2:
		for i in samples.size():
			value += (samples[i] - value) * follow
			smooth[i] = value
	return smooth


func _follow(pitch: float) -> float:
	return 1.0 - exp(-TAU * pitch / RATE)


func _silence(seconds: float) -> PackedFloat32Array:
	var samples := PackedFloat32Array()
	samples.resize(int(seconds * RATE))
	return samples


func _stream(samples: PackedFloat32Array, loops := false) -> AudioStreamWAV:
	var loudest := 0.001
	for sample in samples:
		loudest = maxf(loudest, absf(sample))
	var fade := 0 if loops else RATE / 20
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in samples.size():
		var ending := 1.0 if loops else minf(1.0, float(samples.size() - 1 - i) / fade)
		data.encode_s16(i * 2, roundi(samples[i] / loudest * ending * 0.9 * 32767.0))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = RATE
	stream.data = data
	if loops:
		stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		stream.loop_end = samples.size()
	return stream

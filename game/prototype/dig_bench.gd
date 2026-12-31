extends SceneTree

const LOWER := 35
const CUT := 150
const DIG := 300
const BACK := 170
const STEER := 0.15
const REST := 300

var _main: Node3D
var _shots := ""
var _seconds := 20
var _times: Array[float] = []
var _hidden := 0
var _most_awake := 0
var _slowest := INF
var _highest := 0.0
var _cut := 0.0


func _initialize() -> void:
	seed(1)
	var arguments := OS.get_cmdline_user_args()
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_ALWAYS_ON_TOP, true)
	_main = load("res://prototype/gpu_clods.tscn").instantiate()
	_main.has_driver = false
	if arguments.size() > 0:
		_seconds = int(arguments[0])
	if arguments.size() > 2:
		_main.limits = Vector2i(int(arguments[1]), int(arguments[2]))
	_shots = arguments[3] if arguments.size() > 3 else ""
	root.add_child(_main)
	_run()


func _run() -> void:
	var dozer: ProtoDozer = _main.dozer
	dozer.engine.shift(1)
	await _frames(60)
	var before := _dirt()
	_times.clear()
	print("limits %s" % _main.limits)
	var rounds := 0
	for frame in _seconds * 60:
		var at := frame % (DIG + BACK)
		dozer.throttle = 1.0 if at < DIG else -1.0
		dozer.steer = STEER if at >= DIG else 0.0
		dozer.lift = _lift_at(at)
		if at > 90 and at < DIG:
			_slowest = minf(_slowest, dozer.forward_speed())
		if at == DIG - 1:
			rounds += 1
			_tell("round %d" % rounds)
			for place: Vector4 in _main.clods.read_positions():
				_highest = maxf(_highest, place.y - _main.ground.start_height(Vector2(place.x, place.z)))
			await _shot("dug%d" % rounds)
		await _frames(1)
	_report("digging")
	dozer.throttle = 0.0
	dozer.lift = 0.0
	_times.clear()
	await _frames(REST)
	_report("resting")
	_tell("at the end")
	await _shot("rested")
	var after := _dirt()
	print("highest clod %.1f above the old ground   slowest push %.2f   deepest cut %.1f   dirt off by %.3f, %.3f%% of what was dug" % [_highest, _slowest, _main.ground.dug_depth(), after - before, 100.0 * absf(after - before) / maxf(1.0, _cut)])
	quit()


func _lift_at(at: int) -> float:
	if at < LOWER:
		return -1.0
	return 0.0 if at < CUT else 1.0 if at < CUT + LOWER or at >= DIG else 0.0


func _frames(count: int) -> void:
	for i in count:
		var from := Time.get_ticks_usec()
		await process_frame
		_times.append((Time.get_ticks_usec() - from) / 1000.0)
		_hidden += int(not DisplayServer.window_can_draw())
		_most_awake = maxi(_most_awake, _main.clods.awake)
		_cut += _main.clods.cut_firm + _main.clods.cut_loose


func _dirt() -> float:
	return _main.ground.dirt() + _main.clods.dirt()


func _tell(label: String) -> void:
	var dozer: ProtoDozer = _main.dozer
	print("   %-10s clods %d   awake %d   moving %d   lost %d   speed %.2f   rpm %.0f   load %.1f   at %s   cut so far %.1f" % [label, _main.clods.live, _main.clods.awake,
		_main.clods.moving, _main.clods.lost, dozer.forward_speed(), dozer.engine.rpm, dozer.load_dirt, dozer.position.snappedf(0.1), _cut])


func _report(label: String) -> void:
	var sorted := _times.duplicate()
	sorted.sort()
	var last := sorted.size() - 1
	print("%s: frame median %.2f ms  p95 %.2f  worst %.2f   most awake %d%s" % [label, sorted[last / 2], sorted[int(last * 0.95)], sorted[last], _most_awake,
		"   INVALID: window hidden for %d frames" % _hidden if _hidden > 0 else ""])


func _shot(label: String) -> void:
	if _shots != "":
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(_shots.path_join(label + ".png"))

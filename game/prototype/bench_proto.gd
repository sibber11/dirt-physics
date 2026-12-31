extends SceneTree

const SETTLE := 240
const APPROACH := 60
const PUSH := 420
const REVERSE := 150

var _main: Node3D
var _shots := ""


func _initialize() -> void:
	seed(1)
	var arguments := OS.get_cmdline_user_args()
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_ALWAYS_ON_TOP, true)
	_main = load("res://prototype/gpu_clods.tscn").instantiate()
	var clods := int(arguments[0]) if arguments.size() > 0 else 100000
	_main.limits = Vector2i(clods, clods)
	_main.pile_count = clods
	_main.is_flat = true
	_shots = arguments[1] if arguments.size() > 1 else ""
	_main.has_driver = false
	_main.clods.settles = false
	root.add_child(_main)
	_run()


func _run() -> void:
	await process_frame
	print("%d clods" % _main.clods.live)
	var dozer: ProtoDozer = _main.dozer
	dozer.blade_setting = 0.0
	await _stage("settle", SETTLE)
	var before: PackedVector4Array = _main.clods.read_positions()
	await _stage("rest", APPROACH)
	_describe("settled pile")
	await _shot("settled")
	dozer.throttle = 1.0
	await _stage("push", PUSH)
	_describe("after push")
	await _shot("pushed")
	dozer.throttle = -1.0
	await _stage("reverse", REVERSE)
	await _shot("reversed")
	print("clods at the start %d, at the end %d" % [before.size(), _main.clods.read_positions().size()])
	quit()


func _stage(label: String, frames: int) -> void:
	var times: Array[float] = []
	var hidden := 0
	var last := Time.get_ticks_usec()
	for i in frames:
		await process_frame
		var now := Time.get_ticks_usec()
		times.append((now - last) / 1000.0)
		last = now
		hidden += int(not DisplayServer.window_can_draw())
		if i % 60 == 59 and label != "settle":
			var dozer: ProtoDozer = _main.dozer
			print("   %s %.0f s   speed %5.2f   rpm %4.0f   load %5.1f   awake %d   moving %d   z %.1f" % [label, (i + 1) / 60.0, dozer.forward_speed(), dozer.engine.rpm, dozer.load_dirt, _main.clods.awake, _main.clods.moving, dozer.position.z])
	times.sort()
	print("%-8s frame median %5.2f ms  p95 %5.2f  worst %5.2f   over 16.7 ms: %d of %d   lost %d%s" % [label,
		_at(times, 0.5), _at(times, 0.95), times[-1], times.filter(func(t: float) -> bool: return t > 16.7).size(), frames,
		_main.clods.lost, "   INVALID: window hidden for %d frames" % hidden if hidden > 0 else ""])


static func _at(sorted: Array[float], share: float) -> float:
	return sorted[int((sorted.size() - 1) * share)]


func _describe(label: String) -> void:
	var places: PackedVector4Array = _main.clods.read_positions()
	var into: Transform3D = _main.dozer._blade_frame().affine_inverse()
	var tallest := 0.0
	var broken := 0
	var in_steel := 0
	for place in places:
		var at := Vector3(place.x, place.y, place.z)
		if not at.is_finite() or place.y < 0.0:
			broken += 1
			continue
		tallest = maxf(tallest, place.y)
		var q := into * at
		in_steel += int(absf(q.x) < 3.6 and q.y > 0.1 and q.y < 3.0 and absf(q.z - 0.2) < 0.3)
	print("   %s: tallest %.1f, broken %d, inside the blade %d" % [label, tallest, broken, in_steel])


func _shot(label: String) -> void:
	if _shots != "":
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(_shots.path_join(label + ".png"))

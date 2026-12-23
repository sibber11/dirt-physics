extends SceneTree
## Run: Godot --path game -s tests/bench.gd -- [folder for screenshots]
## Prints frame times for idle, one blast and ten blasts with vsync off.

var main: Node3D
var shots := ""


func _initialize() -> void:
	seed(1)
	var args := OS.get_cmdline_user_args()
	shots = args[0] if args.size() > 0 else ""
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	# A fully covered window may stop drawing and stall the run, so give up after a while.
	create_timer(55.0).timeout.connect(func():
		print("TIMED OUT, window drawable: ", DisplayServer.window_can_draw())
		quit(1))
	_run()


func shot(label: String) -> void:
	if shots != "":
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(shots.path_join(label + ".png"))


func measure(label: String, seconds: float) -> void:
	var times: Array[float] = []
	var hidden := 0
	var start := Time.get_ticks_usec()
	var last := start
	while Time.get_ticks_usec() - start < seconds * 1e6:
		await process_frame
		hidden += int(not DisplayServer.window_can_draw())
		var now := Time.get_ticks_usec()
		times.append((now - last) / 1000.0)
		last = now
	times.sort()
	var total: float = times.reduce(func(a, b): return a + b, 0.0)
	print("%-14s avg %5.2f ms  p99 %5.2f ms  worst %5.2f ms  frames over 16.7ms: %d / %d" % [label, total / times.size(), times[int(times.size() * 0.99)], times[-1], times.filter(func(t): return t > 16.7).size(), times.size()])
	if hidden > 0:
		print("  INVALID: window was hidden for %d frames" % hidden)


func blast_at(x: float, z: float) -> void:
	main.blast(main.terrain.raycast_down(Vector3(x, 31, z), 62.0).position)


func _run() -> void:
	main = load("res://main.tscn").instantiate()
	main.flying = true
	root.add_child(main)
	# Keep the camera on the blasts even if the mouse or keyboard is used.
	main.set_process_unhandled_input(false)
	await create_timer(1.0).timeout
	var view: Transform3D = main.camera.transform
	process_frame.connect(func(): main.camera.transform = view)
	while not main.terrain.is_ready():
		await process_frame
	await create_timer(1.0).timeout
	print("GPU: ", RenderingServer.get_video_adapter_name(), "  window: ", root.size)
	# Saving a screenshot stalls the game, so none are taken while measuring.
	print("camera at ", main.camera.global_position)
	await measure("idle", 3.0)
	blast_at(0, 0)
	await measure("first blast", 6.0)
	blast_at(14, 0)
	await measure("later blast", 6.0)
	main.stress_test()
	await measure("ten blasts", 10.0)
	await shot("1_settled")
	blast_at(-12, 6)
	await create_timer(0.35).timeout
	await shot("2_blast")
	await create_timer(1.0).timeout
	await shot("3_landing")
	print("merged %d lost %d live %d" % [main.clods.merged, main.clods.lost, main.clods.live.size()])
	quit()

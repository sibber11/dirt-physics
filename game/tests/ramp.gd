extends "res://tests/behaviour.gd"
## How many live clods physics can carry: Godot --headless --path game -s tests/ramp.gd -- 1000
func _run() -> void:
	var count := int(OS.get_cmdline_user_args()[0])
	ProjectSettings.set_setting("dirt/clod_limit", count)
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	for i in 5: await physics_frame
	while not main.terrain.is_ready(): await physics_frame
	# Drop everything at once over a wide area, then time whole physics steps until it settles.
	for clod in main.clods.take(count):
		main.clods.launch(clod, Vector3(randf_range(-40, 40), randf_range(14, 24), randf_range(-40, 40)), Vector3(randfn(0, 5), 0, randfn(0, 5)))
	var line := "%d clods, worst step each second (ms):" % count
	for s in 7:
		await create_timer(1.0).timeout
		line += " %.1f" % (Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0)
	print(line, "  left ", main.clods.live.size(), " lost ", main.clods.lost)
	quit()

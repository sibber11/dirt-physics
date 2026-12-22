extends "res://tests/behaviour.gd"
## Cost of the blast call itself, and of the frames right after it (headless, so no drawing).
func _run() -> void:
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	for i in 5: await physics_frame
	while not main.terrain.is_ready(): await physics_frame
	await create_timer(1.5).timeout
	for n in 4:
		var at := ground(n * 18 - 27, 0)
		var before: int = main.clods.launched
		var t := Time.get_ticks_usec()
		main.terrain.carve(ground(n * 18 - 27, 50), 7.0)
		var carve := (Time.get_ticks_usec() - t) / 1000.0
		t = Time.get_ticks_usec()
		main.blast(at)
		var call_ms := (Time.get_ticks_usec() - t) / 1000.0
		var worst := 0.0
		for i in 8:
			t = Time.get_ticks_usec()
			main.clods._physics_process(0.0)
			worst = maxf(worst, (Time.get_ticks_usec() - t) / 1000.0)
			await physics_frame
		var count: int = main.clods.launched - before
		await create_timer(2.0).timeout
		var step := Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
		await settle()
		print("blast %d: %d clods, call %.1f ms (carving alone %.1f ms), worst launch tick %.1f ms, worst physics step later %.1f ms" % [n + 1, count, call_ms, carve, worst, step])
	quit()

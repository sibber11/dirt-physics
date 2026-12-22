extends SceneTree
## Script cost of digging: Godot --headless --path game -s tests/dozer_cost.gd


func _initialize() -> void:
	seed(1)
	var main: Node3D = load("res://main.tscn").instantiate()
	root.add_child(main)
	for i in 5:
		await physics_frame
	while not main.terrain.is_ready():
		await physics_frame
	var d: Dozer = main.dozer
	for i in 60:
		await physics_frame
	d.set_physics_process(false)
	main.clods.set_physics_process(false)
	d.blade_setting = Dozer.LOWERED
	d.throttle = 1.0
	var parts := {"drive": [], "blade": [], "dig": [], "carried": [], "clods": [], "whole step": []}
	for i in 420:
		await physics_frame
		d._tick += 1
		var box := AABB(Vector3(-4, -1, -5.5), Vector3(8, 5.5, 5.7))
		for part: Array in [["drive", d._drive], ["blade", d._move_blade.bind(1.0 / 60.0)], ["dig", d._dig],
				["carried", func(): d.load_dirt = main.clods.carried(d._blade_frame(), box, true)],
				["clods", main.clods._physics_process.bind(1.0 / 60.0)]]:
			var t := Time.get_ticks_usec()
			part[1].call()
			parts[part[0]].append((Time.get_ticks_usec() - t) / 1000.0)
		# The engine reports the worst step of each second. The first one includes starting up.
		if i > 60 and i % 60 == 30:
			parts["whole step"].append(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0)
	for part: String in parts:
		var times: Array = parts[part]
		times.sort()
		print("%-10s avg %.2f ms  p95 %.2f  worst %.2f" % [part, times.reduce(func(a, b): return a + b) / times.size(), times[int(times.size() * 0.95)], times[-1]])
	print("whole step holds the worst step of each second")
	print("live clods at the end %d, load %.1f" % [main.clods.live.size(), d.load_dirt])
	quit()

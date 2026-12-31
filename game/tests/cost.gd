extends "res://tests/behaviour.gd"
## Time per tick, drawing included: Godot --path game --fixed-fps 60 --disable-vsync -s tests/cost.gd


func measure(label: String, count: int) -> void:
	var times: Array[float] = []
	var last := Time.get_ticks_usec()
	for i in count:
		await physics_frame
		main.gpu_dirt.read_positions()
		var now := Time.get_ticks_usec()
		times.append((now - last) / 1000.0)
		last = now
	times.sort()
	print("%-16s median %.2f ms  p95 %.2f  p99 %.2f  worst %.2f   %d clods, %d awake" % [label, times[count / 2], times[int(count * 0.95)], times[int(count * 0.99)], times[-1], main.gpu_dirt.live, main.gpu_dirt.awake])


func _run() -> void:
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	main.gpu_dirt.pauses_when_hidden = false
	while not main.terrain.is_ready():
		await physics_frame
	await ticks(60)
	await measure("standing", 300)
	await park(-30, 25, Vector3.FORWARD, Dozer.LOWERED)
	await place(main.loader, 0, 30, Vector3.FORWARD)
	main.loader.bucket_setting = Loader.LOWERED
	main.dozer.engine.shift(1)
	main.dozer.throttle = 1.0
	main.loader.throttle = 0.6
	main.truck.throttle = 0.5
	main.truck.steer = 0.4
	await measure("three at work", 600)
	main.stress_test()
	await measure("ten blasts", 300)
	await measure("after them", 300)
	quit()

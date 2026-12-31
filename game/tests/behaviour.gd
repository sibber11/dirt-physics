extends SceneTree
## Run one scenario: Godot --headless --path game -s tests/behaviour.gd -- single [seed]
## Scenarios: single, escape, repeat, chain, stress, drive, push, fill, tumble, limit, starved, controls, gears, map, cliff, trees, grass, water, shrubs, truck, haul, catch, loader, scoop, serve, player, onfoot, cut, ram, raised, landing, heap, hung, soft, roll, soils, sandpit, jeep, dust, sound, engine, world, slide. tests/run_all.sh runs them all.
## Those that dig or blast need the GPU, so run them without --headless; the window stays minimized.

var failures := 0
var main: Node3D
var held: Dictionary[Key, bool] = {}


func _initialize() -> void:
	if DisplayServer.get_name() != "headless":
		root.set_flag(Window.FLAG_NO_FOCUS, true)
		root.mode = Window.MODE_MINIMIZED
		process_frame.connect(func() -> void: RenderingServer.force_draw(false))
		root.focus_exited.connect(hold_keys, CONNECT_DEFERRED)
	var args := OS.get_cmdline_user_args()
	seed(int(args[1]) if args.size() > 1 else 1)
	_run()


func check(ok: bool, what: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + what)
	failures += int(not ok)


func ground(x: float, z: float) -> Vector3:
	for nudge: float in [0.0, 0.003]:
		var hit: Dictionary = main.terrain.raycast_down(Vector3(x + nudge, 31, z + nudge), 62.0)
		if not hit.is_empty():
			return hit.position
	return Vector3(x, -99, z)


func add_hump(at: Vector3, radius: float) -> void:
	for cell in DirtTerrain.cells_near(at, radius * 1.7):
		var away := (DirtTerrain.place_of(cell) - Vector2(at.x, at.z)).length()
		if away < radius * 1.7:
			raise_to(cell, at.y - radius * 0.7 + sqrt(radius * radius * 2.89 - away * away))
	main.terrain.changed.emit(at, radius * 1.55)


func raise_to(cell: int, height: float) -> void:
	main.terrain.edit(cell, Vector2(maxf(0.0, height - main.terrain.top(cell)), 0.0))


func raise_kind(x: int, z: int, kind: int) -> void:
	for side_z in 2:
		for side_x in 2:
			main.terrain.edit(DirtTerrain.cell_at(x + side_x * DirtTerrain.CELL, z + side_z * DirtTerrain.CELL), Vector2.ZERO, kind)


func raise_box(from: Vector3, to: Vector3) -> void:
	for cell in main.terrain.cells.size():
		var at := DirtTerrain.place_of(cell)
		if at.x >= from.x and at.x <= to.x and at.y >= from.z and at.y <= to.z:
			raise_to(cell, to.y)


func clods_made() -> int:
	return main.gpu_dirt.live if main.gpu_dirt != null else 0


func is_ground_still() -> bool:
	return not main.terrain.has_gpu or (main.terrain.is_settled() and not main.gpu_dirt.is_ground_moving and main.gpu_dirt.moving == 0)


func settle(limit := 20.0) -> float:
	var t := 0.0
	while not is_ground_still() and t < limit:
		await physics_frame
		t += 1.0 / 60.0
	for i in 40:
		await physics_frame
	return t


func _run() -> void:
	main = load("res://main.tscn").instantiate()
	if OS.get_cmdline_user_args().has("starved"):
		main.clod_limits = Vector2i(400, 400)
	root.add_child(main)
	await process_frame
	if main.gpu_dirt != null:
		main.gpu_dirt.pauses_when_hidden = false
	var waited := 0
	while waited < 1200 and not (waited > 5 and main.terrain.is_ready()):
		await physics_frame
		waited += 1
	check(main.terrain.is_ready(), "terrain ready after %d ticks" % waited)
	check(ProjectSettings.get_setting("physics/3d/physics_engine") == "Jolt Physics", "Jolt selected")

	var args := OS.get_cmdline_user_args()
	await call("_test_" + (args[0] if args.size() > 0 else "single"))
	if main.gpu_dirt != null:
		check(main.gpu_dirt.lost == 0, "lost %d clods" % main.gpu_dirt.lost)
	print("FAILURES: %d" % failures)
	quit(failures)


func _test_single() -> void:
	var spot := ground(0, 0)
	main.blast(spot)
	await ticks(2)
	var after := all_dirt()
	var clods: int = main.gpu_dirt.live
	check(clods > 1000, "the blast broke the ground into %d clods" % clods)
	var highest := -INF
	var furthest := 0.0
	for i in 40:
		await ticks(3)
		for clod: Vector4 in main.gpu_dirt.read_positions():
			highest = maxf(highest, clod.y - WorldMap.height_at(clod.x, clod.z))
			furthest = maxf(furthest, Vector2(clod.x - spot.x, clod.z - spot.z).length())
	check(highest < 1.5, "the highest clod rose %.1f above the old ground" % highest)
	check(furthest < main.CRATER_RADIUS * 1.35, "all of them stayed in the crater, furthest %.1f" % furthest)
	check(ground(0, 0).y < spot.y - 4.0, "crater %.1f deep" % (spot.y - ground(0, 0).y))
	check(main.gpu_dirt.moving < clods / 20, "at rest after 2 s, %d of %d clods still moving" % [main.gpu_dirt.moving, clods])
	await settle()
	check(absf(all_dirt() - after) < 0.1 and main.gpu_dirt.lost == 0, "no dirt lost, off by %.3f" % (all_dirt() - after))


func _test_escape() -> void:
	var stuck := []
	for hole in 2:
		var spot := ground(-20 + hole * 24, 4 - hole * 10)
		main.blast(spot)
		await settle()
		for i in 8:
			var angle := (i + hole * 0.5) * TAU / 8.0
			await stand(spot.x, spot.z)
			await walk_for(420, Vector3(sin(angle), 0, cos(angle)))
			main.player.walk = Vector3.ZERO
			var pos: Vector3 = main.player.global_position
			if Vector2(pos.x - spot.x, pos.z - spot.z).length() < main.CRATER_RADIUS * 1.3:
				stuck.append([hole, i, snappedf(pos.y - spot.y, 0.1)])
	check(stuck.is_empty(), "the player walks out of 2 craters in 16 directions, stuck: %s" % [stuck])


func _test_repeat() -> void:
	for i in 6:
		main.blast(ground(randf_range(-4, 4), randf_range(-4, 4)))
		await ticks(20)
		await settle()
	check(ground(0, 0).y > DirtTerrain.BEDROCK - 3.0, "bedrock holds at %.1f" % ground(0, 0).y)


func _test_chain() -> void:
	main.place_dynamite(ground(20, 0))
	main.place_dynamite(ground(26, 0))
	for i in 60:
		await physics_frame
	main._sticks.get_child(0).detonate()
	for i in 30:
		await physics_frame
	check(main._sticks.get_child_count() == 0 and main.gpu_dirt.live > 2500, "one stick set off the other")
	await settle()


func _test_stress() -> void:
	var start := Time.get_ticks_usec()
	main.stress_test()
	print("INFO  ten blasts take %.0f ms to set off" % ((Time.get_ticks_usec() - start) / 1000.0))
	await ticks(20)
	var after := all_dirt()
	check(main.gpu_dirt.live > 10000 and main.gpu_dirt.live <= main.clod_limits.x, "ten blasts, %d clods" % main.gpu_dirt.live)
	await settle()
	check(absf(all_dirt() - after) < 0.5 and main.gpu_dirt.lost == 0, "no dirt lost, off by %.3f" % (all_dirt() - after))


func volume(from: Vector3i, size: Vector3i) -> float:
	var area := Rect2(from.x, from.z, size.x, size.z)
	var total := 0.0
	for cell in main.terrain.cells.size():
		if area.has_point(DirtTerrain.place_of(cell)):
			var here: Vector2 = main.terrain.cells[cell]
			total += (here.x + here.y * DirtTerrain.LOOSE_FILL - from.y) * DirtTerrain.CELL_AREA
	return total


func ticks(count: int) -> void:
	for i in count:
		await physics_frame


## Parks the dozer at a spot, facing a direction, with the blade at a height.
func park(x: float, z: float, facing: Vector3, blade: float) -> void:
	var d: Dozer = main.dozer
	d.blade_setting = 1.5
	await place(d, x, z, facing)
	d.blade_setting = blade
	await ticks(40)


func place(d: Vehicle, x: float, z: float, facing: Vector3) -> void:
	d.throttle = 0.0
	d.steer = 0.0
	d.global_transform = Transform3D(Basis.looking_at(facing), ground(x, z) + Vector3.UP * 2.0)
	d.flip_upright()
	await ticks(60)


func _test_drive() -> void:
	var d: Dozer = main.dozer
	await park(0, 30, Vector3.FORWARD, 1.5)
	var rest := d.global_position
	await ticks(120)
	check(d.global_position.distance_to(rest) < 0.15, "parked, drifted %.3f in 2 s" % d.global_position.distance_to(rest))
	var before := volume(Vector3i(-20, -25, -40), Vector3i(40, 45, 80))
	d.throttle = 1.0
	var fastest := 0.0
	var shake := 0.0
	var airborne := 0
	var gap := 0.0
	var last := d.linear_velocity.y
	for i in 300:
		await physics_frame
		fastest = maxf(fastest, d.forward_speed())
		shake = maxf(shake, absf(d.linear_velocity.y - last))
		last = d.linear_velocity.y
		airborne += int(d.grounded < 3)
		gap = maxf(gap, absf(d.global_position.y - ground(d.global_position.x, d.global_position.z).y))
	check(fastest > 7.0 and fastest < 10.0, "top speed %.1f" % fastest)
	check(d.global_position.z < rest.z - 30.0, "drove %.1f forward" % (rest.z - d.global_position.z))
	check(shake < 1.5 and airborne < 20 and gap < 1.0, "smooth ride: jolt %.2f, ticks off the ground %d, height error %.2f" % [shake, airborne, gap])
	var heading := d.forward()
	d.throttle = 0.0
	await ticks(60)
	d.steer = 1.0
	await ticks(60)
	check(heading.cross(d.forward()).y < -0.4, "turned right on the spot by %.0f degrees" % rad_to_deg(heading.angle_to(d.forward())))
	d.steer = 0.0
	d.throttle = -1.0
	await ticks(60)
	check(d.forward_speed() < -4.0, "reverses at %.1f" % -d.forward_speed())
	d.throttle = 0.0
	check(absf(volume(Vector3i(-20, -25, -40), Vector3i(40, 45, 80)) - before) < 1.0 and clods_made() == 0, "raised blade leaves the ground alone")
	d.global_position = Vector3(84, ground(84, 0).y + 1.0, 0)
	d.global_basis = Basis.looking_at(Vector3.RIGHT)
	d.throttle = 1.0
	await ticks(240)
	check(d.global_position.x < 92.0 and d.global_position.y > -20.0, "stopped at the arena edge, x %.1f" % d.global_position.x)
	d.throttle = 0.0


func all_dirt() -> float:
	return main.gpu_dirt.ground_dirt() + main.gpu_dirt.dirt() + dirt_waiting()


func _test_push() -> void:
	var d: Dozer = main.dozer
	await park(0, 25, Vector3.FORWARD, Dozer.LOWERED)
	var before := all_dirt()
	var start_z := d.global_position.z
	var peak_load := 0.0
	var tilt := 0.0
	var slowest := INF
	d.engine.shift(1)
	d.throttle = 1.0
	for i in 720:
		await physics_frame
		peak_load = maxf(peak_load, d.load_dirt)
		tilt = maxf(tilt, rad_to_deg(d.global_basis.y.angle_to(Vector3.UP)))
		if i > 60:
			slowest = minf(slowest, d.forward_speed())
	var end := d.global_position
	print("INFO  clods %d, awake %d, tilt %.0f, slowest %.1f, peak load %.1f" % [main.gpu_dirt.live, main.gpu_dirt.awake, tilt, slowest, peak_load])
	check(start_z - end.z > 20.0 and slowest > 0.2, "pushed %.1f units ahead, slowest %.1f" % [start_z - end.z, slowest])
	check(not d.engine.is_bogged(), "first gear did not bog down")
	check(peak_load > 5.0, "pile in front of the blade reached %.1f dirt" % peak_load)
	check(main.gpu_dirt.live > 500, "%d clods in the pile" % main.gpu_dirt.live)
	d.throttle = -1.0
	await ticks(150)
	d.throttle = 0.0
	await ticks(30)
	var parked_at: float = d.cut_dirt
	await settle()
	check(d.cut_dirt == parked_at, "parked with the blade down, digs nothing")
	var depth := 0.0
	for x in 7: for z in 25:
		depth += (WorldMap.height_at(x - 3, z - 8) - ground(x - 3, z - 8).y) / 175.0
	check(depth > 0.3 and depth < 1.05, "trench %.2f deep on average after one pass" % depth)
	var off := all_dirt() - before
	check(absf(off) < 0.01 * d.cut_dirt * Dozer.VOLUME_PER_DIRT and main.gpu_dirt.lost == 0, "cut %.1f dirt, off by %.3f, %d lost" % [d.cut_dirt, off / Dozer.VOLUME_PER_DIRT, main.gpu_dirt.lost])
	var ridge := -INF
	for z in 24: for x in range(-5, 6):
		var at := Vector2(end.x + x, end.z - 4.0 - z * 0.5)
		ridge = maxf(ridge, ground(at.x, at.y).y - WorldMap.height_at(at.x, at.y))
	print("INFO  settled ground %.1f high, %d clods left" % [ridge, main.gpu_dirt.live])
	for clod: Vector4 in main.gpu_dirt.read_positions():
		ridge = maxf(ridge, clod.y + clod.w - WorldMap.height_at(clod.x, clod.z))
	check(ridge > 1.0, "left a pile %.1f above the old ground" % ridge)


## A steep bank across the way of a vehicle.
func build_bank(v: Vehicle, distance: float) -> void:
	var at := Vector3i((v.global_position + v.forward() * distance).round())
	raise_box(at - Vector3i(9, 6, 5), at + Vector3i(9, 9, 5))
	await ticks(60)


func alone_in_air(clods: PackedVector4Array) -> int:
	var crowd: Dictionary[Vector3i, int] = {}
	for clod in clods:
		var cell := Vector3i(Vector3(clod.x, clod.y, clod.z).floor())
		crowd[cell] = crowd.get(cell, 0) + 1
	var alone := 0
	for clod in clods:
		if clod.y - ground(clod.x, clod.z).y < 1.0:
			continue
		var cell := Vector3i(Vector3(clod.x, clod.y, clod.z).floor())
		var company := -1
		for n in 27:
			company += crowd.get(cell + Vector3i(n % 3, n / 3 % 3, n / 9) - Vector3i.ONE, 0)
		alone += int(company == 0)
	return alone


func _test_cut() -> void:
	await ticks(60)
	var d: Dozer = main.dozer
	d.blade_setting = Dozer.LOWERED
	d.engine.shift(1)
	d.throttle = 1.0
	var highest := 0.0
	var buried := 0
	var flying := 0
	for round in 10:
		await ticks(50)
		var clods: PackedVector4Array = main.gpu_dirt.read_positions()
		flying = maxi(flying, alone_in_air(clods))
		for clod in clods:
			var above := clod.y - ground(clod.x, clod.z).y
			highest = maxf(highest, clod.y - WorldMap.height_at(clod.x, clod.z) - WorldMap.loose_at(clod.x, clod.z))
			buried += int(above < -1.0)
	var radii := Array(main.gpu_dirt.read_positions()).map(func(clod: Vector4) -> float: return clod.w)
	check(radii.size() > 500, "the blade broke the ground into %d clods" % radii.size())
	check(radii.max() <= GpuDirt.RADII.y + 0.001 and radii.max() > 0.25 and radii.min() < 0.15, "sizes vary from %.2f to %.2f" % [radii.min(), radii.max()])
	check(highest < 6.0 and flying < 5, "highest clod %.1f above the old ground, at most %d flying" % [highest, flying])
	check(buried == 0, "%d clods under the ground" % buried)
	d.throttle = -1.0
	while d.forward_speed() > 0.0:
		await physics_frame
	await ticks(20)
	var before: float = d.cut_dirt
	await ticks(150)
	check(d.forward_speed() < -1.0 and d.cut_dirt == before, "backed off at %.1f without digging" % -d.forward_speed())
	d.release()
	await settle()


func _test_ram() -> void:
	await ticks(90)
	var t: DumpTruck = main.truck
	check(main.breaker.broken == 0, "parked vehicles break nothing")
	var loader: Loader = main.loader
	loader.bucket_setting = Loader.RAISED
	await build_bank(t, 22.0)
	await build_bank(loader, 22.0)
	for v: Vehicle in [t, loader]:
		var before: int = main.breaker.broken
		v.throttle = 1.0
		await ticks(480)
		v.release()
		check(main.breaker.broken > before + 2, "%s driving into a bank breaks %d holes in it" % [v.get_script().get_global_name(), main.breaker.broken - before])
		await ticks(60)
	await settle()
	var after: int = main.breaker.broken
	await ticks(180)
	check(main.breaker.broken == after, "nothing breaks once the vehicles stand still")


func _test_raised() -> void:
	await ticks(60)
	var d: Dozer = main.dozer
	d.blade_setting = Dozer.RAISED
	await build_bank(d, 18.0)
	d.throttle = 1.0
	await ticks(360)
	d.release()
	check(d.cut_dirt > 2.0, "a raised blade broke %.1f dirt out of a bank" % d.cut_dirt)
	await settle()


func _test_landing() -> void:
	await ticks(60)
	var before: int = main.breaker.broken
	main.loader.global_position.y += 9.0
	await ticks(120)
	check(main.breaker.broken > before, "a hard landing broke %d holes" % (main.breaker.broken - before))
	before = main.breaker.broken
	main.loader.global_position.y += 3.0
	main.loader.global_basis = main.loader.global_basis.rotated(main.loader.global_basis.z, 1.6)
	await ticks(240)
	before = main.breaker.broken
	await ticks(240)
	check(main.breaker.broken == before, "a vehicle lying on its side stops digging")
	before = main.breaker.broken
	for i in 5:
		main.trees._topple(0, Vector3.RIGHT, Vector3.ZERO, 0.8)
	await ticks(240)
	check(main.breaker.broken > before, "5 falling trees broke %d holes" % (main.breaker.broken - before))


func _test_heap() -> void:
	var before := all_dirt()
	var l: Loader = main.loader
	await place(l, 0, 30, Vector3.FORWARD)
	await lift_bucket(Loader.LOWERED)
	await drive_until(func(): return l._full, 10.0, l)
	await lift_bucket(3.0)
	await settle()
	await check_heap(l, Loader.MOUTH, "bucket")
	var t: DumpTruck = main.truck
	await place(t, 0, 0, Vector3.FORWARD)
	t.lift = 1.0
	for i in 900:
		if t._full:
			break
		await physics_frame
	t.lift = 0.0
	await settle()
	await check_heap(t, DumpTruck.BED, "bed")
	var full := t.load_dirt
	await drive_until(func(): return t.global_position.z < -12.0, 6.0, t)
	await ticks(60)
	var time := await tip_out(t)
	t.lift = 0.0
	check(t.load_dirt == 0.0 and clods_in(t, DumpTruck.BED).is_empty(), "tipped %.1f out in %.1f s, bed empty" % [full, time])
	await settle()
	load_ledger(before)


func check_heap(v: Vehicle, box: AABB, where: String) -> void:
	await spill_melted(v, box)
	var held := v.load_dirt
	var tops := {}
	for clod: Vector3 in clods_in(v, box):
		var column := Vector2i(Vector2(clod.x, clod.z).floor())
		tops[column] = maxf(tops.get(column, 0.0), clod.y)
	check(tops.values().max() - tops.values().min() > 0.3, "heap in the %s is uneven: %.2f to %.2f high" % [where, tops.values().min(), tops.values().max()])
	var spilled: int = main.gpu_dirt.live - clods_in(v, box).size()
	var busiest := 0
	for i in 300:
		await physics_frame
		busiest = maxi(busiest, main.gpu_dirt.moving)
	check(busiest <= spilled, "the load in the %s lies still, %d clods moving at most, %d spilled" % [where, busiest, spilled])
	check(absf(v.load_dirt - held) < 0.01 * held, "and none leaks out: %.2f of %.2f" % [v.load_dirt, held])


func _test_fill() -> void:
	var d: Dozer = main.dozer
	main.blast(ground(0, 0))
	await settle()
	d.engine.shift(1)
	var bowl := Vector3i(-7, -25, -7)
	var size := Vector3i(14, 40, 14)
	var before := volume(bowl, size)
	var deep := ground(0, 0).y
	for angle: float in [0.0, 1.2, 2.4, 3.6]:
		var from := Vector3(sin(angle), 0, cos(angle)) * 32.0
		await park(from.x, from.z, -from.normalized(), Dozer.LOWERED)
		d.throttle = 1.0
		for i in 600:
			await physics_frame
			if Vector2(d.global_position.x, d.global_position.z).length() < 13.0:
				break
		d.throttle = -1.0
		await ticks(90)
		d.throttle = 0.0
		await settle()
	var gained := volume(bowl, size) - before
	check(gained > 60.0, "crater gained %.0f units of dirt from 4 pushes, centre rose %.1f" % [gained, ground(0, 0).y - deep])
	# Climb out of what is left of the crater.
	await park(0, 0, Vector3.FORWARD, Dozer.LEVEL)
	d.throttle = 1.0
	await ticks(600)
	check(d.global_position.z < -12.0, "climbed out of the crater to %.1f" % d.global_position.z)
	d.throttle = 0.0
	await settle()


func _test_tumble() -> void:
	var d: Dozer = main.dozer
	await park(0, 0, Vector3.FORWARD, 1.5)
	var start := d.global_position
	main.blast(ground(0, 6))
	var peak := 0.0
	for i in 120:
		await physics_frame
		peak = maxf(peak, d.global_position.y - start.y)
	check(peak > 1.0 and peak < 40.0, "blast threw the dozer %.1f up" % peak)
	await settle()
	d.global_basis = Basis(Vector3.BACK, PI)
	d.global_position.y += 6.0
	await ticks(120)
	d.flip_upright()
	await ticks(120)
	check(d.global_basis.y.y > 0.7 and d.grounded >= 4, "back on its tracks, %d contacts" % d.grounded)
	var from := d.global_position
	d.throttle = 1.0
	await ticks(150)
	d.throttle = 0.0
	check(d.global_position.distance_to(from) > 5.0, "still drives after the blast: %.1f" % d.global_position.distance_to(from))
	await settle()


func _test_limit() -> void:
	var slider: HSlider = main.limit_panel.slider
	check(slider.value == main.gpu_dirt.capacity and main.gpu_dirt.limit == main.gpu_dirt.capacity, "starts at the most, %d" % slider.value)
	slider.value = 3000
	check(main.gpu_dirt.limit == 3000, "the slider sets the limit")
	var before := all_dirt()
	main.terrain.shed(60.0, Transform3D(Basis.IDENTITY, ground(0, 30) + Vector3.UP * 2.0), Vector3(3, 1, 3), Vector3.ZERO, Soil.Kind.DIRT)
	await ticks(5)
	check(absf(all_dirt() - before - 60.0) < 0.1, "60 units were dropped, %.2f found" % (all_dirt() - before))
	before = all_dirt()
	main.blast(ground(0, 0))
	main.blast(ground(20, 20))
	await ticks(5)
	var after := all_dirt()
	check(main.gpu_dirt.live <= 3000 and main.gpu_dirt.live > 2000, "two blasts stay under it: %d clods" % main.gpu_dirt.live)
	slider.value = 1000
	await settle()
	check(absf(all_dirt() - after) < 0.1, "clods past the limit became ground, off by %.3f" % (all_dirt() - after))
	slider.value = main.gpu_dirt.capacity


func _test_starved() -> void:
	var d: Dozer = main.dozer
	await park(0, 25, Vector3.FORWARD, Dozer.LOWERED)
	var before := all_dirt()
	d.engine.shift(1)
	d.throttle = 1.0
	var from := d.global_position
	await ticks(720)
	check(main.gpu_dirt.live <= main.clod_limits.x and main.gpu_dirt.live > main.clod_limits.x / 2, "%d clods of %d" % [main.gpu_dirt.live, main.clod_limits.x])
	check(d.global_position.distance_to(from) > 10.0, "still moved %.1f" % d.global_position.distance_to(from))
	d.release()
	await settle()
	var off := all_dirt() - before
	check(absf(off) < 0.01 * d.cut_dirt * Dozer.VOLUME_PER_DIRT, "cut %.1f dirt, off by %.3f" % [d.cut_dirt, off / Dozer.VOLUME_PER_DIRT])


## Godot lets go of all keys when the window loses focus.
func hold_keys() -> void:
	for key in held:
		if held[key]:
			press(key, true)


func press(key: Key, down: bool) -> void:
	held[key] = down
	var event := InputEventKey.new()
	event.physical_keycode = key
	event.keycode = key
	event.pressed = down
	Input.parse_input_event(event)


func click(at: Vector2) -> void:
	for down: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = at
		event.global_position = at
		event.pressed = down
		root.push_input(event)
		await ticks(3)


func _test_controls() -> void:
	var d: Dozer = main.dozer
	# Headless windows start tiny.
	root.size = Vector2i(1280, 720)
	await ticks(60)
	var from := d.global_position
	press(KEY_F, true)
	press(KEY_F, false)
	press(KEY_W, true)
	press(KEY_Q, true)
	await ticks(90)
	check(main.driving and d.global_position.distance_to(from) > 4.0, "F and W drive the dozer %.1f units" % d.global_position.distance_to(from))
	check(d.blade_setting == Dozer.LOWERED, "Q lowers the blade to %.1f" % d.blade_setting)
	check(d.cut_dirt > 0.5, "the lowered blade digs")
	var cam: Camera3D = main.camera
	var gap := cam.global_position.distance_to(d.global_position)
	check(gap > 4.0 and gap < 26.0 and not cam.is_position_behind(d.global_position) and not main.terrain.is_solid(cam.global_position), "camera follows %.1f units away" % gap)
	await tap(KEY_3)
	check(d.engine.gear == 3, "key 3 selects gear 3")
	press(KEY_W, false)
	press(KEY_Q, false)
	press(KEY_E, true)
	await ticks(100)
	press(KEY_E, false)
	check(d.blade_setting == Dozer.RAISED, "E raises the blade to %.1f" % d.blade_setting)
	press(KEY_F, true)
	press(KEY_F, false)
	press(KEY_W, true)
	from = d.global_position
	await ticks(60)
	press(KEY_W, false)
	check(not main.driving and d.global_position.distance_to(from) < 1.0, "after F, W moves the player and not the dozer")
	var panel: LimitPanel = main.limit_panel
	var rect := panel.slider.get_global_rect()
	check(root.get_visible_rect().encloses(panel.get_global_rect()), "limit panel is on screen at %s" % panel.get_global_rect())
	check(not panel.get_global_rect().intersects(main._label.get_global_rect()), "help text %s clear of the panel" % main._label.get_global_rect())
	await click(rect.position + rect.size * Vector2(0.9, 0.5))
	check(main.gpu_dirt.limit > main.gpu_dirt.capacity * 0.8 and main.gpu_dirt.limit < main.gpu_dirt.capacity and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE, "clicking the slider set the limit to %d and kept the mouse free" % main.gpu_dirt.limit)
	check(main._sticks.get_child_count() == 0, "the slider click placed no dynamite")
	check(LimitPanel.chosen == main.gpu_dirt.limit, "the chosen limit is kept for R")
	await ticks(120)
	await settle()


func _test_gears() -> void:
	var d: Dozer = main.dozer
	var speeds := []
	for gear: int in [1, 2, 3]:
		await park(0, 45, Vector3.FORWARD, 1.5)
		d.engine.shift(gear)
		d.throttle = 1.0
		var fastest := 0.0
		for i in 150:
			await physics_frame
			fastest = maxf(fastest, d.forward_speed())
		speeds.append(snappedf(fastest, 0.1))
	check(speeds[0] < 6.0 and speeds[1] > 7.5 and speeds[2] > 11.0, "top speed in gears 1, 2, 3: %s" % [speeds])
	await place(main.roller, 45, 45, Vector3.FORWARD)
	var lowest_rpm := []
	var least_progress := []
	for gear: int in [1, 2, 3]:
		await park(-45 + gear * 20, 40, Vector3.FORWARD, Dozer.LOWERED)
		d.engine.shift(gear)
		d.throttle = 1.0
		await ticks(60)
		var rpm := INF
		var progress := INF
		for second in 10:
			var start := d.global_position
			for i in 60:
				await physics_frame
				rpm = minf(rpm, d.engine.rpm)
			progress = minf(progress, (d.global_position - start).dot(Vector3.FORWARD))
		print("INFO  gear %d: lowest %.0f rpm, slowest second %.2f units, load %.1f" % [gear, rpm, progress, d.load_dirt])
		lowest_rpm.append(rpm)
		least_progress.append(progress)
		if gear < 3:
			d.throttle = 0.0
			await settle()
	check(lowest_rpm[0] > VehicleEngine.IDLE and lowest_rpm[2] < VehicleEngine.IDLE, "first gear pulls through, third bogs down: %s rpm" % [lowest_rpm])
	check(least_progress.min() > 0.3, "keeps crawling in every gear, slowest second %.2f units" % least_progress.min())
	check(lowest_rpm.min() >= VehicleEngine.BOGGED, "the engine never dies")
	var from := d.global_position
	d.throttle = -1.0
	await ticks(30)
	var cut_before: float = d.cut_dirt
	await ticks(60)
	check(d.global_position.distance_to(from) > 4.0 and not d.engine.is_bogged(), "backs away from the pile and the engine recovers")
	d.throttle = 0.0
	await settle()
	check(d.cut_dirt == cut_before, "reversing and braking cut nothing")


## Drives forward until the check says stop. Returns the seconds taken, or INF.
func drive_until(done: Callable, limit: float, vehicle: Vehicle = main.dozer) -> float:
	for i in int(limit * 60.0):
		vehicle.throttle = 1.0
		await physics_frame
		if done.call():
			vehicle.throttle = 0.0
			return i / 60.0
	vehicle.throttle = 0.0
	return INF


## The dozer wades the ford and climbs the ramp to the plateau, touching no dirt.
func _test_map() -> void:
	var d: Dozer = main.dozer
	var worst := 0.0
	for x in range(-80, 81, 8): for z in range(-88, 89, 8):
		if WorldMap.slope_at(x, z) < 0.5:
			worst = maxf(worst, absf(ground(x, z).y - WorldMap.height_at(x, z) - WorldMap.loose_at(x, z)))
	check(worst < 0.5, "terrain matches the map within %.2f" % worst)
	await park(WorldMap.RIVER_FORD, -38, Vector3.FORWARD, 1.5)
	var t: float = await drive_until(func(): return d.global_position.z < -74.0, 25.0)
	check(t < INF, "crossed the ford in %.1f s, now at %s" % [t, d.global_position])
	await park(WorldMap.RAMP_X.x - 6.0, -76.5, Vector3.RIGHT, 1.5)
	t = await drive_until(func(): return d.global_position.x > WorldMap.RAMP_X.y + 6.0, 25.0)
	check(t < INF and d.global_position.y > WorldMap.PLATEAU - 2.0, "climbed the ramp in %.1f s, now at %s" % [t, d.global_position])
	check(clods_made() == 0, "drove without digging: %d clods, %d holes, %.2f from ruts" % [clods_made(), main.breaker.broken, d.rut_dirt])


func _test_cliff() -> void:
	var top := WorldMap.CLIFF_Z - WorldMap.CLIFF_DEPTH - 3.0
	var before := ground(60, top)
	main.blast(before)
	await settle()
	check(ground(60, top).y < before.y - 2.0, "blast took %.1f off the cliff top" % (before.y - ground(60, top).y))


## A tree on fairly flat, dry, firm ground with nothing in the way for 24 units before it. Returns [foot, direction to drive].
func tree_to_ram() -> Array:
	var all: Array[Vector3] = main.trees.positions()
	for foot in all:
		for turn in 16:
			var dir := Vector3.FORWARD.rotated(Vector3.UP, turn * TAU / 16.0)
			var clear := true
			for step in 24:
				var at := foot - dir * step
				clear = clear and maxf(absf(at.x), absf(at.z)) < 84.0 and at.z > -45.0 \
						and WorldMap.channel_distance(at.x, at.z) > 15.0 and WorldMap.slope_at(at.x, at.z) < 0.4
				for side: float in [-4.0, 0.0, 4.0]:
					var beside := at + dir.cross(Vector3.UP) * side
					clear = clear and WorldMap.loose_at(beside.x, beside.z) <= 0.0
			for other in all:
				var gap := other - foot
				clear = clear and (other == foot or absf(gap.dot(dir.cross(Vector3.UP))) > 5.0 or gap.dot(dir) > 5.0 or gap.dot(dir) < -26.0)
			if clear:
				return [foot, dir]
	return []


func _test_trees() -> void:
	var trees: Trees = main.trees
	var d: Dozer = main.dozer
	var total := trees.standing()
	check(total == Trees.COUNT and trees.positions().all(func(p: Vector3): return Trees.can_grow(p.x, p.z)), "%d trees, all where they may grow" % total)
	var target := tree_to_ram()
	check(not target.is_empty(), "found a tree to ram")
	if target.is_empty():
		return
	var foot: Vector3 = target[0]
	var dir: Vector3 = target[1]
	await park(foot.x - dir.x * 9.5, foot.z - dir.z * 9.5, dir, 1.5)
	d.throttle = 0.4
	for i in 420:
		d.linear_velocity -= d.forward() * maxf(0.0, d.forward_speed() - 1.1)
		await physics_frame
	check(trees.standing() == total and (foot - d.global_position).dot(dir) > 3.0, "a creeping dozer is stopped by the trunk")
	await park(foot.x - dir.x * 20.0, foot.z - dir.z * 20.0, dir, 1.5)
	# Placing the dozer may clip the trunk, so count again.
	check(trees.standing() == total, "still standing before the ram")
	var jolt := 0.0
	var last := d.linear_velocity
	d.throttle = 1.0
	for i in 240:
		await physics_frame
		if i > 60:
			jolt = maxf(jolt, (d.linear_velocity - last).length())
		last = d.linear_velocity
		if trees.standing() < total and (d.global_position - foot).dot(dir) > 2.0:
			break
	d.throttle = 0.0
	check(trees.standing() < total and jolt < 1.5, "ramming fells it, jolt %.2f" % jolt)
	var before := trees.positions()
	var at: Vector3 = before[0]
	for p in before:
		if p.y < 8.0 and main.terrain.contains(p, 13.0) and p.distance_to(foot) > 30.0:
			at = p
			break
	main.blast(at + Vector3.RIGHT * 2.0)
	var after := trees.positions()
	var far := before.filter(func(p: Vector3): return p.distance_to(at) > 18.0)
	check(not after.has(at) and far.all(func(p: Vector3): return after.has(p)), "blast felled %d nearby, spared the rest" % (before.size() - after.size()))
	await settle()
	await ticks(1400)
	check(trees._logs.is_empty() and trees.get_child_count() == trees.standing() + trees._forests.size(), "fallen trees are cleaned up")


func _test_grass() -> void:
	var grass: Grass = main.grass
	var total := grass.count()
	check(total > 10000 and grass.count_near(Vector3.ZERO, 20.0) > 100, "%d tufts" % total)
	check(grass.count_near(Vector3(30, 0, WorldMap.river_z(30)), 6.0) == 0, "none in the river")
	main.terrain.scoop(Transform3D(Basis.IDENTITY, ground(-20, 20) + Vector3.DOWN * 9.0), Vector3(3, 1, 1))
	await ticks(100)
	check(grass.count() == total, "digging deep below leaves the grass")
	var far := grass.count_near(Vector3(60, 0, 60), 15.0)
	main.blast(ground(0, 0))
	await ticks(10)
	check(grass.count_near(Vector3.ZERO, 5.0) == 0, "blast removed the grass")
	await settle()
	check(grass.count_near(Vector3(60, 0, 60), 15.0) == far and far > 0, "%d far tufts untouched" % far)


func _test_water() -> void:
	var d: Dozer = main.dozer
	var ford := Vector3(WorldMap.RIVER_FORD, WorldMap.FORD_BED, WorldMap.river_z(WorldMap.RIVER_FORD))
	check(absf(Water.depth_at(ford) - 0.8) < 0.01 and Water.depth_at(ford + Vector3.UP * 2.0) == 0.0, "ford is %.1f deep" % Water.depth_at(ford))
	check(Water.depth_at(Vector3(0, -9, 0)) == 0.0, "a hole in the middle of the map stays dry")
	for gear: int in [1, 2]:
		d.engine.shift(gear)
		await park(0, 40, Vector3.FORWARD, 1.5)
		await drive_until(func(): return false, 2.0)
		var dry := d.forward_speed()
		check(d.wading == 0.0, "not wading on the hills")
		await park(-50, WorldMap.CANAL_FORD, Vector3.LEFT, 1.5)
		# Lists, because a lambda cannot change a local number.
		var speeds := []
		var depths := [0.0]
		var t: float = await drive_until(func():
			depths.append(d.wading)
			if d.wading > 0.7:
				speeds.append(d.forward_speed())
			return d.global_position.x < -76.0, 15.0)
		var wet: float = speeds.reduce(func(a, b): return a + b, 0.0) / maxi(1, speeds.size())
		check(t < INF and depths.max() > 0.6 and depths.max() < 1.1, "gear %d crossed the canal ford in %.1f s, %.2f deep" % [gear, t, depths.max()])
		check(wet > dry * 0.5 and wet < dry * 0.8 and not d.engine.is_bogged(), "gear %d wades at %.1f, drives at %.1f" % [gear, wet, dry])
		await park(30, WorldMap.river_z(30), Vector3.BACK, 1.5)
		var deep := d.wading
		t = await drive_until(func(): return d.wading == 0.0 and d.global_position.z > WorldMap.river_z(30) + 9.0, 15.0)
		check(deep > 2.5 and t < INF, "gear %d climbed out of %.1f deep water in %.1f s" % [gear, deep, t])
	d.release()
	await settle()


func _test_shrubs() -> void:
	var shrubs: Shrubs = main.shrubs
	var d: Dozer = main.dozer
	check(shrubs.standing() == Shrubs.COUNT and Array(shrubs._spots).all(func(p: Vector3): return Shrubs.can_grow(p.x, p.z)), "%d shrubs, all where they may grow" % shrubs.standing())
	# One on open hills, with a clear run up to it from the south.
	var target := Vector3.INF
	for p in shrubs._spots:
		if absf(p.x) < 30.0 and absf(p.z) < 30.0 and p.distance_to(d.global_position) > 14.0:
			target = p
			break
	check(target != Vector3.INF, "found a shrub on the hills")
	if target == Vector3.INF:
		return
	await park(target.x, target.z + 14.0, Vector3.FORWARD, 1.5)
	var before := shrubs.standing()
	var t: float = await drive_until(func(): return d.global_position.z < target.z - 6.0, 10.0)
	check(t < INF and shrubs.standing() < before, "drove over a shrub in %.1f s, %d flattened" % [t, before - shrubs.standing()])
	check(shrubs.count() == Shrubs.COUNT and clods_made() == 0, "flattened shrubs stay on the ground")
	await park(target.x + 25.0, target.z + 14.0, Vector3.FORWARD, 1.5)
	var kept := shrubs.standing()
	var total := shrubs.count()
	main.blast(ground(target.x, target.z))
	await ticks(10)
	check(shrubs.count_near(target, 4.0) == 0 and shrubs.count() < total, "blast removed %d" % (total - shrubs.count()))
	check(shrubs.standing() <= kept and shrubs.standing() > Shrubs.COUNT - 30, "%d still standing" % shrubs.standing())
	await settle()


## Dirt taken by the truck and the loader is either still in them or was dropped again.
func load_ledger(before: float) -> void:
	var off := all_dirt() - before
	check(absf(off) < 0.1 and main.gpu_dirt.lost == 0, "no dirt lost, off by %.3f" % off)


func clods_in(v: Vehicle, box: AABB) -> Array:
	var into := (v.global_transform * v._tool_frame()).affine_inverse()
	return Array(main.gpu_dirt.read_positions()).map(func(clod: Vector4) -> Vector3: return into * Vector3(clod.x, clod.y, clod.z)).filter(box.has_point)


func spill_melted(v: Vehicle, box: AABB) -> void:
	for i in 40:
		if main.gpu_dirt.live - clods_in(v, box).size() < 5:
			return
		await ticks(30)


func tip_out(v: Vehicle, limit := 15.0) -> float:
	v.lift = -1.0 if v == main.truck else 0.0
	v.tipping = v == main.loader
	var time := 0.0
	while v.load_dirt > 0.0 and time < limit:
		v.throttle = 0.25 if v == main.truck and time > 1.5 else 0.0
		await physics_frame
		time += 1.0 / 60.0
	v.throttle = 0.0
	return time


## Positive when the faces of a closed mesh point outwards.
func outward(shape: Callable) -> float:
	var corners := shape.call() as PackedVector3Array
	var total := 0.0
	for i in range(0, corners.size(), 3):
		total += corners[i].dot(corners[i + 2].cross(corners[i + 1])) / 6.0
	return total


func _test_truck() -> void:
	var t: DumpTruck = main.truck
	var poly := LowPoly.new()
	var box := outward(func(): return poly.build(poly.box.bind(Vector3.ZERO, Vector3.ONE, Color.RED)).get_faces())
	var ball := outward(func(): return poly.build(poly.ball.bind(Vector3.ZERO, Vector2.ONE, Color.RED)).get_faces())
	check(absf(box - 1.0) < 0.001 and ball > 2.0, "low poly shapes are not inside out: box %.2f, ball %.2f" % [box, ball])
	await place(t, 0, 40, Vector3.FORWARD)
	var rest := t.global_position
	await ticks(120)
	check(t.global_position.distance_to(rest) < 0.15 and t.global_basis.y.y > 0.9, "parked, drifted %.3f in 2 s" % t.global_position.distance_to(rest))
	t.engine.shift(3)
	await drive_until(func(): return t.global_position.z < 8.0, 6.0, t)
	var empty := t.forward_speed()
	check(empty > 14.0, "empty top speed %.1f" % empty)
	t.steer = 1.0
	var heading := t.forward()
	await drive_until(func(): return false, 1.0, t)
	check(heading.cross(t.forward()).y < -0.3, "steers right")
	t.steer = 0.0
	await ticks(120)
	heading = t.forward()
	t.steer = 1.0
	await ticks(60)
	t.steer = 0.0
	check(heading.angle_to(t.forward()) < 0.1, "does not turn while parked")
	t.engine.shift(2)
	await place(t, WorldMap.RIVER_FORD, -38, Vector3.FORWARD)
	var time: float = await drive_until(func(): return t.global_position.z < -74.0, 25.0, t)
	check(time < INF, "crossed the ford in %.1f s" % time)
	await place(t, WorldMap.RAMP_X.x - 6.0, -76.5, Vector3.RIGHT)
	time = await drive_until(func(): return t.global_position.x > WorldMap.RAMP_X.y + 6.0, 25.0, t)
	check(time < INF, "climbed the ramp in %.1f s" % time)
	check(clods_made() == 0, "driving moves no dirt")
	# This bank is steep, so the nose may break it.
	await place(t, 30, WorldMap.river_z(30), Vector3.BACK)
	time = await drive_until(func(): return t.wading == 0.0 and t.global_position.z > WorldMap.river_z(30) + 9.0, 15.0, t)
	check(time < INF, "climbed out of deep water in %.1f s" % time)
	var target := tree_to_ram()
	var foot: Vector3 = target[0]
	var dir: Vector3 = target[1]
	await place(t, foot.x - dir.x * 18.0, foot.z - dir.z * 18.0, dir)
	var trees: int = main.trees.standing()
	await drive_until(func(): return main.trees.standing() < trees, 5.0, t)
	check(main.trees.standing() < trees, "rams a tree")
	t.release()
	# The tree breaks the ground when it lands.
	await ticks(180)
	await settle()


func _test_haul() -> void:
	var t: DumpTruck = main.truck
	await place(t, 0, 20, Vector3.FORWARD)
	var before := all_dirt()
	t.lift = 1.0
	var time := 0.0
	while not t._full and time < 15.0:
		await physics_frame
		time += 1.0 / 60.0
	t.lift = 0.0
	await settle()
	check(t.load_dirt > DumpTruck.CAPACITY * 0.9 and t.load_dirt < DumpTruck.CAPACITY * 1.2, "loaded %.1f of %.1f from the ground in %.1f s" % [t.load_dirt, DumpTruck.CAPACITY, time])
	check(t.tip == 0.0 and clods_in(t, DumpTruck.BED).size() > 300, "%d clods in the bed, bed down" % clods_in(t, DumpTruck.BED).size())
	var full := t.load_dirt
	t.engine.shift(3)
	await drive_until(func(): return t.global_position.z < -8.0, 10.0, t)
	check(t.forward_speed() < 11.0 and not t.engine.is_bogged(), "full truck does %.1f in third gear" % t.forward_speed())
	await ticks(120)
	check(t.load_dirt > full * 0.95, "carried %.2f of %.2f there" % [t.load_dirt, full])
	full = t.load_dirt
	time = await tip_out(t)
	check(t.load_dirt == 0.0, "tipped %.1f dirt out in %.1f s" % [full, time])
	t.lift = 0.0
	await ticks(90)
	check(t.tip == 0.0, "bed came down")
	await settle()
	load_ledger(before)


## The dozer pushes dirt off a ledge into the truck parked below. Then a blast throws some in.
func _test_catch() -> void:
	var t: DumpTruck = main.truck
	var floor_y := ground(1.5, 1.1).y
	raise_box(Vector3(-9, floor_y - 6.0, 4), Vector3(9, floor_y + 5.0, 34))
	await ticks(30)
	var before := all_dirt()
	await place(t, 1.5, 1.1, Vector3.RIGHT)
	var d: Dozer = main.dozer
	var pushes := []
	for i in 3:
		d.engine.shift(1)
		await park(0, 28, Vector3.FORWARD, Dozer.LOWERED)
		await drive_until(func(): return d.global_position.z < 10.2, 15.0)
		await ticks(60)
		d.throttle = -1.0
		await ticks(120)
		d.throttle = 0.0
		pushes.append(snappedf(t.load_dirt, 0.1))
	check(pushes[-1] > 3.0, "bed holds after each push: %s of %.0f" % [pushes, DumpTruck.CAPACITY])
	await settle()
	load_ledger(before)


func _test_loader() -> void:
	var l: Loader = main.loader
	var inside_out := 0
	for part: MeshInstance3D in l._model.find_children("*", "MeshInstance3D", true, false):
		inside_out += int(outward(part.mesh.get_faces) <= 0.0)
	check(inside_out == 0, "%d loader parts are inside out" % inside_out)
	# The player and the vehicles are put on the ground first.
	await ticks(60)
	await stand(l.global_position.x + 5.0, l.global_position.z)
	press(KEY_F, true)
	press(KEY_F, false)
	press(KEY_E, true)
	await ticks(150)
	press(KEY_E, false)
	check(main.driving and main.vehicle == l and l.bucket_height == Loader.RAISED, "F gets into the loader, E raises the bucket to %.1f" % l.bucket_height)
	press(KEY_C, true)
	await ticks(80)
	check(l.tilt == Loader.TIP_ANGLE, "C tips the bucket")
	press(KEY_C, false)
	press(KEY_Q, true)
	await ticks(180)
	press(KEY_Q, false)
	check(l.bucket_setting == Loader.LOWERED and l.tilt == 0.0, "Q lowers the bucket and levels it")
	var parked := l.cut_dirt
	var clods := clods_made()
	await ticks(120)
	check(l.cut_dirt == parked, "a parked bucket digs no more than the %.2f it was lowered through" % parked)
	press(KEY_F, true)
	press(KEY_F, false)
	await ticks(5)
	l.bucket_setting = 1.2
	await place(l, 0, 40, Vector3.FORWARD)
	var rest := l.global_position
	await ticks(120)
	check(l.global_position.distance_to(rest) < 0.15 and l.global_basis.y.y > 0.9, "parked, drifted %.3f in 2 s" % l.global_position.distance_to(rest))
	var heading := l.forward()
	l.steer = 1.0
	await ticks(60)
	l.steer = 0.0
	check(heading.cross(l.forward()).y < -0.5 and l.global_position.distance_to(rest) < 1.0, "turns right on the spot")
	await place(l, WorldMap.RIVER_FORD, -38, Vector3.FORWARD)
	var time: float = await drive_until(func(): return l.global_position.z < -74.0, 25.0, l)
	check(time < INF, "crossed the ford in %.1f s" % time)
	await place(l, WorldMap.RAMP_X.x - 6.0, -76.5, Vector3.RIGHT)
	time = await drive_until(func(): return l.global_position.x > WorldMap.RAMP_X.y + 6.0, 25.0, l)
	check(time < INF, "climbed the ramp in %.1f s" % time)
	var target := tree_to_ram()
	var foot: Vector3 = target[0]
	var dir: Vector3 = target[1]
	await place(l, foot.x - dir.x * 18.0, foot.z - dir.z * 18.0, dir)
	var trees: int = main.trees.standing()
	await drive_until(func(): return main.trees.standing() < trees, 5.0, l)
	check(main.trees.standing() < trees, "rams a tree")
	check(l.cut_dirt == parked and clods_made() <= clods, "driving with the bucket up moves no dirt: cut %.2f then %.2f, %d clods then %d" % [parked, l.cut_dirt, clods, clods_made()])
	var up := l.global_position.y
	main.blast(l.global_position + l.global_basis.x * 6.0)
	var peak := up
	for i in 90:
		await physics_frame
		peak = maxf(peak, l.global_position.y)
	check(peak > up + 1.0, "a blast throws the loader %.1f up" % (peak - up))
	l.flip_upright()
	await ticks(60)
	check(l.global_basis.y.y > 0.9, "X puts it back on its tracks")
	await settle()


func lift_bucket(height: float) -> void:
	var l: Loader = main.loader
	l.lift = signf(height - l.bucket_setting)
	await ticks(ceili(absf(height - l.bucket_setting) / Loader.LIFT_SPEED * 60.0))
	l.lift = 0.0
	await ticks(20)


func _test_scoop() -> void:
	var l: Loader = main.loader
	await place(l, 0, 30, Vector3.FORWARD)
	var before := all_dirt()
	await lift_bucket(Loader.LOWERED)
	var time: float = await drive_until(func(): return l._full, 10.0, l)
	print("INFO  bucket %.2f after %.1f s" % [l.load_dirt, time])
	check(time < INF, "bucket filled from the ground in %.1f s" % time)
	await ticks(30)
	var dug := l.cut_dirt
	var from := l.global_position
	await drive_until(func(): return false, 2.0, l)
	check(l.cut_dirt - dug < 1.0 and l.global_position.distance_to(from) > 6.0, "a full bucket digs %.2f more" % (l.cut_dirt - dug))
	var scooped := l.load_dirt
	await lift_bucket(4.5)
	await settle()
	check(l.load_dirt > Loader.CAPACITY * 0.6 and l.load_dirt < Loader.CAPACITY * 1.4, "lifted %.2f of %.2f, bucket holds %.1f" % [l.load_dirt, scooped, Loader.CAPACITY])
	time = await tip_out(l, 10.0)
	l.tipping = false
	check(l.load_dirt == 0.0, "tipped out in %.1f s" % time)
	l.throttle = -1.0
	await ticks(150)
	l.throttle = 0.0
	var spoil: int = main.gpu_dirt.live
	await lift_bucket(0.0)
	await drive_until(func(): return l.load_dirt > 1.0, 6.0, l)
	check(l.load_dirt > 1.0, "scooped %.1f back up from %d loose clods" % [l.load_dirt, spoil])
	l.release()
	await settle()
	load_ledger(before)


## Drives the loader east along z = `lane`, correcting the steering like a driver would.
func follow_lane(lane: float, done: Callable) -> void:
	var l: Loader = main.loader
	await drive_until(func():
		var aim := Vector3(8.0, 0, lane - l.global_position.z).normalized()
		l.steer = clampf(-l.forward().cross(aim).y * 3.0, -1.0, 1.0)
		return done.call(), 15.0, l)
	l.steer = 0.0


## A ridge between the tracks lifts the belly, so the tracks lose their grip until it is ground away.
func _test_hung() -> void:
	var x := -20.0
	for v: Vehicle in [main.loader, main.truck, main.dozer]:
		await place(v, x, 20, Vector3.FORWARD)
		x += 20.0
		var pos := v.global_position
		for along in range(-3, 4):
			for up in [0.2, 0.7, 1.2]:
				add_hump(pos + Vector3(0, up, along), 0.6)
		await ticks(90)
		var time: float = await drive_until(func(): return v.global_position.distance_to(pos) > 8.0, 15.0, v)
		check(time < 6.0, "%s drove off a ridge under its belly in %.1f s" % [v.get_script().get_global_name(), time])
	await settle()


func rut(x: float) -> float:
	var total := 0.0
	for side: float in [-DumpTruckModel.WHEEL_X, DumpTruckModel.WHEEL_X]:
		for z in range(37, 44):
			total += ground(x + side, z).y / 14.0
	return total


func pass_over(v: Vehicle, from: Vector2, distance: float) -> float:
	await place(v, from.x, from.y, Vector3.FORWARD)
	v.engine.shift(2)
	var time: float = await drive_until(func(): return v.global_position.z < from.y - distance, 15.0, v)
	await settle()
	return time


func pass_over_full(t: DumpTruck, from: Vector2, distance: float) -> void:
	await place(t, from.x, from.y, Vector3.FORWARD)
	if main.terrain.has_gpu:
		main.terrain.shed(t.capacity * Vehicle.VOLUME_PER_DIRT, t.global_transform * t._tool_frame() * Transform3D(Basis.IDENTITY, DumpTruck.BED.get_center()), DumpTruck.BED.size * 0.4, Vector3.ZERO, Soil.Kind.DIRT)
		await ticks(90)
		check(t.load_dirt > t.capacity * 0.85, "the bed holds %.1f of %.1f" % [t.load_dirt, t.capacity])
	else:
		t.load_dirt = t.capacity
	t.engine.shift(2)
	await drive_until(func(): return t.global_position.z < from.y - distance, 15.0, t)
	await settle()


func dirt_around() -> float:
	return dirt_waiting() + (main.gpu_dirt.dirt() if main.gpu_dirt != null else 0.0)


func dirt_waiting() -> float:
	var loose: LooseGround = main.terrain.loose
	var waiting: float = loose._owed * DirtTerrain.LOOSE_FILL
	for vehicle in main.vehicles:
		waiting += vehicle._crumbs
	waiting += main.terrain.waiting_dirt()
	for rise in loose._rise:
		waiting += rise * DirtTerrain.LOOSE_FILL
	return waiting


func unevenness(xs: Array, zs: Array) -> float:
	var total := 0.0
	for z: int in zs:
		var row := xs.map(func(x: int) -> float: return ground(x, z).y)
		var middle := (xs.size() - 1) / 2.0
		var mean: float = row.reduce(func(a: float, b: float) -> float: return a + b) / row.size()
		var slope := 0.0
		var spread := 0.0
		for i in row.size():
			slope += (i - middle) * (row[i] - mean)
			spread += (i - middle) * (i - middle)
		for i in row.size():
			row[i] -= mean + (i - middle) * slope / spread
		total += (row.max() - row.min()) / zs.size()
	return total


func packed_under(xs: Array, zs: Array) -> float:
	var total := 0.0
	for z: int in zs:
		for x: int in xs:
			total += main.terrain.loose.compactness_at(Vector3(x, 0, z)) / (xs.size() * zs.size())
	return total


func _test_roll() -> void:
	var r: Roller = main.roller
	var t: DumpTruck = main.truck
	var xs := range(25, 30)
	var zs := range(37, 44)
	check(outward(func() -> PackedVector3Array: return r._model._drums[0].mesh.get_faces()) > 0.0, "drum faces point outwards")
	var lo := Vector3i(-12, -25, 8)
	var size := Vector3i(24, 45, 40)
	var before := volume(lo, size)
	await pass_over(r, Vector2(0, 45), 30.0)
	check(volume(lo, size) == before and clods_made() == 0 and r.ground_packed == 1.0, "firm ground stays as it is")
	await place(r, 0, 30, Vector3.FORWARD)
	var rest := r.global_position
	await ticks(120)
	check(r.global_position.distance_to(rest) < 0.15, "parked, drifted %.3f in 2 s" % r.global_position.distance_to(rest))

	for i in 3:
		await pass_over(t, Vector2(27, 54), 32.0)
	lo = Vector3i(10, -25, 18)
	size = Vector3i(34, 45, 42)
	before = volume(lo, size) + dirt_around()
	var made := clods_made()
	var bumps := [unevenness(xs, zs)]
	var packed := [packed_under(xs, zs)]
	for i in 4:
		var time: float = await pass_over(r, Vector2(27, 54), 32.0)
		check(time < 14.0, "rolled over the bed in %.1f s" % time)
		bumps.append(unevenness(xs, zs))
		packed.append(packed_under(xs, zs))
	var round_all := func(values: Array) -> Array: return values.map(func(v: float) -> float: return snappedf(v, 0.01))
	print("INFO  unevenness %s, compactness %s after each pass" % [round_all.call(bumps), round_all.call(packed)])
	check(bumps[0] > 0.25 and bumps[4] < bumps[0] * 0.5, "ruts %.2f deep flattened to %.2f" % [bumps[0], bumps[4]])
	check(packed[1] < 0.9 and packed[4] > 0.9, "packed from %.2f to %.2f, not all in one pass" % [packed[0], packed[4]])
	check(clods_made() <= made, "the roller breaks off no chunks")
	var change: float = volume(lo, size) + dirt_around() - before
	check(absf(change) < 0.5, "no dirt lost: off by %.2f" % change)
	check(r.status().contains("% packed"), "status: %s" % r.status())

	var ridge := range(29, 34)
	var beside := unevenness(ridge, zs)
	for i in 3:
		check(await pass_over(r, Vector2(31, 45.5), 23.0) < INF, "rolled along the ridge")
	check(unevenness(ridge, zs) < beside * 0.6, "the ridge beside the ruts went from %.2f to %.2f" % [beside, unevenness(ridge, zs)])

	var height := rut(27.0)
	await pass_over_full(t, Vector2(27, 54), 32.0)
	t.load_dirt = 0.0
	check(absf(height - rut(27.0)) < 0.05, "a full truck sinks only %.2f into rolled ground" % (height - rut(27.0)))
	await place(t, -30, -20, Vector3.FORWARD)

	await place(main.loader, -40, -20, Vector3.FORWARD)
	for heap in WorldMap.LOOSE_HEAPS:
		var over: float = await pass_over(r, Vector2(heap.x, heap.y + 12.0), 22.0)
		check(over < INF, "crossed a loose heap in %.1f s" % over)
	r.engine.shift(1)
	for i in 3:
		await place(r, WorldMap.RIVER_FORD, -38, Vector3.FORWARD)
		r.engine.shift(i + 1)
		var time: float = await drive_until(func(): return r.global_position.z < -74.0, 40.0, r)
		check(time < INF, "crossed the ford in gear %d in %.1f s" % [i + 1, time])
	await place(r, WorldMap.RAMP_X.x - 6.0, -76.5, Vector3.RIGHT)
	var climb: float = await drive_until(func(): return r.global_position.x > WorldMap.RAMP_X.y + 6.0, 25.0, r)
	check(climb < INF, "climbed the ramp in %.1f s" % climb)


func fill_bed(kind_of: Callable) -> void:
	var loose: LooseGround = main.terrain.loose
	for z in range(28, 52):
		for x in range(18, 37):
			var cell := loose._cell(x, z)
			if loose._depth(cell) > 0.0:
				raise_kind(x, z, kind_of.call(x, z))
				loose._set_cell(cell, loose._packed[cell])


func _test_soils() -> void:
	var loose: LooseGround = main.terrain.loose
	var t: DumpTruck = main.truck
	for kind: int in WorldMap.SOIL_PILES:
		var pile: Vector3 = WorldMap.SOIL_PILES[kind]
		check(loose.kind_at(Vector3(pile.x, 0, pile.y)) == kind and loose.depth_at(Vector3(pile.x, 0, pile.y)) > 2.5, "a pile of %s" % Soil.NAMES[kind])
	check(loose.kind_at(Vector3(40, 0, WorldMap.river_z(40) + 9.0)) == Soil.Kind.WET and loose.kind_at(Vector3(0, 0, 0)) == Soil.Kind.DIRT, "the riverbank is wet, the hills are not")

	var segments := {Soil.Kind.DIRT: 35, Soil.Kind.WET: 38, Soil.Kind.SAND: 41, Soil.Kind.GRAVEL: 44}
	fill_bed(func(_x: int, z: int) -> int: return clampi(roundi((z - 35) / 3.0), 0, 3))
	var height := func(z: int) -> float: return (ground(27 - DumpTruckModel.WHEEL_X, z).y + ground(27 + DumpTruckModel.WHEEL_X, z).y) / 2.0
	var before := segments.values().map(height)
	var lo := Vector3i(10, -25, 18)
	var size := Vector3i(34, 45, 42)
	var dirt := volume(lo, size) + dirt_around()
	for i in 4:
		var time: float = await pass_over(t, Vector2(27, 54), 32.0)
		check(time < 10.0, "crossed all four in %.1f s" % time)
	var after := segments.values().map(height)
	var ruts := []
	for i in 4:
		ruts.append(snappedf(before[i] - after[i], 0.01))
	print("INFO  ruts in dirt, wet dirt, sand, gravel: ", ruts)
	check(ruts[Soil.Kind.GRAVEL] < ruts[Soil.Kind.DIRT] * 0.7 and ruts[Soil.Kind.GRAVEL] < ruts[Soil.Kind.WET] * 0.7, "gravel gives way least")
	var change: float = volume(lo, size) + dirt_around() - dirt
	check(absf(change) < 0.5, "no dirt lost: off by %.2f" % change)
	var softness := []
	for z: int in segments.values():
		softness.append(snappedf(loose.softness_at(Vector3(27 + DumpTruckModel.WHEEL_X, 0, z), 0.55), 0.01))
	print("INFO  softness left in the ruts: ", softness)
	check(softness[Soil.Kind.SAND] > softness[Soil.Kind.GRAVEL] + 0.2 and softness[Soil.Kind.WET] > softness[Soil.Kind.DIRT] + 0.2, "sand and wet dirt keep slowing the truck, gravel and packed dirt do not")
	for i in 4:
		await pass_over(main.roller, Vector2(27, 54), 32.0)
	var rolled := []
	for z: int in segments.values():
		rolled.append(snappedf(loose.compactness_at(Vector3(27, 0, z)), 0.01))
	print("INFO  rolled to ", rolled)
	check(rolled[Soil.Kind.SAND] < 0.7 and rolled[Soil.Kind.DIRT] > 0.9 and rolled[Soil.Kind.GRAVEL] > 0.9, "sand never gets as firm as the others")

	for kind: int in WorldMap.SOIL_PILES:
		var pile: Vector3 = WorldMap.SOIL_PILES[kind]
		for v: Vehicle in [main.dozer, t, main.roller]:
			await place(v, pile.x, pile.y + 11.0, Vector3.FORWARD)
			v.engine.shift(2)
			var time: float = await drive_until(func(): return v.global_position.z < pile.y - 6.0, 15.0, v)
			check(time < INF, "%s crossed %s in %.1f s" % [v.get_script().get_global_name(), Soil.NAMES[kind], time])
			await place(v, -40, -20 + 14 * main.vehicles.find(v), Vector3.FORWARD)
	await settle()

	var spot := ground(-20, 0)
	for i in 12:
		main.terrain.shed(0.3 * Vehicle.VOLUME_PER_DIRT, Transform3D(Basis.IDENTITY, spot + Vector3.UP * 2.0), Vector3.ONE * 0.3, Vector3.ZERO, Soil.Kind.SAND)
		await ticks(5)
	await settle()
	var deepest := deepest_near(spot)
	check(loose.kind_at(deepest) == Soil.Kind.SAND and loose.depth_at(deepest) > 0.1, "dumped sand stays sand: %.2f deep" % loose.depth_at(deepest))
	main.terrain.scoop(Transform3D(Basis.IDENTITY, ground(deepest.x, deepest.z)), Vector3(1, 0.1, 1))
	check(main.terrain.dug_kind == Soil.Kind.SAND, "a shallow cut takes sand")
	main.terrain.scoop(Transform3D(Basis.IDENTITY, spot), Vector3(3, 4, 3))
	check(main.terrain.dug_kind == Soil.Kind.DIRT and loose.kind_at(spot) == Soil.Kind.DIRT, "a deep one takes mostly dirt and leaves none of the sand")

	var sand: Vector3 = WorldMap.SOIL_PILES[Soil.Kind.SAND]
	main.blast(ground(sand.x, sand.y))
	await ticks(20)
	var kinds := [0, 0, 0, 0]
	for kind: int in main.gpu_dirt.read_kinds():
		kinds[kind] += 1
	check(kinds[Soil.Kind.SAND] > 100 and kinds[Soil.Kind.DIRT] > 100, "a blast in the sand pile breaks up sand and the dirt below: %s" % [kinds])
	await settle()


func _test_sandpit() -> void:
	var l: Loader = main.loader
	var t: DumpTruck = main.truck
	await place(t, -40, -20, Vector3.FORWARD)
	fill_bed(func(_x: int, _z: int) -> int: return Soil.Kind.SAND)
	await ticks(10)
	var before := all_dirt()
	await place(l, 27, 53, Vector3.FORWARD)
	l.engine.shift(1)
	l.bucket_setting = Loader.LOWERED
	var time: float = await drive_until(func(): return l._full, 12.0, l)
	check(time < INF, "bucket full of sand in %.1f s" % time)
	l.lift = 1.0
	await ticks(150)
	l.lift = 0.0
	check(l.load_kind == Soil.Kind.SAND and l.status().contains("of sand") and l.load_dirt > 1.5, "%s" % l.status())
	l.throttle = -1.0
	await ticks(240)
	l.throttle = 0.0
	await ticks(30)
	var dump := (l.global_transform * l._tool_frame()).origin.round()
	check(dump.z > 52.0, "backed off the sand to %.0f" % dump.z)
	await tip_out(l)
	l.tipping = false
	await settle()
	await spill_melted(l, Loader.MOUTH)
	var piled := 0
	for z in range(-6, 5):
		for x in range(-6, 7):
			piled += int(main.terrain.loose.kind_at(dump + Vector3(x, 0, z)) == Soil.Kind.SAND)
	check(piled > 10, "tipped out as sand on %d columns" % piled)

	var pile: Vector3 = WorldMap.SOIL_PILES[Soil.Kind.GRAVEL]
	await place(t, pile.x, pile.y + DumpTruck.BITE_Z[1], Vector3.BACK)
	t.lift = 1.0
	for i in 900:
		await physics_frame
		if t._full:
			break
	t.lift = 0.0
	await ticks(120)
	check(t.load_dirt > 3.0 and t.load_kind == Soil.Kind.GRAVEL, "the truck loads gravel: %s" % t.status())
	t.lift = -1.0
	await ticks(600)
	t.lift = 0.0
	await settle()
	load_ledger(before)

	var d: Dozer = main.dozer
	var bank := Vector2(-30, WorldMap.river_z(-30) + 16.0)
	await park(bank.x, bank.y, Vector3.FORWARD, Dozer.LOWERED)
	d.throttle = 1.0
	var wet := 0
	for i in 240:
		await physics_frame
	d.throttle = 0.0
	wet = main.gpu_dirt.read_kinds().count(Soil.Kind.WET)
	check(wet > 50, "the dozer digs %d clods of wet dirt at the river" % wet)
	await settle()


func _test_jeep() -> void:
	var j: Jeep = main.jeep
	var loose: LooseGround = main.terrain.loose
	check(outward(func() -> PackedVector3Array: return j._model.wheels._wheels[0].mesh.get_faces()) > 0.0, "wheel faces point outwards")
	var lo := Vector3i(-12, -25, -30)
	var size := Vector3i(24, 45, 90)
	var before := volume(lo, size)
	await place(j, 0, 45, Vector3.FORWARD)
	var rest := j.global_position
	await ticks(120)
	check(j.global_position.distance_to(rest) < 0.15 and j.global_basis.y.y > 0.9, "parked, drifted %.3f in 2 s" % j.global_position.distance_to(rest))
	j.engine.shift(3)
	var fastest := [0.0, 1.0]
	await drive_until(func():
		fastest[0] = maxf(fastest[0], j.forward_speed())
		fastest[1] = minf(fastest[1], j.global_basis.y.y)
		return j.global_position.z < -25.0, 10.0, j)
	check(fastest[0] > 20.0 and fastest[1] > 0.8, "fast over the hills: %.1f, stayed upright" % fastest[0])
	j.throttle = -1.0
	await drive_until(func(): return j.forward_speed() < 0.5, 0.1, j)
	check(volume(lo, size) == before, "leaves no marks on firm ground")

	await place(j, 0, 45, Vector3.FORWARD)
	j.engine.shift(3)
	var lowest := 1.0
	for i in 300:
		j.throttle = 1.0
		j.steer = 1.0 if i / 50 % 2 == 0 else -1.0
		await physics_frame
		lowest = minf(lowest, j.global_basis.y.y)
	j.throttle = 0.0
	j.steer = 0.0
	check(lowest > 0.7, "slalom at full speed without rolling over, up at least %.2f" % lowest)

	await place(j, 0, 30, Vector3.FORWARD)
	j.global_position.y += 5.0
	await ticks(180)
	var swing := [INF, -INF]
	for i in 60:
		await physics_frame
		swing = [minf(swing[0], j.global_position.y), maxf(swing[1], j.global_position.y)]
	check(j.global_basis.y.y > 0.9 and swing[1] - swing[0] < 0.1, "lands from 5 up and settles, still moving %.2f" % (swing[1] - swing[0]))

	fill_bed(func(_x: int, z: int) -> int: return Soil.Kind.SAND if z > 40 else Soil.Kind.WET)
	var slowest := [INF]
	await place(j, 27, 47, Vector3.FORWARD)
	j.engine.shift(2)
	var time: float = await drive_until(func():
		if j.global_position.z < 44.0 and j.global_position.z > 36.0:
			slowest[0] = minf(slowest[0], j.forward_speed())
		return j.global_position.z < 26.0, 15.0, j)
	check(time < INF and slowest[0] < 12.0, "sets off in deep sand, through wet dirt and out in %.1f s, down to %.1f of 18" % [time, slowest[0]])
	for i in 4:
		await pass_over(j, Vector2(27, 54), 28.0)
	for gear in 3:
		await place(j, 27, 38, Vector3.FORWARD)
		j.engine.shift(gear + 1)
		time = await drive_until(func(): return j.global_position.z < 26.0, 15.0, j)
		check(time < INF, "sets off in its own ruts in wet dirt in gear %d, out in %.1f s" % [gear + 1, time])
	var spot := Vector3(27 + JeepModel.WHEEL_X, 0, 44)
	check(loose.depth_at(spot) > 1.0, "ruts stay shallow, %.2f of the sand is left" % loose.depth_at(spot))

	for kind: int in WorldMap.SOIL_PILES:
		var pile: Vector3 = WorldMap.SOIL_PILES[kind]
		time = await pass_over(j, Vector2(pile.x, pile.y + 11.0), 17.0)
		check(time < INF, "crossed the pile of %s in %.1f s" % [Soil.NAMES[kind], time])
	await place(j, WorldMap.RIVER_FORD, -38, Vector3.FORWARD)
	time = await drive_until(func(): return j.global_position.z < -74.0, 25.0, j)
	check(time < INF, "crossed the ford in %.1f s" % time)
	await place(j, WorldMap.RAMP_X.x - 6.0, -76.5, Vector3.RIGHT)
	time = await drive_until(func(): return j.global_position.x > WorldMap.RAMP_X.y + 6.0, 25.0, j)
	check(time < INF, "climbed the ramp in %.1f s" % time)
	await place(j, 30, WorldMap.river_z(30), Vector3.BACK)
	time = await drive_until(func(): return j.wading == 0.0 and j.global_position.z > WorldMap.river_z(30) + 9.0, 15.0, j)
	check(time < INF, "climbed out of deep water in %.1f s" % time)
	await settle()


func deepest_near(spot: Vector3) -> Vector3:
	var loose: LooseGround = main.terrain.loose
	var deepest := spot
	for east in range(-1, 2):
		for south in range(-1, 2):
			var near := spot + Vector3(east, 0, south)
			deepest = near if loose.depth_at(near) > loose.depth_at(deepest) else deepest
	return deepest


func _test_soft() -> void:
	var t: DumpTruck = main.truck
	var loose: LooseGround = main.terrain.loose
	var x := 27.0
	var lo := Vector3i(-12, -25, 8)
	var size := Vector3i(24, 45, 40)
	var before := volume(lo, size)
	await pass_over(t, Vector2(0, 45), 30.0)
	check(volume(lo, size) == before and clods_made() == 0, "firm ground does not give way")

	lo = Vector3i(10, -25, 18)
	size = Vector3i(34, 45, 42)
	before = volume(lo, size)
	var heights := [rut(x)]
	for i in 6:
		await pass_over(t, Vector2(x, 54), 32.0)
		heights.append(rut(x))
	print("INFO  height in the ruts after each pass: ", heights.map(func(h: float) -> float: return snappedf(h, 0.01)))
	check(heights[0] - heights[1] > 0.15, "the first pass leaves ruts %.2f deep" % (heights[0] - heights[1]))
	check(heights[0] - heights[6] > (heights[0] - heights[1]) * 1.2, "more passes make them %.2f deep" % (heights[0] - heights[6]))
	check(heights[5] - heights[6] < 0.04, "then they hold: the last pass took %.2f" % (heights[5] - heights[6]))
	var inner := Vector3(x + DumpTruckModel.WHEEL_X, 0, 40)
	check(loose.compactness_at(inner) > 0.4 and loose.compactness_at(Vector3(x, 0, 40)) < 0.1, "packed to %.2f in the rut, %.2f between them" % [loose.compactness_at(inner), loose.compactness_at(Vector3(x, 0, 40))])
	var edge := 0.0
	for z in range(37, 44):
		edge += (ground(x + DumpTruckModel.WHEEL_X + 2.0, z).y - WorldMap.height_at(x + DumpTruckModel.WHEEL_X + 2.0, z) - WorldMap.loose_at(x + DumpTruckModel.WHEEL_X + 2.0, z)) / 7.0
	check(edge > 0.05, "the dirt moved aside: the edge rose %.2f" % edge)
	check(t.rut_dirt > 0.0, "%.2f dirt broke off the edges as chunks" % t.rut_dirt)
	var waiting := dirt_around()
	check(absf(volume(lo, size) - before + waiting) < 0.5, "no dirt lost: off by %.2f" % (volume(lo, size) - before + waiting))

	var light: float = heights[6]
	await pass_over_full(t, Vector2(x, 54), 32.0)
	check(light - rut(x) > 0.05, "a full truck sinks %.2f deeper" % (light - rut(x)))
	t.load_dirt = 0.0

	for v: Vehicle in [main.loader, main.dozer, t]:
		if v is Crawler:
			v.set("blade_setting" if v is Dozer else "bucket_setting", 1.5)
		for from: Vector2 in [Vector2(x, 54), Vector2(WorldMap.LOOSE_HEAPS[0].x, 3)]:
			var time: float = await pass_over(v, from, 26.0)
			check(time > 1.0 and time < 10.0, "%s crossed loose dirt in %.1f s" % [v.get_script().get_global_name(), time])
		await place(v, -40.0 if v is Loader else -30.0, -20, Vector3.FORWARD)

	var packed := loose.compactness_at(inner)
	main.terrain.shed(12.0, Transform3D(Basis.IDENTITY, ground(inner.x, inner.z) + Vector3.UP), Vector3(0.8, 0.5, 0.8), Vector3.ZERO, Soil.Kind.DIRT)
	var melting := 0
	while loose.compactness_at(inner) >= packed * 0.8 and melting < 3600:
		await ticks(10)
		melting += 10
	check(loose.compactness_at(inner) < packed * 0.8, "fresh dirt on a rut makes it soft again: %.2f to %.2f in %.0f s" % [packed, loose.compactness_at(inner), melting / 60.0])

	var spot := ground(-20, 0)
	check(loose.depth_at(spot) == 0.0 and loose.compactness_at(spot) == 1.0, "untouched ground is firm")
	for i in 10:
		main.terrain.shed(0.3 * Vehicle.VOLUME_PER_DIRT, Transform3D(Basis.IDENTITY, spot + Vector3.UP * 2.0), Vector3.ONE * 0.3, Vector3.ZERO, Soil.Kind.DIRT)
		await ticks(5)
	await settle()
	var deepest := deepest_near(spot)
	check(loose.depth_at(deepest) > 0.1 and loose.compactness_at(deepest) < 0.1, "dumped dirt is loose: %.2f deep" % loose.depth_at(deepest))
	main.terrain.scoop(Transform3D(Basis.IDENTITY, spot), Vector3(3, 3, 3))
	check(loose.depth_at(spot) == 0.0, "digging it away leaves none")


## The loader fills the truck on level ground, from the side. The driver need not stop at an
## exact spot: each trip stops at another distance and up to 1 unit off the middle of the bed.
func _test_serve() -> void:
	var l: Loader = main.loader
	var t: DumpTruck = main.truck
	await place(t, 14, -1.5, Vector3.FORWARD)
	var stand := t.global_position
	var kept := all_dirt()
	var beds := []
	for stop_at: Vector2 in [Vector2(6.9, 0), Vector2(7.4, 1), Vector2(7.9, -1), Vector2(6.9, 1), Vector2(7.4, 0)]:
		var lane := t.global_position.z + 1.5 + stop_at.y
		l.engine.shift(1)
		await place(l, -22, lane, Vector3.RIGHT)
		await lift_bucket(Loader.LOWERED)
		await follow_lane(lane, func(): return l._full)
		await lift_bucket(Loader.RAISED)
		await follow_lane(lane, func(): return t.global_position.x - l.global_position.x < stop_at.x + 0.5)
		await ticks(30)
		var stop: float = t.global_position.x - l.global_position.x
		var load := l.load_dirt
		var before := t.load_dirt
		l.tipping = true
		await ticks(200)
		l.tipping = false
		var caught := t.load_dirt - before
		check(caught > load * 0.7, "from %.1f away, %.1f off the middle: %.1f of %.1f dirt landed in the bed" % [stop, l.global_position.z - t.global_position.z - 1.5, caught, load])
		l.throttle = -1.0
		await ticks(120)
		l.throttle = 0.0
		beds.append(snappedf(t.load_dirt, 0.1))
	check(beds[-1] > DumpTruck.CAPACITY * 0.8, "truck bed after each trip: %s of %.0f" % [beds, DumpTruck.CAPACITY])
	check(t.global_position.distance_to(stand) < 1.0, "the truck stayed put, moved %.2f" % t.global_position.distance_to(stand))
	await settle()
	load_ledger(kept)


## Stands the player on the ground at a spot.
func stand(x: float, z: float) -> void:
	main.player._move_to(ground(x, z))
	await ticks(20)


## Walks the player by setting main's keys aside. Returns the jitter: the worst step up or down in one tick.
func walk_for(count: int, dir: Vector3, run := false) -> float:
	var p: Player = main.player
	var jolt := 0.0
	for i in count:
		p.walk = dir
		p.running = run
		var last := p.global_position.y
		await physics_frame
		jolt = maxf(jolt, absf(p.global_position.y - last))
	p.release()
	return jolt


## Height of the boots over the ground.
func above_ground() -> float:
	var p: Player = main.player
	return p.global_position.y - ground(p.global_position.x, p.global_position.z).y


## The body itself: main does not pass keys on while the free camera is on.
func _test_player() -> void:
	var p: Player = main.player
	main.set_flying(true)
	var solid := p._model.find_children("*", "MeshInstance3D", true, false)
	check(solid.size() == 5 and solid.all(func(m: MeshInstance3D): return outward(m.mesh.get_faces) > 0.0), "%d model parts face outward" % solid.size())
	await stand(0, 30)
	var from := p.global_position
	await ticks(120)
	check(p.is_on_floor() and p.global_position.distance_to(from) < 0.05, "stands still, drifted %.3f" % p.global_position.distance_to(from))
	var jolt := await walk_for(120, Vector3.FORWARD)
	var walked := from.z - p.global_position.z
	check(walked > 13.0 and walked < 17.0 and jolt < 0.3 and absf(above_ground()) < 0.6, "walked %.1f in 2 s, jolt %.2f, %.2f off the ground" % [walked, jolt, above_ground()])
	from = p.global_position
	await walk_for(120, Vector3.BACK, true)
	check(p.global_position.z - from.z > walked * 1.6, "ran %.1f in 2 s" % (p.global_position.z - from.z))
	await ticks(30)
	from = p.global_position
	p.jump()
	var peak := 0.0
	for i in 90:
		await physics_frame
		peak = maxf(peak, p.global_position.y - from.y)
		if i == 20:
			p.jump()
	check(peak > 2.0 and peak < 3.5 and p.is_on_floor(), "jumped %.1f high, once" % peak)

	var target := tree_to_ram()
	var foot: Vector3 = target[0]
	var dir: Vector3 = target[1]
	await stand(foot.x - dir.x * 6.0, foot.z - dir.z * 6.0)
	await walk_for(30, dir)
	var into: float = INF
	for i in 60:
		await walk_for(1, dir)
		into = minf(into, Vector2(p.global_position.x - foot.x, p.global_position.z - foot.z).length())
	check(into > Player.RADIUS and main.trees.standing() == Trees.COUNT, "the trunk is solid, closest %.2f" % into)

	await stand(30, WorldMap.river_z(30))
	var deep := p.wading
	from = p.global_position
	await walk_for(60, Vector3.BACK)
	var waded := p.global_position.z - from.z
	await walk_for(400, Vector3.BACK)
	check(deep > 2.5 and waded < 5.0 and p.wading == 0.0, "waded %.1f in 1 s through %.1f deep water and climbed out" % [waded, deep])

	await stand(Player.EDGE - 4.0, 0)
	await walk_for(90, Vector3.RIGHT, true)
	check(p.global_position.x > Player.EDGE - 1.0 and p.global_position.x <= Player.EDGE + 0.1, "kept inside the arena at x %.1f" % p.global_position.x)
	p.global_position = Vector3(0, -40, 0)
	await ticks(30)
	check(Vector2(p.global_position.x, p.global_position.z).distance_to(WorldMap.PLAYER_START) < 1.0 and absf(above_ground()) < 0.6, "a fall out of the world ends at the start")

	# Thrown by a blast, then out of the crater on foot.
	await stand(5, 0)
	main.blast(ground(0, 0))
	check(p.is_down(), "a blast knocks the player down")
	var high := 0.0
	from = p.global_position
	for i in 240:
		await physics_frame
		high = maxf(high, p.global_position.y - from.y)
	check(high > 2.0 and not p.is_down(), "thrown %.1f up, back on their feet" % high)
	await settle()
	for dir_out: Vector3 in [Vector3.FORWARD, Vector3.BACK, Vector3.LEFT, Vector3.RIGHT]:
		await stand(0, 0)
		await walk_for(300, dir_out)
		check(p.global_position.dot(dir_out) > 12.0, "climbed out of the crater, %.1f away" % p.global_position.dot(dir_out))

	# Standing next to a blast's fallout, and buried on purpose.
	await stand(20, 0)
	main.blast(ground(0, -2))
	var sunk := INF
	for i in 400:
		await walk_for(1, Vector3.LEFT if i % 120 < 60 else Vector3.RIGHT)
		sunk = minf(sunk, main.terrain.distance_at(p.global_position + Vector3.UP * 1.5))
	await settle()
	check(sunk > -0.5, "never stuck in fallen dirt, deepest %.2f" % sunk)
	await stand(-20, 20)
	from = p.global_position
	add_hump(from, 3.0)
	await ticks(60)
	check(p.global_position.y > from.y + 1.5 and absf(above_ground()) < 0.8, "burying lifts the player %.1f" % (p.global_position.y - from.y))
	from = p.global_position
	await walk_for(60, Vector3.BACK)
	check(p.global_position.distance_to(from) > 5.0, "and leaves them free to walk")


## Keys, camera and vehicles.
func _test_onfoot() -> void:
	var p: Player = main.player
	await ticks(60)
	check(not main.driving and not main.flying and p.vehicle_in_reach(main.vehicles) == main.dozer, "starts on foot with the dozer in reach")
	for v: Vehicle in main.vehicles:
		await stand(v.global_position.x + 5.0, v.global_position.z)
		await tap(KEY_F)
		await ticks(5)
		check(main.driving and main.vehicle == v and p.in_vehicle(), "F gets into the %s" % v.get_script().get_global_name())
		main.blast(v.global_position + Vector3(0, -1, 9))
		await ticks(200)
		check(not p.is_down(), "blasts do not reach the player inside")
		v.flip_upright()
		await ticks(60)
		await tap(KEY_F)
		await ticks(20)
		var gap := INF
		for part in v.outlines:
			gap = minf(gap, Vehicle.gap(part, v.to_local(p.global_position)))
		check(not main.driving and p.visible and gap > 0.3 and gap < Player.REACH and above_ground() < 1.0, "F gets out, %.1f beside it" % gap)
	await settle()
	await stand(-20, 30)
	await tap(KEY_F)
	await ticks(5)
	check(not main.driving, "F does nothing far from a vehicle")
	main._orbit.x = PI / 2.0
	await ticks(5)
	var from := p.global_position
	press(KEY_W, true)
	await ticks(60)
	press(KEY_W, false)
	check(p.global_position.x < from.x - 5.0 and absf(p.global_position.z - from.z) < 1.5, "W walks where the camera looks")
	var cam: Camera3D = main.camera
	check(cam.global_position.distance_to(p.global_position) < 18.0 and not cam.is_position_behind(p.global_position), "camera follows %.1f away" % cam.global_position.distance_to(p.global_position))
	await ticks(20)
	from = p.global_position
	var before_blast := ground(20, -20).y
	main.place_dynamite(ground(20, -20))
	await tap(KEY_SPACE)
	await ticks(15)
	check(p.global_position.y > from.y + 1.0 and main._sticks.get_child_count() == 1, "Space jumps and leaves the dynamite alone")
	await tap(KEY_B)
	await ticks(5)
	check(main._sticks.get_child_count() == 0 and ground(20, -20).y < before_blast - 3.0, "B detonates")
	await ticks(60)
	await tap(KEY_V)
	await ticks(5)
	from = p.global_position
	var eye := cam.global_position
	press(KEY_W, true)
	await ticks(60)
	press(KEY_W, false)
	check(main.flying and p.global_position.distance_to(from) < 0.2 and cam.global_position.distance_to(eye) > 5.0, "V flies the camera and leaves the player")
	await tap(KEY_V)
	await ticks(5)
	check(not main.flying and cam.global_position.distance_to(p.global_position) < 18.0, "V again returns to the player")
	await settle()


func steepest_step(center: Vector3, half: int) -> float:
	var steepest := 0.0
	for x in range(-half, half):
		for z in range(-half, half):
			var here := ground(center.x + x, center.z + z).y
			steepest = maxf(steepest, absf(here - ground(center.x + x + 1, center.z + z).y))
			steepest = maxf(steepest, absf(here - ground(center.x + x, center.z + z + 1).y))
	return steepest


func dig_steep_hole(center: Vector3, radius: float) -> void:
	for cell: int in main.terrain.cells_near(center, radius):
		var out: Vector2 = DirtTerrain.place_of(cell) - Vector2(center.x, center.z)
		if out.length() < radius:
			main.terrain._take(cell, main.terrain.top(cell) - center.y + sqrt(radius * radius - out.length_squared()))


func _test_slide() -> void:
	check(main.terrain.has_gpu, "runs on the GPU")
	var untouched: PackedVector2Array = main.terrain.cells.duplicate()
	for z in DirtTerrain.TILES:
		for x in DirtTerrain.TILES:
			main.terrain.edit((z * DirtTerrain.GRID + x) * DirtTerrain.TILE, Vector2.ZERO)
	await settle()
	var worst := 0
	for cell in untouched.size():
		if absf(main.terrain.top(cell) - untouched[cell].x - untouched[cell].y) > absf(main.terrain.top(worst) - untouched[worst].x - untouched[worst].y):
			worst = cell
	check(absf(main.terrain.top(worst) - untouched[worst].x - untouched[worst].y) < 0.05, "untouched hills, cliffs, banks and piles stay put, worst %.2f at %s" % [main.terrain.top(worst) - untouched[worst].x - untouched[worst].y, DirtTerrain.place_of(worst)])

	var from := Vector3i(-20, -28, -20)
	var size := Vector3i(40, 58, 40)
	dig_steep_hole(ground(0, 0) + Vector3.DOWN * 1.75, 7.0)
	await ticks(6)
	var before := volume(from, size)
	var t := await settle()
	check(t > 0.3 and t < 10.0, "crater walls slid for %.1f s" % t)
	check(steepest_step(Vector3.ZERO, 10) < Soil.FIRM_SLOPE[Soil.Kind.DIRT] + 0.8, "the steepest wall left is %.1f" % steepest_step(Vector3.ZERO, 10))
	check(absf(volume(from, size) - before) < 0.5, "no dirt lost, off by %.2f" % (volume(from, size) - before))

	dig_steep_hole(ground(8, 0) + Vector3.DOWN * 1.75, 7.0)
	await ticks(20)
	check(not is_ground_still(), "still sliding when the next hole is made")
	dig_steep_hole(ground(8, 0) + Vector3.DOWN * 3.0, 6.0)
	before = volume(from, size)
	await settle()
	check(absf(volume(from, size) - before) < 0.5, "a hole blasted into a running slide loses no dirt, off by %.2f" % (volume(from, size) - before))
	check(steepest_step(Vector3(8, 0, 0), 9) < Soil.FIRM_SLOPE[Soil.Kind.DIRT] + 0.8, "and its steepest wall is %.1f" % steepest_step(Vector3(8, 0, 0), 9))

	var walls := []
	for kind: int in [Soil.Kind.DIRT, Soil.Kind.SAND]:
		var pile := Vector2(30, 20) if kind == Soil.Kind.DIRT else Vector2(WorldMap.SOIL_PILES[kind].x, WorldMap.SOIL_PILES[kind].y)
		var top := ground(pile.x, pile.y)
		main.terrain.scoop(Transform3D(Basis.IDENTITY, top), Vector3(2, 1.6, 2))
		await settle()
		walls.append(snappedf(steepest_step(top, 4), 0.01))
	check(walls[1] < walls[0], "a pit wall in dirt stands steeper than in sand: %s" % [walls])


func _test_dust() -> void:
	var dust: Dust = main.dust
	check(dust.puffs_raised == 0 and dust.grit_thrown == 0, "untouched ground raises no dust")
	main.blast(ground(0, 0))
	var at_once := dust.puffs_raised
	check(at_once == Dust.BLAST_PUFFS and dust.grit_thrown == Dust.BLAST_GRIT, "a blast raises %d puffs and %d grit" % [at_once, dust.grit_thrown])
	check(dust.crumbs_thrown == Dust.BLAST_CRUMBS, "a blast throws %d crumbs for looks" % dust.crumbs_thrown)
	await settle()
	check(dust.puffs_raised > at_once, "clods that land raise %d more" % (dust.puffs_raised - at_once))
	var settled := dust.puffs_raised
	await ticks(300)
	check(dust.puffs_raised - settled < 10, "the settling crater raises only %d puffs in 5 s" % (dust.puffs_raised - settled))
	var d: Dozer = main.dozer
	await place(d, 30, 30, Vector3.FORWARD)
	d.blade_setting = Dozer.LOWERED
	d.throttle = 1.0
	var before_dig := dust.puffs_raised
	await ticks(180)
	check(dust.puffs_raised > before_dig + 3, "the dozer raises %d puffs while it digs" % (dust.puffs_raised - before_dig))
	d.release()
	d.blade_setting = Dozer.LEVEL
	await settle()

	var raised := []
	for kind in Soil.NAMES.size():
		var before := dust.puffs_raised
		main.gpu_dirt.shifted.emit(ground(0, 25), Vector3.UP, 25.0, kind)
		raised.append(dust.puffs_raised - before)
	check(raised[Soil.Kind.WET] > 0 and raised[Soil.Kind.WET] < raised.min() + 1 and raised[Soil.Kind.DIRT] == raised.max(), "dust from dirt, wet dirt, sand, gravel: %s" % [raised])
	var dry := dust.puffs_raised + dust.grit_thrown
	main.gpu_dirt.shifted.emit(Vector3(30, WorldMap.WATER_LEVEL - 1.0, WorldMap.river_z(30)), Vector3.UP, 25.0, Soil.Kind.DIRT)
	check(dust.puffs_raised + dust.grit_thrown == dry, "no dust under water")


func _test_sound() -> void:
	var sound: Sound = main.sound
	var waited := 0
	while not sound.is_ready() and waited < 600:
		await physics_frame
		waited += 1
	check(sound.is_ready(), "sounds made after %d more ticks" % waited)
	await ticks(60)
	check(sound.is_quiet(), "untouched ground is silent")
	for kind in Soil.NAMES.size():
		main.gpu_dirt.shifted.emit(ground(0, 25), Vector3.UP, 5.0, kind)
		await ticks(5)
		var heard := range(Soil.NAMES.size()).filter(sound.is_pouring)
		check(heard == [kind], "%s has its own sound" % Soil.NAMES[kind])
		await ticks(120)
	main.gpu_dirt.shifted.emit(Vector3(30, WorldMap.WATER_LEVEL - 1.0, WorldMap.river_z(30)), Vector3.UP, 25.0, Soil.Kind.DIRT)
	await ticks(5)
	check(sound.is_quiet(), "dirt moves silently under water")

	await ticks(120)
	main.blast(ground(0, 0))
	check(sound.blasts_played == 1 and sound.voices_in_use() == 1, "a blast is heard at once")
	var loudest := 0.0
	for i in 120:
		await physics_frame
		loudest = maxf(loudest, sound._pours[Soil.Kind.DIRT].level)
	check(loudest > 0.4, "falling clods sound like pouring dirt, %.2f loud" % loudest)
	await settle()
	var trickle := 0.0
	for i in 300:
		await physics_frame
		trickle = maxf(trickle, sound._pours[Soil.Kind.DIRT].level)
	check(trickle < loudest * 0.4, "the settling crater only trickles, %.2f loud" % trickle)

	main.stress_test()
	var busiest := 0
	for i in 300:
		await physics_frame
		busiest = maxi(busiest, sound.voices_in_use())
	check(sound.blasts_played == 11 and busiest <= Sound.VOICES, "ten blasts are all heard, %d voices at most, %d sounds skipped" % [busiest, sound.skipped])
	await settle()


func _test_engine() -> void:
	var heard: EngineSound = main.engine_sound
	while not main.sound.is_ready():
		await physics_frame
	await ticks(60)
	main.dozer.throttle = 1.0
	await ticks(30)
	main.dozer.release()
	check(not heard.is_playing() and heard.clanks_played == 0, "machines nobody sits in are silent")
	await ticks(90)

	for v: Vehicle in main.vehicles:
		await stand(v.global_position.x + v.outlines[0].end.x + 1.0, v.global_position.z)
		await tap(KEY_F)
		await ticks(5)
		check(main.vehicle == v and heard.is_playing(), "getting in starts the engine at %.2f of full volume" % heard.level)
		await ticks(30)
		var before := heard.clanks_played
		await ticks(60)
		var idle := heard.pitch()
		var quiet := heard.volume()
		check(is_equal_approx(idle, v.engine.tone) and before == heard.clanks_played, "idles at its own pitch %.2f" % idle)
		var passed := 0.0
		v.throttle = 1.0
		press(KEY_W, true)
		for i in 60:
			await physics_frame
			if v is Crawler:
				var speeds: Vector2 = v.track_speeds().abs()
				passed += (speeds.x + speeds.y) / 60.0 / EngineSound.PAD_LENGTH
		check(absf(heard.pitch() / idle - v.engine.rpm / VehicleEngine.IDLE) < 0.1 and heard.volume() > quiet, "full throttle: %.0f rpm, pitch %.2f, volume %.2f to %.2f" % [v.engine.rpm, heard.pitch(), quiet, heard.volume()])
		var clanks := heard.clanks_played - before
		check(absf(clanks - passed) < 4.0, "%d clanks for %.1f track pads" % [clanks, passed])
		press(KEY_W, false)
		await ticks(60)
		await tap(KEY_F)
		await ticks(5)
		check(heard.is_playing() and heard.level < 1.0, "getting out fades the engine")
		await ticks(60)
		check(not heard.is_playing(), "and then it is silent")

	var d: Dozer = main.dozer
	heard.set_physics_process(false)
	heard.start(d)
	d.set_physics_process(false)
	d.throttle = 1.0
	d.engine.rpm = VehicleEngine.FULL
	var volumes: Array[float] = []
	for load_dirt: float in [0.0, d.engine.pull[d.engine.gear - 1]]:
		d.load_dirt = load_dirt
		for i in 90:
			heard._physics_process(1.0 / 60.0)
		volumes.append(heard.volume())
	check(volumes[1] > volumes[0] * 1.3, "a full load is louder: %.2f to %.2f" % volumes)
	d.engine.rpm = VehicleEngine.BOGGED
	heard._physics_process(1.0 / 60.0)
	check(heard.pitch() < 0.7, "a bogged engine growls low, pitch %.2f" % heard.pitch())
	d.release()
	d.load_dirt = 0.0
	d.set_physics_process(true)
	heard.stop()
	heard.set_physics_process(true)
	await ticks(60)


func _test_world() -> void:
	var heard: WorldSound = main.world_sound
	var p: Player = main.player
	while not main.sound.is_ready():
		await physics_frame
	main.set_flying(true)
	await ticks(120)
	check(heard.steps_played + heard.crashes_played + heard.falls_played + heard.landings_played + heard.splashes_played == 0, "standing and parked is silent")
	check(heard.is_windy(), "but for the wind")
	var winds: Array[float] = []
	for height: float in [2.0, 40.0]:
		main.camera.global_position.y = height
		heard._blow()
		winds.append(heard._wind.volume_linear)
	check(winds[1] > winds[0] and winds[1] <= WorldSound.WIND_VOLUME.y, "wind is louder high up: %.3f to %.3f" % winds)

	await stand(0, 30)
	var from := p.global_position
	await walk_for(180, Vector3.FORWARD)
	p.walk = Vector3.ZERO
	var walked := from.z - p.global_position.z
	check(absf(heard.steps_played - walked * 0.85 / PI) <= 1.5 and heard._feet.stream == SoundMaker.streams().steps[Soil.Kind.DIRT], "%d steps on dirt in %.1f" % [heard.steps_played, walked])
	for kind: int in WorldMap.SOIL_PILES:
		var pile: Vector3 = WorldMap.SOIL_PILES[kind]
		await stand(pile.x, pile.y + 2.0)
		var before := heard.steps_played
		await walk_for(45, Vector3.FORWARD)
		p.walk = Vector3.ZERO
		check(heard.steps_played > before and heard._feet.stream == SoundMaker.streams().steps[kind], "%d steps on %s" % [heard.steps_played - before, Soil.NAMES[kind]])
	await stand(0, 30)
	await ticks(30)
	var steps_before := heard.steps_played
	p.jump()
	await ticks(90)
	check(heard.steps_played == steps_before + 1, "a jump lands once")

	var jeep: Jeep = main.jeep
	await place(jeep, 0, 30, Vector3.FORWARD)
	var crashes := heard.crashes_played
	jeep.global_position.y += 1.0
	await ticks(90)
	check(heard.crashes_played == crashes, "a small drop is silent")
	jeep.global_position.y += 9.0
	await ticks(120)
	check(heard.crashes_played > crashes, "a hard landing crashes")

	var target := tree_to_ram()
	var foot: Vector3 = target[0]
	var dir: Vector3 = target[1]
	await park(foot.x - dir.x * 20.0, foot.z - dir.z * 20.0, dir, 1.5)
	crashes = heard.crashes_played
	var falls := heard.falls_played
	var landings := heard.landings_played
	var standing: int = main.trees.standing()
	await drive_until(func(): return main.trees.standing() < standing, 5.0)
	check(heard.falls_played > falls and heard.crashes_played > crashes, "ramming a tree crashes and cracks")
	check(heard.landings_played == landings, "it has not landed yet")
	await ticks(200)
	var fallen := heard.falls_played - falls
	check(heard.landings_played > landings and heard.landings_played - landings <= fallen, "%d of %d fallen trees thump" % [heard.landings_played - landings, fallen])

	var river := Vector3(30, WorldMap.WATER_LEVEL + 3.0, WorldMap.river_z(30))
	var splashes := heard.splashes_played
	p._move_to(river)
	await ticks(90)
	check(heard.splashes_played == splashes + 1, "falling into the river splashes once")
	await walk_for(60, Vector3.RIGHT)
	p.walk = Vector3.ZERO
	check(heard.splashes_played == splashes + 1 and heard._feet.stream == SoundMaker.streams().wade, "wading sloshes")
	jeep.global_position = river + Vector3(-20, 2, WorldMap.river_z(10) - river.z)
	jeep.linear_velocity = Vector3.ZERO
	await ticks(120)
	check(heard.splashes_played == splashes + 2, "so does a jeep, once")
	await ticks(120)
	await settle()


## Keys are handled once per drawn frame, which can take many ticks on a busy machine.
func tap(key: Key) -> void:
	press(key, true)
	press(key, false)
	for i in 2:
		await process_frame

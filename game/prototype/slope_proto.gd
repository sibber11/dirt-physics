extends SceneTree

const FALL := 360
const STEEP := 4.0
const STRIP := 2.0


func _initialize() -> void:
	seed(1)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_ALWAYS_ON_TOP, true)
	var main: Node3D = load("res://prototype/gpu_clods.tscn").instantiate()
	main.limits = Vector2i(20000, 20000)
	main.pile_count = 20000
	main.is_flat = true
	main.clods.settles = false
	main.slope = STEEP
	main.bed = Vector2.ONE * 30.0
	main.has_driver = false
	root.add_child(main)
	for i in FALL:
		await process_frame
	var places: PackedVector4Array = main.clods.read_positions()
	print("slope %.0f degrees, tallest %.1f, moving %d, %s" % [_slope(places), _tops(places).max(), main.clods.moving, "none lost" if main.clods.lost == 0 else "%d lost" % main.clods.lost])
	quit()


static func _tops(places: PackedVector4Array) -> Array:
	var tops := []
	tops.resize(60)
	tops.fill(0.0)
	for place in places:
		if absf(place.z) < STRIP or absf(place.x) < STRIP:
			var bin := int(maxf(absf(place.x), absf(place.z)))
			if bin < tops.size():
				tops[bin] = maxf(tops[bin], place.y)
	return tops


static func _slope(places: PackedVector4Array) -> float:
	var tops := _tops(places)
	var peak: float = tops.max()
	var used := []
	for bin in tops.size():
		if tops[bin] < peak * 0.85 and tops[bin] > peak * 0.2:
			used.append(Vector2(bin, tops[bin]))
	var middle := Vector2.ZERO
	for point: Vector2 in used:
		middle += point / used.size()
	var both := 0.0
	var square := 0.0
	for point: Vector2 in used:
		both += (point.x - middle.x) * (point.y - middle.y)
		square += (point.x - middle.x) ** 2
	return rad_to_deg(atan(-both / square))

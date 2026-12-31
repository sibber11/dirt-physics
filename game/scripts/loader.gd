class_name Loader
extends Crawler
## Tracked loader. The bucket scoops up ground and loose clods, lifts them over the side of the
## truck and tips them out as clods. Forward is -Z, y = 0 is the track bottom.

## Dirt, as radius cubed, in a heaped bucket. Four or five of them fill the truck.
const CAPACITY := 2.2
const HEAPED_OVER := 3.0
const LOWERED := -0.8
## High enough for the tipped lip to clear the cab of the truck.
const RAISED := 7.3
## Below this the bucket digs; above it, it curls back to hold its load.
const CUTTING := 0.8
const MAX_CUT := 0.8
const LIFT_SPEED := 2.8
const CURL_ANGLE := -0.8
const TIP_ANGLE := 0.95
const TIP_SPEED := 1.8
const CUT := AABB(Vector3(-LoaderModel.WIDTH / 2.0 - 0.1, 0.2, -LoaderModel.DEPTH - 0.4), Vector3(LoaderModel.WIDTH + 0.2, 0.0, 1.2))
const UNSEEN_LIP := AABB(Vector3(-LoaderModel.WIDTH / 2.0, 0.1, -LoaderModel.DEPTH - 0.1), Vector3(LoaderModel.WIDTH, 0.7, 0.2))
const MOUTH := AABB(Vector3(-LoaderModel.WIDTH / 2.0, 0.0, -LoaderModel.DEPTH), Vector3(LoaderModel.WIDTH, 2.6, LoaderModel.DEPTH + 0.1))

## Bucket height the driver asked for, relative to the bottom of the tracks.
var bucket_setting := 1.2
var bucket_height := 1.2
## Bucket angle: 0 is level, positive tips it forward.
var tilt := 0.0
var _is_bucket_moving := false

var _model := LoaderModel.new()


func _init() -> void:
	super()
	engine.tone = 1.2
	capacity = CAPACITY
	digs_until = HEAPED_OVER
	deepest_cut = MAX_CUT
	# Tracks, then bucket.
	outlines = [Rect2(-2.9, -3.95, 5.8, 7.9), Rect2(-3.2, -6.6, 6.4, 2.1)]
	_add_box(self, Vector3(0, 1.8, 0), Vector3(5.6, 1.6, 7.2))
	_add_box(self, Vector3(0, 3.8, 0.1), Vector3(2.6, 2.6, 2.8))
	_add_box(_tool, Vector3(0, 0.1, -LoaderModel.DEPTH / 2.0), Vector3(LoaderModel.WIDTH, 0.2, LoaderModel.DEPTH))
	_add_box(_tool, Vector3(0, 0.85, 0), Vector3(LoaderModel.WIDTH, 1.7, 0.2))
	for side: float in [-1.0, 1.0]:
		_add_box(_tool, Vector3(side * LoaderModel.WIDTH / 2.0, 0.7, -0.8), Vector3(0.2, 1.4, 1.6))
	add_child(_model)


func help() -> String:
	return "WASD drive   Q lower bucket   E raise bucket   hold C tip it out   X flip upright   1 2 3 gears"


func status() -> String:
	var doing := "tipping" if tipping else ("digging" if bucket_setting < CUTTING else "raised")
	if doing == "digging" and _full:
		doing = "FULL: raise it"
	return "bucket %.0f%% full%s   %s   %s" % [load_dirt / CAPACITY * 100.0, load_name(), doing, engine_text()]


func _work(delta: float) -> void:
	_move_bucket(delta)


func _is_busy() -> bool:
	return super() or _is_bucket_moving


func _tool_frame() -> Transform3D:
	return LoaderModel.bucket_at(bucket_height, tilt)


func _solids(pose: Transform3D) -> Array[GpuDirt.Solid]:
	var solids := super(pose)
	if tilt < CURL_ANGLE / 2.0:
		solids.append(GpuDirt.Solid.new(UNSEEN_LIP, _tool_pose, pose * _tool_frame()))
	return solids


func _pile(tool_at: Transform3D) -> GpuDirt.Solid:
	return _container(MOUTH, tool_at)


func _blade(tool_at: Transform3D) -> GpuDirt.Solid:
	return GpuDirt.Solid.new(CUT, tool_at, tool_at) if tilt < 0.1 and not tipping and _is_cutting() else super(tool_at)


func _move_bucket(delta: float) -> void:
	bucket_setting = clampf(bucket_setting + lift * LIFT_SPEED * delta, LOWERED, RAISED)
	var before := Vector2(bucket_height, tilt)
	var wanted := bucket_setting
	var digging := bucket_setting < CUTTING
	if digging:
		# Follow the ground ahead: a little below it, or on top of it once the bucket is full.
		var cut := 0.0 if _full else MAX_CUT
		wanted = clampf(_ground_at(LoaderModel.bucket_at(bucket_setting, 0.0).origin.z - LoaderModel.DEPTH) - cut, bucket_setting, bucket_setting + 1.5)
	bucket_height = move_toward(bucket_height, wanted, LIFT_SPEED * 1.5 * delta)
	tilt = move_toward(tilt, TIP_ANGLE if tipping else (CURL_ANGLE if _full or lift > 0.0 or not digging else 0.0), TIP_SPEED * delta)
	_is_bucket_moving = before != Vector2(bucket_height, tilt)
	_place_tool(global_transform * _tool_frame(), delta)


func _process(delta: float) -> void:
	_model.pose(bucket_height, tilt)
	_roll(_model.tracks, delta)

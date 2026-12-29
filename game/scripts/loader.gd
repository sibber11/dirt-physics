class_name Loader
extends Crawler
## Tracked loader. The bucket scoops up ground and loose clods, lifts them over the side of the
## truck and tips them out as clods. Forward is -Z, y = 0 is the track bottom.

## Dirt, as radius cubed, in a heaped bucket. Three of them fill the truck.
const CAPACITY := 4.0
const LOWERED := -0.6
## High enough for the tipped lip to clear the cab of the truck.
const RAISED := 7.3
## Below this the bucket digs; above it, it curls back to hold its load.
const CUTTING := 0.8
const MAX_CUT := 0.6
const LIFT_SPEED := 2.8
const CURL_ANGLE := -0.45
const TIP_ANGLE := 0.95
const TIP_SPEED := 1.8
## Dirt slides out once the bucket is tipped this far.
const SLIDE_ANGLE := 0.6
## Width of the pour compared with the bucket, so it need not line up exactly with the bed.
const POUR_WIDTH := 0.5
## Volume shown per unit of dirt. A full bucket is heaped up to its back wall.
const HEAP_BULK := 2.9
## Where cut ground breaks up: over the front of the bucket's floor, so the bucket runs under it.
const BREAK := Vector3(0, 0.8, -1.2)
const BREAK_HALF := Vector3(LoaderModel.WIDTH * 0.6, 0.55, 0.7)
## Middle and half size of a cut. It is taller than the bucket, so no overhang stops the cab.
const CUT := Vector3(0, 1.6, -1.0)
const CUT_HALF := Vector3(LoaderModel.WIDTH / 2.0, 1.6, 1.0)
## Loose clods in here are scooped up.
const MOUTH := AABB(Vector3(-LoaderModel.WIDTH / 2.0, -0.4, -2.1), Vector3(LoaderModel.WIDTH, 2.6, 2.1))
const HEAP_AT := Transform3D(Basis.IDENTITY, Vector3(0, 0.17, 0))

## Bucket height the driver asked for, relative to the bottom of the tracks.
var bucket_setting := 1.2
var bucket_height := 1.2
## Bucket angle: 0 is level, positive tips it forward.
var tilt := 0.0

var _model := LoaderModel.new()


func _init() -> void:
	super()
	engine.tone = 1.2
	capacity = CAPACITY
	heap = DirtHeap.new(Rect2(-LoaderModel.WIDTH / 2.0 + 0.1, -LoaderModel.DEPTH + 0.05, LoaderModel.WIDTH - 0.2, LoaderModel.DEPTH - 0.15),
		[1.1, 1.1, 0.0, 1.7], HEAP_BULK)
	heap_depth = 0.6
	# Chunks only have to roll in, so hardly any miss.
	expect_loss = 0.1
	heap.pour_width = POUR_WIDTH
	heap.pour_speed = 4.0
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
	var frame := _bucket_frame()
	if tilt < 0.1 and not tipping:
		_dig(frame)
	_work_heap(frame * HEAP_AT, MOUTH, tilt > SLIDE_ANGLE, delta)


func _bucket_frame() -> Transform3D:
	return global_transform * LoaderModel.bucket_at(bucket_height, tilt)


func _work_spot() -> Vector3:
	return _bucket_frame().origin


func _move_bucket(delta: float) -> void:
	bucket_setting = clampf(bucket_setting + lift * LIFT_SPEED * delta, LOWERED, RAISED)
	var wanted := bucket_setting
	var digging := bucket_setting < CUTTING
	if digging:
		# Follow the ground ahead: a little below it, or on top of it once the bucket is full.
		var cut := 0.0 if _full else MAX_CUT
		wanted = clampf(_ground_at(LoaderModel.bucket_at(bucket_setting, 0.0).origin.z - LoaderModel.DEPTH) - cut, bucket_setting, bucket_setting + 1.5)
	bucket_height = move_toward(bucket_height, wanted, LIFT_SPEED * 1.5 * delta)
	tilt = move_toward(tilt, TIP_ANGLE if tipping else (0.0 if digging else CURL_ANGLE), TIP_SPEED * delta)
	_place_tool(_bucket_frame(), delta)


func _dig(frame: Transform3D) -> void:
	if forward_speed() < 0.3 or not _cut_due(frame.origin):
		return
	var box := frame * Transform3D(Basis.IDENTITY, CUT)
	if bucket_setting < CUTTING and _wants_dirt():
		_last_cut = frame.origin
		var taken := _take_ground(box, CUT_HALF)
		_clods.loosen(taken, frame * Transform3D(Basis.IDENTITY, BREAK), BREAK_HALF, linear_velocity * 0.9 + Vector3.UP * 1.5, ClodPool.CHUNK_RADIUS, _terrain.dug_kind)
	elif (_full or bucket_setting >= CUTTING) and _clods.can_loosen() and _tool_in_ground(frame, LoaderModel.WIDTH, -LoaderModel.DEPTH):
		# Raised or full, the bucket knocks the ground loose instead of picking it up.
		_last_cut = frame.origin
		var cut := _cut(box, CUT_HALF)
		_clods.loosen(cut, box, CUT_HALF, linear_velocity, ClodPool.EARTH_RADIUS, _terrain.dug_kind)


func _process(delta: float) -> void:
	_model.pose(bucket_height, tilt)
	heap.transform = LoaderModel.bucket_at(bucket_height, tilt) * HEAP_AT
	_roll(_model.tracks, delta)

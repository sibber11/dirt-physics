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
## Dirt pours out once the bucket is almost tipped. Any earlier and the moving lip throws it.
const SLIDE_ANGLE := 0.8
const POUR_SPEED := 3.0
## Most dirt in one poured clod. It keeps out slabs, which hold half a bucket and bounce off the truck.
const POUR_DIRT := 0.5
## Half width of the pour. Narrower than the bucket, so it need not line up exactly with the bed.
const POUR_HALF := 1.5
const SPILL_EVERY := 2
## Middle and half size of a cut. It is taller than the bucket, so no overhang stops the cab.
const CUT := Vector3(0, 1.6, -1.0)
const CUT_HALF := Vector3(LoaderModel.WIDTH / 2.0, 1.6, 1.0)
## Loose clods in here are scooped up.
const MOUTH := AABB(Vector3(-LoaderModel.WIDTH / 2.0, -0.2, -2.4), Vector3(LoaderModel.WIDTH, 2.6, 2.4))

## Bucket height the driver asked for, relative to the bottom of the tracks.
var bucket_setting := 1.2
var bucket_height := 1.2
## Bucket angle: 0 is level, positive tips it forward.
var tilt := 0.0

var _model := LoaderModel.new()


func _init() -> void:
	super()
	capacity = CAPACITY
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
	return "WASD drive   Q lower bucket   E raise bucket   hold C tip it out   X flip upright   1 2 3 gears   G start engine"


func status() -> String:
	var doing := "tipping" if tipping else ("digging" if bucket_setting < CUTTING else "raised")
	if doing == "digging" and room() <= 0.05:
		doing = "FULL: raise it"
	return "bucket %.0f%% full   %s   %s" % [load_dirt / CAPACITY * 100.0, doing, engine_text()]


func _work(delta: float) -> void:
	_move_bucket(delta)
	var frame := _bucket_frame()
	if tilt > SLIDE_ANGLE:
		if _tick % SPILL_EVERY == 0:
			_spill_at(frame, load_dirt)
		return
	if tilt < 0.1 and not tipping:
		_collect(frame, MOUTH)
		_dig(frame)
	# A deep cut takes more than fits; the rest falls off in front.
	_spill_at(frame, load_dirt - CAPACITY)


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
		var cut := MAX_CUT if room() > 0.05 else 0.0
		wanted = clampf(_ground_at(LoaderModel.bucket_at(bucket_setting, 0.0).origin.z - LoaderModel.DEPTH) - cut, bucket_setting, bucket_setting + 1.5)
	bucket_height = move_toward(bucket_height, wanted, LIFT_SPEED * 1.5 * delta)
	tilt = move_toward(tilt, TIP_ANGLE if tipping else (0.0 if digging else CURL_ANGLE), TIP_SPEED * delta)
	_place_tool(_bucket_frame(), delta)


func _dig(frame: Transform3D) -> void:
	if forward_speed() < 0.3 or not _cut_due(frame.origin):
		return
	var box := frame * Transform3D(Basis.IDENTITY, CUT)
	if bucket_setting < CUTTING and room() > 0.05:
		_last_cut = frame.origin
		_take_ground(box, CUT_HALF)
	elif _clods.can_loosen() and _tool_in_ground(frame, LoaderModel.WIDTH, -LoaderModel.DEPTH):
		# Raised or full, the bucket knocks the ground loose instead of picking it up.
		_last_cut = frame.origin
		_clods.loosen(_cut(box, CUT_HALF), box, CUT_HALF, linear_velocity)


## Lets up to `dirt` fall off the lip as one clod.
func _spill_at(frame: Transform3D, dirt: float) -> void:
	if dirt > 0.0001:
		var spot := frame * Vector3(randf_range(-POUR_HALF, POUR_HALF), 0.0, -LoaderModel.DEPTH - 0.5)
		_spill(minf(dirt, POUR_DIRT), spot, linear_velocity + Vector3.DOWN * POUR_SPEED)


func _process(delta: float) -> void:
	_model.pose(bucket_height, tilt, load_dirt / CAPACITY)
	_roll(_model.tracks, delta)

class_name Landslides
extends Node

signal slid(pos: Vector3, velocity: Vector3, dirt: float, kind: int)

const MARGIN := 1
const HANG_TICKS := 8
const SLIDES_PER_TICK := 3
const MOST_SWEEPS := 60
const SWEEPS_PER_NOTICE := 8
const SHARE := 0.2
const FASTEST := 0.5
const SLACK := 0.15
const LEAST_MOVED := 0.5
const LEAST_STEP := 0.12
const DEEPEST_HOLLOW := 12
const TIDY_STEP := 12
const LOOSE_DEPTH := 0.8
const GENTLEST := 0.8
const EDGE := DirtTerrain.HALF - 2
const LOWEST := int(DirtTerrain.BEDROCK) - 2
const HIGHEST := DirtTerrain.BOTTOM + DirtTerrain.HEIGHT - 1
const AHEAD: Array[Vector2i] = [Vector2i.RIGHT, Vector2i.DOWN]
const AROUND: Array[Vector2i] = [Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT, Vector2i.UP]

enum Stage { READ, COMPARE, MOVE }

class Slide:
	var stage := Stage.READ
	var flows: Dictionary[Vector2i, Flow] = {}
	var columns: Dictionary[Vector2i, bool] = {}
	var bounds: Rect2i
	var tops: Dictionary[Vector2i, float] = {}
	var stale: Dictionary[Vector2i, bool] = {}
	var due: int
	var sweeps_left := MOST_SWEEPS
	var touched := Rect2i()

	func _init(area: Rect2i, start: int) -> void:
		bounds = area
		due = start
		for z in range(area.position.y, area.end.y):
			for x in range(area.position.x, area.end.x):
				columns[Vector2i(x, z)] = true

	func absorb(other: Slide) -> void:
		for at in other.columns:
			columns[at] = true
			if not other.tops.has(at):
				tops.erase(at)
		for at in other.tops:
			stale[at] = true
			if not tops.has(at) and not other.columns.has(at):
				tops[at] = other.tops[at]
		bounds = bounds.merge(other.bounds)
		touched = Landslides.joined(touched, other.touched)
		sweeps_left = maxi(sweeps_left, other.sweeps_left)

class Flow:
	var change := 0.0
	var kind := 0

var volume_moved := 0.0
var _terrain: DirtTerrain
var _natural: HillsGenerator
var _slides: Array[Slide] = []
var _tick := 0
var _biggest_step := 0.0
var _spare := 0.0
var _buffer: VoxelBuffer
var _from: Vector3i


func setup(terrain: DirtTerrain) -> void:
	_terrain = terrain
	_natural = terrain.generator
	terrain.cut.connect(_on_cut)


func is_settled() -> bool:
	return _slides.is_empty()


func _on_cut(area: AABB) -> void:
	var from := Vector2i(floori(area.position.x), floori(area.position.z))
	var to := Vector2i(ceili(area.end.x), ceili(area.end.z))
	var rect := Rect2i(from, to - from + Vector2i.ONE).grow(MARGIN).intersection(Rect2i(-EDGE, -EDGE, EDGE * 2, EDGE * 2))
	if not rect.has_area():
		return
	_slides.append(Slide.new(rect, _tick + HANG_TICKS))


static func joined(one: Rect2i, other: Rect2i) -> Rect2i:
	if not one.has_area():
		return other
	return one.merge(other) if other.has_area() else one


func _physics_process(_delta: float) -> void:
	_tick += 1
	var due := _slides.filter(func(slide: Slide) -> bool: return slide.due <= _tick).slice(0, SLIDES_PER_TICK)
	for slide: Slide in due:
		if not _slides.has(slide):
			continue
		_slides.erase(slide)
		if _advance(slide):
			_slides.append(slide)


func _advance(slide: Slide) -> bool:
	match slide.stage:
		Stage.READ:
			_absorb_neighbours(slide)
			_read_ground(slide)
			if not _refresh_tops(slide):
				slide.tops.clear()
				_read_ground(slide)
				_refresh_tops(slide)
			slide.stage = Stage.COMPARE
		Stage.COMPARE:
			_compare_columns(slide)
			slide.stage = Stage.MOVE
		Stage.MOVE:
			slide.stage = Stage.READ
			return _move_dirt(slide)
	return true


func _absorb_neighbours(slide: Slide) -> void:
	for other: Slide in _slides.duplicate():
		if other.due <= _tick and other.bounds.grow(1).intersects(slide.bounds):
			slide.absorb(other)
			_slides.erase(other)


func _compare_columns(slide: Slide) -> void:
	var tops := slide.tops
	slide.flows = {}
	for at in slide.columns:
		var here := tops[at]
		for side in AHEAD:
			var there := tops[at + side]
			if here - there > GENTLEST:
				_compare(at, at + side, here, there, slide.flows)
			elif there - here > GENTLEST:
				_compare(at + side, at, there, here, slide.flows)


func _move_dirt(slide: Slide) -> bool:
	_read_ground(slide)
	var moved := _shift_columns(slide.tops, slide.flows)
	if moved > 0.0:
		_terrain.tool.paste(_from, _buffer, 1 << VoxelBuffer.CHANNEL_SDF)
	_follow(slide)
	volume_moved += moved
	slide.sweeps_left -= 1
	var is_over := (moved < LEAST_MOVED and _biggest_step < LEAST_STEP) or slide.sweeps_left <= 0
	if slide.touched.has_area() and (is_over or slide.sweeps_left % SWEEPS_PER_NOTICE == 0):
		_tell(slide)
		slide.touched = Rect2i()
	return not is_over


func _tell(slide: Slide) -> void:
	var middle := slide.touched.get_center()
	_terrain.changed.emit(Vector3(middle.x, 0, middle.y), maxi(slide.touched.size.x, slide.touched.size.y) / 2.0)
	for x in range(slide.touched.position.x, slide.touched.end.x, TIDY_STEP):
		for z in range(slide.touched.position.y, slide.touched.end.y, TIDY_STEP):
			var tile := Rect2i(x, z, TIDY_STEP, TIDY_STEP).intersection(slide.touched)
			var at := tile.get_center()
			_terrain.tidy(Vector3(at.x, _highest_in(slide, tile.grow(1)), at.y))


func _highest_in(slide: Slide, area: Rect2i) -> float:
	var highest := float(LOWEST)
	for z in range(area.position.y, area.end.y):
		for x in range(area.position.x, area.end.x):
			highest = maxf(highest, slide.tops.get(Vector2i(x, z), highest))
	return highest


func _read_ground(slide: Slide) -> void:
	var bottom := HIGHEST
	var top := LOWEST
	for at in slide.columns:
		if not slide.tops.has(at):
			bottom = LOWEST
			top = HIGHEST
			break
		bottom = mini(bottom, floori(slide.tops[at]) - DEEPEST_HOLLOW)
		top = maxi(top, ceili(slide.tops[at]) + 5)
	bottom = maxi(bottom, LOWEST)
	top = mini(top, HIGHEST)
	_from = Vector3i(slide.bounds.position.x, bottom, slide.bounds.position.y)
	_buffer = VoxelBuffer.new()
	_buffer.create(slide.bounds.size.x + 1, top - bottom + 1, slide.bounds.size.y + 1)
	_terrain.tool.copy(_from, _buffer, 1 << VoxelBuffer.CHANNEL_SDF, false)


func _refresh_tops(slide: Slide) -> bool:
	var all_found := true
	for at in slide.columns:
		for near: Vector2i in [at, at + Vector2i.RIGHT, at + Vector2i.DOWN]:
			if not slide.tops.has(near) or slide.stale.erase(near):
				all_found = _read_top(slide, near) and all_found
	return all_found


func _read_top(slide: Slide, at: Vector2i) -> bool:
	var hint := slide.tops[at] if slide.tops.has(at) else _natural.surface_at(at.x, at.y)
	var top := DirtTerrain.top_of_column(_buffer, at.x - _from.x, at.y - _from.z, ceili(hint) + 1 - _from.y)
	slide.tops[at] = top + _from.y if top > -INF else hint
	return top > -INF


func _compare(high: Vector2i, low: Vector2i, top: float, foot: float, flows: Dictionary[Vector2i, Flow]) -> void:
	var excess := top - foot - SLACK - (_natural.surface_at(high.x, high.y) - _natural.surface_at(low.x, low.y))
	if excess <= 0.0:
		return
	var spot := Vector3(high.x, 0, high.y)
	var kind := _terrain.loose.kind_at(spot)
	excess = minf(excess, top - foot - SLACK - _steepest(spot, kind))
	if excess <= 0.0:
		return
	var amount := minf((excess + SLACK) * SHARE, FASTEST)
	_flow_at(flows, high).change -= amount
	_flow_at(flows, low).change += amount
	flows[low].kind = kind


func _flow_at(flows: Dictionary[Vector2i, Flow], at: Vector2i) -> Flow:
	if not flows.has(at):
		flows[at] = Flow.new()
	return flows[at]


func _steepest(spot: Vector3, kind: int) -> float:
	var looseness := clampf(_terrain.loose.depth_at(spot) / LOOSE_DEPTH, 0.0, 1.0) * (1.0 - _terrain.loose.compactness_at(spot))
	return lerpf(Soil.FIRM_SLOPE[kind], Soil.REPOSE[kind], looseness)


func _shift_columns(tops: Dictionary[Vector2i, float], flows: Dictionary[Vector2i, Flow]) -> float:
	_biggest_step = 0.0
	var moved := 0.0
	var busiest := Vector2i.ZERO
	for at in flows:
		var flow := flows[at]
		var added := DirtTerrain.shift_column(_buffer, at.x - _from.x, at.y - _from.z, ceili(tops[at]) + 1 - _from.y, flow.change + _spare)
		_spare += flow.change - added
		_terrain.loose.shift(at.x, at.y, added, flow.kind)
		moved += maxf(flow.change, 0.0)
		if flow.change > _biggest_step:
			_biggest_step = flow.change
			busiest = at
	if moved > LEAST_MOVED:
		slid.emit(Vector3(busiest.x, tops[busiest], busiest.y), Vector3.UP, moved / Vehicle.VOLUME_PER_DIRT, flows[busiest].kind)
	return moved


func _follow(slide: Slide) -> void:
	slide.columns.clear()
	var arena := Rect2i(-EDGE, -EDGE, EDGE * 2, EDGE * 2)
	for at in slide.flows:
		slide.stale[at] = true
		slide.touched = joined(slide.touched, Rect2i(at, Vector2i.ONE))
		slide.columns[at] = true
		for side in AROUND:
			if arena.has_point(at + side):
				slide.columns[at + side] = true
	slide.bounds = Rect2i()
	for at in slide.columns:
		slide.bounds = joined(slide.bounds, Rect2i(at, Vector2i.ONE))

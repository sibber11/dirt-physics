class_name GpuDirt
extends MultiMeshInstance3D

signal shifted(pos: Vector3, velocity: Vector3, dirt: float, kind: int)

enum Mode { BEGIN, COUNT, SUM_BLOCKS, SCAN_SUMS, SCAN_BLOCKS, SORT, KEEP, LIST, PREDICT, SOLVE, FINISH, RECORD, DRAW }
enum Param { EDITS = 0, TOOL = 4, CAPACITY = 8, AWAKE_LIMIT = 12, TICK = 16, SUBSTEP = 20, DELTA = 24, FRACTION = 28, SETTLES = 32, BIRTHS = 36, LIMIT = 40 }
enum GroundMode { CUT, LIST_TILES, SLIDE, APPLY, COPY_TOPS, EDIT, BIRTH }

const CLOD_STEP := preload("res://shaders/clod_step.glsl")
const GROUND_STEP := preload("res://shaders/ground_step.glsl")
const LOOKS := preload("res://shaders/clod_draw.gdshader")
const GROUP := 64
const TABLE := 1 << 18
const BLOCK := 512
const BOXES := 8
const FLOATS_PER_BOX := 52
const SUBSTEPS := 4
const PASSES := 3
const DIRT_UNITS := 4096.0
const CHANGE_UNITS := 1048576.0
const DIRT_PER_CUBE := 5.585
const RADII := Vector2(0.13, 0.28)
const CUT_CELLS := 32
const PARAM_BYTES := 48
const FIRST_TICK := 1000
const FIRST_GROUND_BINDING := 20
const KINDS_BINDING := 30
const MOST_EDITS := 8192
const FLOATS_PER_EDIT := 4
const BIRTHS_BINDING := 32
const MOST_BIRTHS := 4096
const FLOATS_PER_BIRTH := 8
const TILES := 576
const MACHINES := 5
const KINDS := 4
const BOXES_PER_MACHINE := SUBSTEPS * BOXES + 3
const SHIFTS := 32
const SHIFTS_AT := (7 + MACHINES * (KINDS + 2)) * 4
const SHIFT_LIST_AT := (SHIFTS_AT + 4 + 15) / 16 * 16
const STATE_BYTES := SHIFT_LIST_AT + SHIFTS * 32
const COMMON_FLOATS := 8 + MACHINES * 8
const WATCH := 10


class Solid:
	var half: Vector3
	var before: Transform3D
	var after: Transform3D
	var holds := false

	func _init(box := AABB(), from := Transform3D.IDENTITY, to := Transform3D.IDENTITY) -> void:
		var middle := Transform3D(Basis.IDENTITY, box.get_center())
		half = box.size / 2.0
		before = from * middle
		after = to * middle


class Machine:
	var center: Vector3
	var reach := 0.0
	var velocity: Vector3
	var is_busy := false
	var is_cutting := false
	var load_dirt := 0.0
	var load_kind: int = Soil.Kind.DIRT
	var cut_firm := 0.0
	var cut_loose := 0.0
	var boxes := PackedFloat32Array()

	func _init() -> void:
		boxes.resize(BOXES_PER_MACHINE * FLOATS_PER_BOX)

	func place(solids: Array[Solid], pile: Solid, blade: Solid, spout: Solid) -> void:
		boxes = PackedFloat32Array()
		for substep in SUBSTEPS:
			for i in BOXES:
				if i < solids.size():
					var solid := solids[i]
					GpuDirt._pack_box(boxes, solid.before.interpolate_with(solid.after, float(substep) / SUBSTEPS),
						solid.before.interpolate_with(solid.after, float(substep + 1) / SUBSTEPS), solid.half)
				else:
					GpuDirt._pack_box(boxes, Transform3D.IDENTITY, Transform3D.IDENTITY, Vector3.ZERO)
		for solid: Solid in [pile, blade, spout]:
			GpuDirt._pack_box(boxes, solid.before, solid.after, solid.half, solid.holds)
		is_cutting = blade.half.x > 0.0


class Program:
	var shader: RID
	var pipelines: Array[RID] = []
	var sets: Array[RID] = []


var capacity := 0
var limit := 0
var awake_limit := 0
var settles := true
var pauses_when_hidden := true
var live := 0
var awake := 0
var moving := 0
var lost := 0
var machines: Array[Machine] = []
var is_ground_moving := false
var _terrain: DirtTerrain
var _device: RenderingDevice
var _clods := Program.new()
var _earth := Program.new()
var _made: Array[RID] = []
var _positions: Array[RID] = []
var _olds: Array[RID] = []
var _kinds: RID
var _boxes: RID
var _state: RID
var _ground: RID
var _tops: RID
var _tiles: RID
var _change: RID
var _pending: RID
var _edits: RID
var _births: RID
var _surface: RID
var _soils: RID
var _common: RID
var _watch_until := 0
var _turn := 0
var _tick := FIRST_TICK


func setup(terrain: DirtTerrain, most: int, most_awake: int, places := PackedVector4Array()) -> void:
	_terrain = terrain
	capacity = most
	limit = most
	awake_limit = most_awake
	process_physics_priority = 100
	process_mode = Node.PROCESS_MODE_ALWAYS
	live = places.size()
	var chunks := MultiMesh.new()
	chunks.transform_format = MultiMesh.TRANSFORM_3D
	chunks.use_custom_data = true
	chunks.mesh = ClodShapes.chunk()
	chunks.mesh.surface_set_material(0, _look())
	chunks.custom_aabb = AABB(Vector3(-100, -30, -100), Vector3(200, 130, 200))
	chunks.instance_count = capacity
	multimesh = chunks
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	for i in MACHINES:
		machines.append(Machine.new())
	RenderingServer.call_on_render_thread(_create.bind(places))


func _physics_process(delta: float) -> void:
	if get_tree().paused:
		return
	var boxes := PackedFloat32Array()
	var tools := PackedInt32Array()
	for i in MACHINES:
		boxes.append_array(machines[i].boxes)
		if machines[i].is_cutting:
			tools.append(i)
	RenderingServer.call_on_render_thread(_step.bind(boxes, _pack_common(), tools, _terrain.take_edits(MOST_EDITS, _tick + 1), _terrain.take_births(MOST_BIRTHS), delta))


func read_positions() -> PackedVector4Array:
	var count := _device.buffer_get_data(_state, 0, 4).decode_u32(0)
	if count == 0:
		return PackedVector4Array()
	return _device.buffer_get_data(_positions[_turn & 1], 0, count * 16).to_vector4_array()


func read_kinds() -> PackedInt32Array:
	var found := PackedInt32Array()
	var count := _device.buffer_get_data(_state, 0, 4).decode_u32(0)
	var kinds := _device.buffer_get_data(_kinds).to_int32_array()
	for clod in _device.buffer_get_data(_olds[_turn >> 1], 0, maxi(1, count) * 16).to_vector4_array().slice(0, count):
		found.append(kinds[roundi(clod.w)])
	return found


func ground_dirt() -> float:
	var total := 0.0
	for here in _device.buffer_get_data(_ground).to_vector2_array():
		total += (here.x + here.y * DirtTerrain.LOOSE_FILL) * DirtTerrain.CELL_AREA
	for waiting in _device.buffer_get_data(_pending).to_float32_array():
		total += waiting
	for change in _device.buffer_get_data(_change).to_int32_array():
		total += change / CHANGE_UNITS
	return total


func dirt() -> float:
	var total := 0.0
	for place in read_positions():
		total += pow(place.w, 3.0) * DIRT_PER_CUBE
	return total


static func uniform_of(source: RID, binding: int, type := RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER) -> RDUniform:
	var uniform := RDUniform.new()
	uniform.uniform_type = type
	uniform.binding = binding
	uniform.add_id(source)
	return uniform


func _process(_delta: float) -> void:
	if pauses_when_hidden:
		get_tree().paused = not DisplayServer.window_can_draw()
	RenderingServer.call_on_render_thread(_draw_between.bind(Engine.get_physics_interpolation_fraction()))


func _exit_tree() -> void:
	RenderingServer.call_on_render_thread(_free_all)


static func _look() -> ShaderMaterial:
	var look := ShaderMaterial.new()
	look.shader = LOOKS
	return look


func _create(places: PackedVector4Array) -> void:
	_device = RenderingServer.get_rendering_device()
	var size := capacity * 16
	var ids := PackedVector4Array()
	var spins := PackedVector4Array()
	var spare := PackedInt32Array()
	for i in capacity:
		var turn := Quaternion(Vector3(randfn(0, 1), randfn(0, 1), randfn(0, 1)).normalized(), randf() * TAU)
		spins.append(Vector4(turn.x, turn.y, turn.z, turn.w))
		if i < places.size():
			ids.append(Vector4(places[i].x, places[i].y, places[i].z, i))
		else:
			spare.append(capacity - 1 - (i - places.size()))
	var start := _padded(places.to_byte_array(), size)
	_positions = [_buffer(size, start), _buffer(size)]
	_olds = [_buffer(size, _padded(ids.to_byte_array(), size)), _buffer(size)]
	var velocities: Array[RID] = [_buffer(size), _buffer(size)]
	var keys: Array[RID] = [_buffer(capacity * 4), _buffer(capacity * 4)]
	_boxes = _buffer(MACHINES * BOXES_PER_MACHINE * FLOATS_PER_BOX * 4)
	_state = _buffer(STATE_BYTES, _padded(PackedInt32Array([places.size(), 0, spare.size()]).to_byte_array(), STATE_BYTES))
	_common = _device.uniform_buffer_create(COMMON_FLOATS * 4, _pack_common())
	_made.append(_common)
	var shared: Array[RID] = [_buffer(TABLE * 4), _buffer(TABLE / BLOCK * 4), _buffer((TABLE + 1) * 4), _boxes, _state,
		_buffer(size, spins.to_byte_array()), _buffer(size, start), _buffer(size, start), RenderingServer.multimesh_get_buffer_rd_rid(multimesh.get_rid()),
		_buffer(capacity * 4, _padded(spare.to_byte_array(), capacity * 4)), _buffer(capacity * 4), _buffer(size)]
	var earth := _create_ground()
	_kinds = _buffer(capacity * 4)
	_births = _buffer(MOST_BIRTHS * FLOATS_PER_BIRTH * 4)
	_load(_clods, CLOD_STEP, Mode.size())
	_load(_earth, GROUND_STEP, GroundMode.size())
	for turn in 4:
		var at := turn & 1
		var sorted := turn >> 1
		var buffers: Array[RID] = [_positions[at], _positions[1 - at], _olds[sorted], _olds[1 - sorted],
			velocities[sorted], velocities[1 - sorted], keys[sorted], keys[1 - sorted]]
		buffers.append_array(shared)
		var uniforms: Array[RDUniform] = []
		for i in buffers.size():
			uniforms.append(uniform_of(buffers[i], i))
		uniforms.append_array(earth)
		uniforms.append(uniform_of(_kinds, KINDS_BINDING))
		uniforms.append(uniform_of(_common, KINDS_BINDING + 1, RenderingDevice.UNIFORM_TYPE_UNIFORM_BUFFER))
		uniforms.append(uniform_of(_births, BIRTHS_BINDING))
		for program: Program in [_clods, _earth]:
			program.sets.append(_device.uniform_set_create(uniforms, program.shader, 0))


func _create_ground() -> Array[RDUniform]:
	var size := DirtTerrain.GRID * DirtTerrain.GRID
	var looks := PackedFloat32Array()
	looks.resize(size * 4)
	for i in size:
		looks[i * 4] = _terrain.cells[i].x + _terrain.cells[i].y
		looks[i * 4 + 1] = _terrain.cells[i].y
		looks[i * 4 + 3] = _terrain.soils[i] & 3
	_ground = _buffer(size * 8, _terrain.cells.to_byte_array())
	_change = _buffer(size * 4)
	_pending = _buffer(size * 4)
	_tiles = _buffer(TILES * 12)
	_tops = _buffer(DirtTerrain.CHUNKS * DirtTerrain.CHUNKS * DirtTerrain.CHUNK_POINTS * DirtTerrain.CHUNK_POINTS * 4)
	_soils = _buffer(size * 4, _terrain.soils.to_byte_array())
	_edits = _buffer(MOST_EDITS * FLOATS_PER_EDIT * 4)
	var format := RDTextureFormat.new()
	format.width = DirtTerrain.GRID
	format.height = DirtTerrain.GRID
	format.format = RenderingDevice.DATA_FORMAT_R32G32B32A32_SFLOAT
	format.usage_bits = RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_CAN_UPDATE_BIT
	_surface = _device.texture_create(format, RDTextureView.new(), [looks.to_byte_array()])
	_terrain.surface.texture_rd_rid = _surface
	var buffers: Array[RID] = [_ground, _buffer(size * 4, _terrain.natural.to_byte_array()), _change, _buffer(size * 8), _pending, _tiles, _tops]
	var uniforms: Array[RDUniform] = []
	for i in buffers.size():
		uniforms.append(uniform_of(buffers[i], FIRST_GROUND_BINDING + i))
	uniforms.append(uniform_of(_surface, FIRST_GROUND_BINDING + buffers.size(), RenderingDevice.UNIFORM_TYPE_IMAGE))
	uniforms.append(uniform_of(_edits, FIRST_GROUND_BINDING + buffers.size() + 1))
	uniforms.append(uniform_of(_soils, FIRST_GROUND_BINDING + buffers.size() + 2))
	return uniforms


func _load(program: Program, file: RDShaderFile, modes: int) -> void:
	program.shader = _device.shader_create_from_spirv(file.get_spirv())
	for mode in modes:
		var constant := RDPipelineSpecializationConstant.new()
		constant.constant_id = 0
		constant.value = mode
		program.pipelines.append(_device.compute_pipeline_create(program.shader, [constant]))


static func _padded(data: PackedByteArray, size: int) -> PackedByteArray:
	data.resize(size)
	return data


func _buffer(size: int, data := PackedByteArray()) -> RID:
	if data.is_empty():
		data.resize(size)
	var made := _device.storage_buffer_create(size, data)
	_made.append(made)
	return made


func _pack_common() -> PackedByteArray:
	var floats := PackedFloat32Array(Soil.REPOSE + Soil.FIRM_SLOPE)
	for machine in machines:
		floats.append_array([machine.center.x, machine.center.y, machine.center.z, machine.reach])
	for machine in machines:
		floats.append_array([machine.velocity.x, machine.velocity.y, machine.velocity.z, float(machine.is_busy)])
	return _padded(floats.to_byte_array(), COMMON_FLOATS * 4)


static func _pack_box(floats: PackedFloat32Array, before: Transform3D, after: Transform3D, half: Vector3, holds := false) -> void:
	for frame: Transform3D in [after.affine_inverse(), after, before]:
		for column: Vector3 in [frame.basis.x, frame.basis.y, frame.basis.z]:
			floats.append_array([column.x, column.y, column.z, 0.0])
		floats.append_array([frame.origin.x, frame.origin.y, frame.origin.z, 1.0])
	floats.append_array([half.x, half.y, half.z, float(holds)])


func _params(delta: float, fraction: float) -> PackedByteArray:
	var params := PackedByteArray()
	params.resize(PARAM_BYTES)
	params.encode_u32(Param.CAPACITY, capacity)
	params.encode_u32(Param.AWAKE_LIMIT, awake_limit)
	params.encode_u32(Param.TICK, _tick)
	params.encode_float(Param.DELTA, delta)
	params.encode_float(Param.FRACTION, fraction)
	params.encode_u32(Param.SETTLES, int(settles))
	params.encode_u32(Param.LIMIT, limit)
	return params


func _step(boxes: PackedFloat32Array, common: PackedByteArray, tools: PackedInt32Array, edits: PackedFloat32Array, births: PackedFloat32Array, delta: float) -> void:
	_tick += 1
	var bytes := boxes.to_byte_array()
	_device.buffer_update(_boxes, 0, bytes.size(), bytes)
	_device.buffer_update(_common, 0, common.size(), common)
	var params := _params(delta / SUBSTEPS, 1.0)
	var edit_count := edits.size() / FLOATS_PER_EDIT
	params.encode_u32(Param.EDITS, edit_count)
	if edit_count > 0:
		var edit_bytes := edits.to_byte_array()
		_device.buffer_update(_edits, 0, edit_bytes.size(), edit_bytes)
		_watch_until = _tick + WATCH
	var birth_count := births.size() / FLOATS_PER_BIRTH
	params.encode_u32(Param.BIRTHS, birth_count)
	if birth_count > 0:
		var birth_bytes := births.to_byte_array()
		_device.buffer_update(_births, 0, birth_bytes.size(), birth_bytes)
		_watch_until = _tick + WATCH
	var list := _device.compute_list_begin()
	_run(list, _clods, Mode.BEGIN, 1, params)
	if edit_count > 0:
		_run(list, _earth, GroundMode.EDIT, edit_count, params)
	if birth_count > 0:
		_run(list, _earth, GroundMode.BIRTH, birth_count, params)
	for tool in tools:
		params.encode_u32(Param.TOOL, tool)
		_run(list, _earth, GroundMode.CUT, CUT_CELLS * CUT_CELLS, params)
	_run(list, _clods, Mode.COUNT, capacity, params)
	_run(list, _clods, Mode.SUM_BLOCKS, TABLE / BLOCK, params)
	_run(list, _clods, Mode.SCAN_SUMS, 1, params)
	_run(list, _clods, Mode.SCAN_BLOCKS, TABLE / BLOCK, params)
	_run(list, _clods, Mode.SORT, capacity, params)
	_turn ^= 3
	_run(list, _clods, Mode.KEEP, 1, params)
	_run(list, _clods, Mode.LIST, capacity, params)
	for substep in SUBSTEPS:
		params.encode_u32(Param.SUBSTEP, substep)
		_run(list, _clods, Mode.PREDICT, awake_limit, params)
		for i in PASSES:
			_run(list, _clods, Mode.SOLVE, awake_limit, params)
			_turn ^= 1
		_run(list, _clods, Mode.FINISH, awake_limit, params)
	_run(list, _clods, Mode.RECORD, awake_limit, params)
	_run(list, _earth, GroundMode.LIST_TILES, TILES, params)
	_run(list, _earth, GroundMode.SLIDE, DirtTerrain.GRID * DirtTerrain.GRID, params)
	_run(list, _earth, GroundMode.APPLY, DirtTerrain.GRID * DirtTerrain.GRID, params)
	_run(list, _earth, GroundMode.COPY_TOPS, DirtTerrain.CHUNKS * DirtTerrain.CHUNKS * DirtTerrain.CHUNK_POINTS * DirtTerrain.CHUNK_POINTS, params)
	_device.compute_list_end()
	_device.buffer_get_data_async(_state, _on_state.bind(_tick))
	if _tick <= _watch_until:
		_device.buffer_get_data_async(_ground, _on_ground.bind(_tick))
		_device.buffer_get_data_async(_soils, _on_soils)
		_device.buffer_get_data_async(_tiles, _on_tiles, 0, TILES * 4)
		_device.buffer_get_data_async(_tops, _terrain.on_tops)


func _draw_between(fraction: float) -> void:
	var list := _device.compute_list_begin()
	_run(list, _clods, Mode.DRAW, awake_limit, _params(0.0, fraction))
	_device.compute_list_end()


func _bind(list: int, program: Program, mode: int, params: PackedByteArray) -> void:
	_device.compute_list_bind_compute_pipeline(list, program.pipelines[mode])
	_device.compute_list_bind_uniform_set(list, program.sets[_turn], 0)
	_device.compute_list_set_push_constant(list, params, params.size())


func _run(list: int, program: Program, mode: int, threads: int, params: PackedByteArray) -> void:
	_bind(list, program, mode, params)
	_device.compute_list_dispatch(list, ceili(float(threads) / GROUP), 1, 1)
	_device.compute_list_add_barrier(list)


func _on_ground(data: PackedByteArray, tick: int) -> void:
	_terrain.on_ground(data.to_vector2_array(), tick)


func _on_soils(data: PackedByteArray) -> void:
	_terrain.on_soils(data.to_int32_array())


func _on_tiles(data: PackedByteArray) -> void:
	_terrain.on_tiles(data.to_int32_array())


func _on_state(data: PackedByteArray, tick: int) -> void:
	is_ground_moving = data.decode_u32(12) > 0
	if is_ground_moving:
		_watch_until = maxi(_watch_until, tick + WATCH)
	live = data.decode_u32(0)
	awake = data.decode_u32(4)
	moving = data.decode_u32(16)
	lost = data.decode_u32(20)
	for i in MACHINES:
		var loads := data.slice(28 + i * KINDS * 4, 28 + (i + 1) * KINDS * 4).to_int32_array()
		machines[i].load_dirt = Array(loads).reduce(func(total: int, load: int) -> int: return total + load) / DIRT_UNITS
		if machines[i].load_dirt > 0.0:
			machines[i].load_kind = Array(loads).find(Array(loads).max())
		machines[i].cut_firm = data.decode_u32(28 + (MACHINES * KINDS + i) * 4) / DIRT_UNITS
		machines[i].cut_loose = data.decode_u32(28 + (MACHINES * (KINDS + 1) + i) * 4) / DIRT_UNITS
	var shifts := mini(data.decode_u32(SHIFTS_AT), SHIFTS)
	if shifts > 0:
		var list := data.slice(SHIFT_LIST_AT, SHIFT_LIST_AT + shifts * 32).to_vector4_array()
		for i in shifts:
			var place := list[i * 2]
			var motion := list[i * 2 + 1]
			shifted.emit(Vector3(place.x, place.y, place.z), Vector3(motion.x, motion.y, motion.z), place.w / Vehicle.VOLUME_PER_DIRT, roundi(motion.w))


func _free_all() -> void:
	for program: Program in [_clods, _earth]:
		_device.free_rid(program.shader)
	for made in _made:
		_device.free_rid(made)
	_terrain.surface.texture_rd_rid = RID()
	_device.free_rid(_surface)

class_name GpuClods
extends MultiMeshInstance3D

enum Mode { BEGIN, COUNT, SUM_BLOCKS, SCAN_SUMS, SCAN_BLOCKS, SORT, KEEP, LIST, PREDICT, SOLVE, FINISH, RECORD, DRAW }
enum GroundMode { CUT, LIST_TILES, SLIDE, APPLY, COPY_PATCH }

const CLOD_STEP := preload("res://prototype/clod_step.glsl")
const GROUND_STEP := preload("res://prototype/ground_step.glsl")
const LOOKS := preload("res://prototype/clod_draw.gdshader")
const GROUP := 64
const TABLE := 1 << 18
const BLOCK := 512
const BOXES := 8
const FLOATS_PER_BOX := 52
const SUBSTEPS := 4
const PASSES := 3
const DIRT_UNITS := 4096.0
const DIRT_PER_CUBE := 5.585
const RADII := Vector2(0.13, 0.28)
const CUT_CELLS := 32
const FIRST_TICK := 1000


class Solid:
	var half: Vector3
	var before: Transform3D
	var after: Transform3D

	func _init(size: Vector3, from: Transform3D, to: Transform3D) -> void:
		half = size / 2.0
		before = from
		after = to


class Machine:
	var solids: Array[Solid] = []
	var pile: Solid
	var blade: Solid
	var center: Vector3
	var reach: float
	var is_busy: bool


class Program:
	var shader: RID
	var pipelines: Array[RID] = []
	var sets: Array[RID] = []


var capacity := 0
var awake_limit := 0
var settles := true
var live := 0
var awake := 0
var moving := 0
var lost := 0
var load_dirt := 0.0
var cut_firm := 0.0
var cut_loose := 0.0

var _ground: GpuGround
var _device: RenderingDevice
var _clods := Program.new()
var _earth := Program.new()
var _made: Array[RID] = []
var _positions: Array[RID] = []
var _boxes: RID
var _state: RID
var _turn := 0
var _tick := FIRST_TICK


func setup(ground: GpuGround, most: int, places := PackedVector4Array()) -> void:
	_ground = ground
	capacity = most
	live = places.size()
	var chunks := MultiMesh.new()
	chunks.transform_format = MultiMesh.TRANSFORM_3D
	chunks.mesh = _chunk()
	chunks.custom_aabb = AABB(Vector3(-100, -30, -100), Vector3(200, 130, 200))
	chunks.instance_count = capacity
	multimesh = chunks
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	RenderingServer.call_on_render_thread(_create.bind(places))


func step(machine: Machine, delta: float) -> void:
	RenderingServer.call_on_render_thread(_step.bind(machine, _pack(machine), delta))


func read_positions() -> PackedVector4Array:
	var count := _device.buffer_get_data(_state, 0, 4).decode_u32(0)
	if count == 0:
		return PackedVector4Array()
	return _device.buffer_get_data(_positions[_turn & 1], 0, count * 16).to_vector4_array()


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
	if capacity > 0:
		RenderingServer.call_on_render_thread(_draw_between.bind(Engine.get_physics_interpolation_fraction()))


func _exit_tree() -> void:
	RenderingServer.call_on_render_thread(_free_all)


static func _chunk() -> ArrayMesh:
	var look := ShaderMaterial.new()
	look.shader = LOOKS
	var points: PackedVector3Array = ClodShapes.new(look).hulls[0][0]
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for corner: int in ClodShapes._icosphere(0)[1]:
		surface.add_vertex(points[corner])
	surface.generate_normals()
	surface.set_material(look)
	return surface.commit()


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
	var olds: Array[RID] = [_buffer(size, _padded(ids.to_byte_array(), size)), _buffer(size)]
	var velocities: Array[RID] = [_buffer(size), _buffer(size)]
	var keys: Array[RID] = [_buffer(capacity * 4), _buffer(capacity * 4)]
	_boxes = _buffer((SUBSTEPS * BOXES + 2) * FLOATS_PER_BOX * 4)
	_state = _buffer(48, PackedInt32Array([places.size(), 0, spare.size(), 0, 0, 0, 0, 0, 0, 0, 0, 0]).to_byte_array())
	var shared: Array[RID] = [_buffer(TABLE * 4), _buffer(TABLE / BLOCK * 4), _buffer((TABLE + 1) * 4), _boxes, _state,
		_buffer(size, spins.to_byte_array()), _buffer(size, start), _buffer(size, start), RenderingServer.multimesh_get_buffer_rd_rid(multimesh.get_rid()),
		_buffer(capacity * 4, _padded(spare.to_byte_array(), capacity * 4)), _buffer(capacity * 4), _buffer(size)]
	var earth := _ground.create(_device)
	_load(_clods, CLOD_STEP, Mode.size())
	_load(_earth, GROUND_STEP, GroundMode.size())
	for turn in 4:
		var at := turn & 1
		var sorted := turn >> 1
		var buffers: Array[RID] = [_positions[at], _positions[1 - at], olds[sorted], olds[1 - sorted],
			velocities[sorted], velocities[1 - sorted], keys[sorted], keys[1 - sorted]]
		buffers.append_array(shared)
		var uniforms: Array[RDUniform] = []
		for i in buffers.size():
			uniforms.append(uniform_of(buffers[i], i))
		uniforms.append_array(earth)
		for program: Program in [_clods, _earth]:
			program.sets.append(_device.uniform_set_create(uniforms, program.shader, 0))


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


static func _pack(machine: Machine) -> PackedFloat32Array:
	var floats := PackedFloat32Array()
	for substep in SUBSTEPS:
		for i in BOXES:
			if i < machine.solids.size():
				var solid := machine.solids[i]
				_pack_box(floats, solid.before.interpolate_with(solid.after, float(substep) / SUBSTEPS),
					solid.before.interpolate_with(solid.after, float(substep + 1) / SUBSTEPS), solid.half)
			else:
				_pack_box(floats, Transform3D.IDENTITY, Transform3D.IDENTITY, Vector3.ZERO)
	for solid: Solid in [machine.pile, machine.blade]:
		_pack_box(floats, solid.before, solid.after, solid.half)
	return floats


static func _pack_box(floats: PackedFloat32Array, before: Transform3D, after: Transform3D, half: Vector3) -> void:
	for frame: Transform3D in [after.affine_inverse(), after, before]:
		for column: Vector3 in [frame.basis.x, frame.basis.y, frame.basis.z]:
			floats.append_array([column.x, column.y, column.z, 0.0])
		floats.append_array([frame.origin.x, frame.origin.y, frame.origin.z, 1.0])
	floats.append_array([half.x, half.y, half.z, 0.0])


func _params(machine: Machine, delta: float, fraction: float) -> PackedByteArray:
	var params := PackedByteArray()
	params.resize(64)
	if machine != null:
		var cut_from := Vector2i((Vector2(machine.blade.after.origin.x, machine.blade.after.origin.z) / GpuGround.CELL).round()) + Vector2i.ONE * (GpuGround.GRID / 2 - CUT_CELLS / 2)
		var patch_from := GpuGround.patch_corner(machine.center)
		for i in 3:
			params.encode_float(i * 4, machine.center[i])
		params.encode_float(12, machine.reach)
		params.encode_s32(16, cut_from.x)
		params.encode_s32(20, cut_from.y)
		params.encode_s32(24, patch_from.x)
		params.encode_s32(28, patch_from.y)
		params.encode_u32(56, int(machine.is_busy))
	params.encode_u32(32, capacity)
	params.encode_u32(36, awake_limit)
	params.encode_u32(40, _tick)
	params.encode_float(48, delta)
	params.encode_float(52, fraction)
	params.encode_u32(60, int(settles))
	return params


func _step(machine: Machine, boxes: PackedFloat32Array, delta: float) -> void:
	_tick += 1
	var bytes := boxes.to_byte_array()
	_device.buffer_update(_boxes, 0, bytes.size(), bytes)
	var params := _params(machine, delta / SUBSTEPS, 1.0)
	var list := _device.compute_list_begin()
	_run(list, _clods, Mode.BEGIN, 1, params)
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
		params.encode_u32(44, substep)
		_run(list, _clods, Mode.PREDICT, awake_limit, params)
		for i in PASSES:
			_run(list, _clods, Mode.SOLVE, awake_limit, params)
			_turn ^= 1
		_run(list, _clods, Mode.FINISH, awake_limit, params)
	_run(list, _clods, Mode.RECORD, awake_limit, params)
	_run(list, _earth, GroundMode.LIST_TILES, GpuGround.TILES, params)
	_run(list, _earth, GroundMode.SLIDE, GpuGround.GRID * GpuGround.GRID, params)
	_run(list, _earth, GroundMode.APPLY, GpuGround.GRID * GpuGround.GRID, params)
	_run(list, _earth, GroundMode.COPY_PATCH, GpuGround.PATCH * GpuGround.PATCH, params)
	_device.compute_list_end()
	_device.buffer_get_data_async(_state, _on_state)
	_device.buffer_get_data_async(_ground.patch, _ground.on_patch)


func _draw_between(fraction: float) -> void:
	var list := _device.compute_list_begin()
	_run(list, _clods, Mode.DRAW, awake_limit, _params(null, 0.0, fraction))
	_device.compute_list_end()


func _bind(list: int, program: Program, mode: int, params: PackedByteArray) -> void:
	_device.compute_list_bind_compute_pipeline(list, program.pipelines[mode])
	_device.compute_list_bind_uniform_set(list, program.sets[_turn], 0)
	_device.compute_list_set_push_constant(list, params, params.size())


func _run(list: int, program: Program, mode: int, threads: int, params: PackedByteArray) -> void:
	_bind(list, program, mode, params)
	_device.compute_list_dispatch(list, ceili(float(threads) / GROUP), 1, 1)
	_device.compute_list_add_barrier(list)


func _on_state(data: PackedByteArray) -> void:
	live = data.decode_u32(0)
	awake = data.decode_u32(4)
	load_dirt = data.decode_u32(16) / DIRT_UNITS
	moving = data.decode_u32(20)
	lost = data.decode_u32(24)
	cut_firm = data.decode_u32(28) / DIRT_UNITS
	cut_loose = data.decode_u32(32) / DIRT_UNITS


func _free_all() -> void:
	for program: Program in [_clods, _earth]:
		_device.free_rid(program.shader)
	for made in _made:
		_device.free_rid(made)
	_ground.free_all()

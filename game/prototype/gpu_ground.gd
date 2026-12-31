class_name GpuGround
extends Node3D

const LOOKS := preload("res://prototype/ground_draw.gdshader")
const GRID := 384
const CELL := 0.5
const TILES := 576
const PATCH := 65
const PATCH_HEADER := 16
const PATCH_SNAP := 8
const CHUNKS := 8
const FIRST_BINDING := 20
const LOOSE_FILL := 0.8
const DEEPEST_DIG := 1.0
const CHANGE_UNITS := 1048576.0

var patch: RID
var _device: RenderingDevice
var _made: Array[RID] = []
var _ground: RID
var _change: RID
var _pending: RID
var _surface: RID
var _texture := Texture2DRD.new()
var _start_heights := PackedVector2Array()
var _body := StaticBody3D.new()
var _shape := HeightMapShape3D.new()
var _seen := PackedByteArray()
var _heights := PackedFloat32Array()
var _corner := Vector2.ZERO


func setup(is_flat: bool, near: Vector3) -> void:
	for z in GRID:
		for x in GRID:
			var at := Vector2(x, z) * CELL - Vector2.ONE * GRID * CELL / 2.0
			_start_heights.append(Vector2.ZERO if is_flat else Vector2(WorldMap.height_at(at.x, at.y), maxf(0.0, WorldMap.loose_at(at.x, at.y))))
	_add_looks()
	_body.collision_layer = DirtTerrain.LAYER
	var collider := CollisionShape3D.new()
	_shape.map_width = PATCH
	_shape.map_depth = PATCH
	collider.shape = _shape
	collider.scale = Vector3.ONE * CELL
	_body.add_child(collider)
	add_child(_body)
	_use_patch(_first_patch(patch_corner(near)))


func height_at(at: Vector3) -> float:
	var place := (Vector2(at.x, at.z) - _corner) / CELL
	var cell := Vector2i(place.clamp(Vector2.ZERO, Vector2.ONE * (PATCH - 2)))
	var part := (place - Vector2(cell)).clamp(Vector2.ZERO, Vector2.ONE)
	var i := cell.y * PATCH + cell.x
	return lerpf(lerpf(_heights[i], _heights[i + 1], part.x), lerpf(_heights[i + PATCH], _heights[i + PATCH + 1], part.x), part.y)


func start_height(at: Vector2) -> float:
	var cell := Vector2i((at / CELL).round()) + Vector2i.ONE * (GRID / 2)
	var here := _start_heights[cell.y * GRID + cell.x]
	return here.x + here.y


func floor_at(at: Vector3) -> float:
	var cell := (Vector2i((Vector2(at.x, at.z) / CELL).round()) + Vector2i.ONE * (GRID / 2)).clampi(0, GRID - 1)
	return _start_heights[cell.y * GRID + cell.x].x - DEEPEST_DIG


static func patch_corner(around: Vector3) -> Vector2i:
	var cell := Vector2i((Vector2(around.x, around.z) / CELL).round()) + Vector2i.ONE * (GRID / 2 - PATCH / 2)
	return (cell / PATCH_SNAP) * PATCH_SNAP


func create(device: RenderingDevice) -> Array[RDUniform]:
	_device = device
	var natural := PackedFloat32Array()
	var looks := PackedFloat32Array()
	for here in _start_heights:
		natural.append(here.x)
		looks.append_array([here.x + here.y, here.y, 0.0, 0.0])
	var cells := GRID * GRID
	_ground = _buffer(cells * 8, _start_heights.to_byte_array())
	_change = _buffer(cells * 4)
	_pending = _buffer(cells * 4)
	patch = _buffer(PATCH_HEADER + PATCH * PATCH * 4)
	var buffers: Array[RID] = [_ground, _buffer(cells * 4, natural.to_byte_array()), _change, _buffer(cells * 8), _pending, _buffer(TILES * 12), patch]
	var format := RDTextureFormat.new()
	format.width = GRID
	format.height = GRID
	format.format = RenderingDevice.DATA_FORMAT_R32G32B32A32_SFLOAT
	format.usage_bits = RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_CAN_UPDATE_BIT
	_surface = device.texture_create(format, RDTextureView.new(), [looks.to_byte_array()])
	_texture.texture_rd_rid = _surface
	var uniforms: Array[RDUniform] = []
	for i in buffers.size():
		uniforms.append(GpuClods.uniform_of(buffers[i], FIRST_BINDING + i))
	uniforms.append(GpuClods.uniform_of(_surface, FIRST_BINDING + buffers.size(), RenderingDevice.UNIFORM_TYPE_IMAGE))
	return uniforms


func on_patch(data: PackedByteArray) -> void:
	if data != _seen:
		_seen = data
		_use_patch(data)


func dirt() -> float:
	var total := 0.0
	for here in _read_vectors(_ground):
		total += (here.x + here.y * LOOSE_FILL) * CELL * CELL
	for waiting in _device.buffer_get_data(_pending).to_float32_array():
		total += waiting
	for change in _device.buffer_get_data(_change).to_int32_array():
		total += change / CHANGE_UNITS
	return total


func dug_depth() -> float:
	var deepest := 0.0
	var now := _read_vectors(_ground)
	for i in now.size():
		deepest = maxf(deepest, _start_heights[i].x - now[i].x)
	return deepest


func free_all() -> void:
	_texture.texture_rd_rid = RID()
	_device.free_rid(_surface)
	for made in _made:
		_device.free_rid(made)


func _read_vectors(buffer: RID) -> PackedVector2Array:
	return _device.buffer_get_data(buffer).to_vector2_array()


func _buffer(size: int, data := PackedByteArray()) -> RID:
	if data.is_empty():
		data.resize(size)
	var made := _device.storage_buffer_create(size, data)
	_made.append(made)
	return made


func _first_patch(corner: Vector2i) -> PackedByteArray:
	var floats := PackedFloat32Array([(corner.x - GRID / 2) * CELL, (corner.y - GRID / 2) * CELL, 0.0, 0.0])
	for z in PATCH:
		for x in PATCH:
			var cell := (corner + Vector2i(x, z)).clampi(0, GRID - 1)
			var here := _start_heights[cell.y * GRID + cell.x]
			floats.append(here.x + here.y)
	return floats.to_byte_array()


func _use_patch(data: PackedByteArray) -> void:
	var floats := data.to_float32_array()
	_corner = Vector2(floats[0], floats[1])
	_heights = floats.slice(4)
	var scaled := _heights.duplicate()
	for i in scaled.size():
		scaled[i] /= CELL
	_shape.map_data = scaled
	var middle := _corner + Vector2.ONE * (PATCH - 1) * CELL / 2.0
	_body.position = Vector3(middle.x, 0.0, middle.y)


func _add_looks() -> void:
	var material := ShaderMaterial.new()
	material.shader = LOOKS
	material.set_shader_parameter("surface", _texture)
	var size := GRID * CELL / CHUNKS
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE * size
	plane.subdivide_width = GRID / CHUNKS - 1
	plane.subdivide_depth = GRID / CHUNKS - 1
	plane.material = material
	for z in CHUNKS:
		for x in CHUNKS:
			var chunk := MeshInstance3D.new()
			chunk.mesh = plane
			chunk.position = Vector3(x + 0.5 - CHUNKS / 2.0, 0.0, z + 0.5 - CHUNKS / 2.0) * size
			chunk.custom_aabb = AABB(Vector3(-size / 2.0, -27.0, -size / 2.0), Vector3(size, 60.0, size))
			chunk.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(chunk)

class_name Grass
extends GroundCover
## Low poly tufts.

## Tufts are drawn in square chunks, so the ones out of view or far away are skipped.
const CHUNK := 16
const CHUNKS := DirtTerrain.HALF * 2 / CHUNK
const TUFTS_PER_CELL := 8
const EDGE := DirtTerrain.HALF - 2.0
const MAX_SLOPE := 0.7
const FADE_START := 75.0
const FADE_END := 115.0

var _material := ShaderMaterial.new()


func _ready() -> void:
	_material.shader = preload("res://shaders/grass.gdshader")
	_material.set_shader_parameter("fade_start", FADE_START)
	_material.set_shader_parameter("fade_end", FADE_END)
	var ground := _terrain.material_override as ShaderMaterial
	if ground == null:
		return
	for parameter: StringName in [&"grain", &"grass_dark", &"grass_light"]:
		var value: Variant = ground.get_shader_parameter(parameter)
		if value == null:
			value = RenderingServer.shader_get_parameter_default(ground.shader.get_rid(), parameter)
		_material.set_shader_parameter(parameter, value)


func _plant() -> void:
	# Own generators: the tests seed the global one.
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var clumps := FastNoiseLite.new()
	clumps.seed = 12
	clumps.frequency = 0.05
	_buffers.resize(CHUNKS * CHUNKS)
	for cz in CELLS:
		for cx in CELLS:
			_first.append(_spots.size())
			var corner := Vector2(cx, cz) * CELL - Vector2.ONE * DirtTerrain.HALF
			var density := clampf(0.5 + clumps.get_noise_2dv(corner) * 1.8, 0.08, 0.95)
			if WorldMap.on_ramp(corner.x, corner.y):
				density *= 0.3
			for i in TUFTS_PER_CELL:
				if rng.randf() < density:
					_plant_one(corner + Vector2(rng.randf(), rng.randf()) * CELL, rng.randf_range(0.7, 1.3), rng.randf() * TAU, cz * CELL / CHUNK * CHUNKS + cx * CELL / CHUNK)


func _plant_one(at: Vector2, size: float, yaw: float, chunk: int) -> void:
	if maxf(absf(at.x), absf(at.y)) > EDGE or _on_shore(at) or WorldMap.loose_at(at.x, at.y) > 0.0 or WorldMap.slope_at(at.x, at.y) > MAX_SLOPE or _on_ledge(at):
		return
	_add(at, size, yaw, chunk)


func _build_meshes() -> void:
	var tuft := _tuft_mesh()
	for buffer in _buffers:
		_meshes.append(_multimesh(tuft, buffer))
		if buffer.is_empty():
			continue
		var node := MultiMeshInstance3D.new()
		node.multimesh = _meshes[-1]
		node.material_override = _material
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# Measured to the middle of the chunk, so leave room for its near corner.
		node.visibility_range_end = FADE_END + CHUNK
		add_child(node)


## Six leaning blades of one triangle each. UV.y runs from root to tip.
static func _tuft_mesh() -> ArrayMesh:
	var points := PackedVector3Array()
	var uvs := PackedVector2Array()
	for i in 6:
		var out := Vector3.RIGHT.rotated(Vector3.UP, i * TAU / 6.0 + (i % 2) * 0.35)
		var side := out.cross(Vector3.UP) * 0.11
		var root := out * 0.1
		var tip := out * (0.42 if i % 2 else 0.24) + Vector3.UP * (0.6 if i % 2 else 0.9)
		points.append_array([root - side, tip, root + side])
		uvs.append_array([Vector2.ZERO, Vector2.DOWN, Vector2.ZERO])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

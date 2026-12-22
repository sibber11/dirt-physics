class_name Water
extends Node3D
## Still water in the river and the side canal: one sheet at WorldMap.WATER_LEVEL.
## Nothing flows. Digging through a bank floods only what lies inside the strip.

## Reaches under the banks, so the edge of the sheet stays buried.
const HALF_WIDTH := 10.0
const FACET := 2.5
const ACROSS := 8
const JITTER := 0.6
const MURK := Color(0.04, 0.25, 0.3, 0.55)

var _vertices := PackedVector3Array()
var _colors := PackedColorArray()
var _flow := PackedVector2Array()
var _random := RandomNumberGenerator.new()
var _tint := ColorRect.new()


## How far a point is below the water surface. 0 when it is above it or away from the canals.
static func depth_at(pos: Vector3) -> float:
	if pos.y >= WorldMap.WATER_LEVEL or maxf(absf(pos.x), absf(pos.z)) > DirtTerrain.HALF:
		return 0.0
	return WorldMap.WATER_LEVEL - pos.y if WorldMap.channel_distance(pos.x, pos.z) <= HALF_WIDTH else 0.0


func _init() -> void:
	# Its own generator: the global one is seeded by the tests.
	_random.seed = 7
	var mouth := Vector2(_mouth_x(-HALF_WIDTH), _mouth_x(HALF_WIDTH))
	var half := float(DirtTerrain.HALF)
	# The river has columns exactly where the canal's first row starts, so the two share vertices.
	var columns := _spread(-half, mouth.x, ceili((mouth.x + half) / FACET))
	columns.append_array(_spread(mouth.x, mouth.y, ACROSS).slice(1))
	columns.append_array(_spread(mouth.y, half, ceili((half - mouth.y) / FACET)).slice(1))
	_add_river(columns)
	_add_canal(_spread(mouth.x, mouth.y, ACROSS))

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _vertices
	arrays[Mesh.ARRAY_COLOR] = _colors
	arrays[Mesh.ARRAY_TEX_UV] = _flow
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var material := ShaderMaterial.new()
	material.shader = preload("res://shaders/water.gdshader")
	var sheet := MeshInstance3D.new()
	sheet.mesh = mesh
	sheet.material_override = material
	sheet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# The shader lifts the flat sheet into waves.
	sheet.extra_cull_margin = 1.0
	sheet.position.y = WorldMap.WATER_LEVEL
	add_child(sheet)

	# Colours the view while the camera is under water. Below layer 0, so the HUD stays clear.
	var layer := CanvasLayer.new()
	layer.layer = -1
	add_child(layer)
	_tint.color = MURK
	_tint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tint.set_anchors_preset(Control.PRESET_FULL_RECT)
	_tint.visible = false
	layer.add_child(_tint)


func _process(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	_tint.visible = is_visible_in_tree() and camera != null and depth_at(camera.global_position) > 0.0


## Where a side of the canal meets the river's southern edge.
static func _mouth_x(side: float) -> float:
	var x := WorldMap.canal_x(0.0) + side
	for i in 12:
		x = WorldMap.canal_x(WorldMap.river_z(x) + HALF_WIDTH) + side
	return x


static func _spread(from: float, to: float, steps: int) -> PackedFloat32Array:
	var values := PackedFloat32Array()
	for i in steps + 1:
		values.append(lerpf(from, to, float(i) / steps))
	return values


func _add_river(columns: PackedFloat32Array) -> void:
	var points := PackedVector3Array()
	var along := PackedFloat32Array()
	for i in columns.size():
		for j in ACROSS + 1:
			var x := columns[i]
			var inside := i > 0 and i < columns.size() - 1 and j > 0 and j < ACROSS
			var nudge := _nudge() if inside else Vector3.ZERO
			points.append(Vector3(x, 0, WorldMap.river_z(x) - HALF_WIDTH + j * 2.0 * HALF_WIDTH / ACROSS) + nudge)
			along.append(x + nudge.x)
	_add_grid(points, along, columns.size())


func _add_canal(mouth: PackedFloat32Array) -> void:
	var points := PackedVector3Array()
	var along := PackedFloat32Array()
	var rows := ceili((DirtTerrain.HALF - WorldMap.river_z(mouth[0]) - HALF_WIDTH) / FACET)
	for i in rows + 1:
		# Reversed, so both grids wind the same way.
		for j in range(ACROSS, -1, -1):
			var start := WorldMap.river_z(mouth[j]) + HALF_WIDTH
			var z := lerpf(start, DirtTerrain.HALF, float(i) / rows)
			var x := mouth[j] if i == 0 else WorldMap.canal_x(z) - HALF_WIDTH + j * 2.0 * HALF_WIDTH / ACROSS
			var inside := i > 0 and i < rows and j > 0 and j < ACROSS
			var nudge := _nudge() if inside else Vector3.ZERO
			points.append(Vector3(x, 0, z) + nudge)
			# Carries on from the river's own value, so the waves have no seam at the mouth.
			along.append(mouth[j] + z - start + nudge.z)
	_add_grid(points, along, rows + 1)


func _nudge() -> Vector3:
	return Vector3(_random.randf_range(-JITTER, JITTER), 0, _random.randf_range(-JITTER, JITTER))


func _add_grid(points: PackedVector3Array, along: PackedFloat32Array, lines: int) -> void:
	for i in lines - 1:
		for j in ACROSS:
			var a := i * (ACROSS + 1) + j
			var b := a + ACROSS + 1
			var corners := [a, b, b + 1, a, b + 1, a + 1] if (i + j) % 2 == 0 else [a, b, a + 1, b, b + 1, a + 1]
			for k in 6:
				var at: int = corners[k]
				if k % 3 == 0:
					_colors.append(Color(_random.randf(), 0, 0))
				else:
					_colors.append(_colors[-1])
				_vertices.append(points[at])
				_flow.append(Vector2(along[at], 0))

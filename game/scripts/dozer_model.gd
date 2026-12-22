class_name DozerModel
extends Node3D
## Low poly bulldozer built from flat shaded prisms. Forward is -Z, y = 0 is the bottom of the tracks.

const YELLOW := Color(0.93, 0.62, 0.06)
const DARK_YELLOW := Color(0.72, 0.45, 0.04)
const STEEL := Color(0.42, 0.43, 0.45)
const BLACK := Color(0.07, 0.07, 0.08)
const GLASS := Color(0.2, 0.36, 0.44)
const LAMP := Color(1.0, 0.95, 0.75)
const TRACK_X := 2.25
const TRACK_WIDTH := 1.3
const PADS := 26
## The track is two half circles joined by straight runs.
const WHEEL := 0.95
const RUN := 6.0

## Moves up and down with the blade. Its origin is the middle of the cutting edge.
var blade := Node3D.new()
var _pads := MultiMesh.new()
var _st: SurfaceTool
var _material := StandardMaterial3D.new()
var _travel := [0.0, 0.0]


func _init() -> void:
	_material.vertex_color_use_as_albedo = true
	_material.vertex_color_is_srgb = true
	_material.roughness = 0.75
	_add_mesh(self, _build(_body))
	_add_mesh(blade, _build(_blade))
	add_child(blade)
	_pads.transform_format = MultiMesh.TRANSFORM_3D
	_pads.mesh = _build(_pad)
	_pads.instance_count = PADS * 2
	var tracks := MultiMeshInstance3D.new()
	tracks.multimesh = _pads
	# The pads move every frame, so give them fixed bounds.
	tracks.custom_aabb = AABB(Vector3(-4, -1, -5), Vector3(8, 4, 10))
	add_child(tracks)
	roll(0.0, 0.0)


## Moves the track pads by the distance each side has travelled.
func roll(left: float, right: float) -> void:
	var length := RUN * 2.0 + TAU * WHEEL
	for side in 2:
		_travel[side] = fposmod(_travel[side] + [left, right][side], length)
		for i in PADS:
			var at := _along(fposmod(_travel[side] + i * length / PADS, length))
			at.origin.x = TRACK_X * (side * 2 - 1)
			_pads.set_instance_transform(side * PADS + i, at)


## Point on the track loop. The bottom run moves backwards.
func _along(d: float) -> Transform3D:
	var angle := 0.0
	var center := Vector3(0, WHEEL, 0)
	if d < RUN:
		center.z = d - RUN / 2.0
	elif d < RUN + PI * WHEEL:
		angle = (d - RUN) / WHEEL
		center.z = RUN / 2.0
	elif d < RUN * 2.0 + PI * WHEEL:
		angle = PI
		center.z = RUN / 2.0 - (d - RUN - PI * WHEEL)
	else:
		angle = PI + (d - RUN * 2.0 - PI * WHEEL) / WHEEL
		center.z = -RUN / 2.0
	var turn := Basis(Vector3.RIGHT, -angle)
	return Transform3D(turn, center + turn * Vector3.DOWN * WHEEL)


func _add_mesh(parent: Node3D, mesh: Mesh) -> void:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	parent.add_child(instance)


func _build(shape: Callable) -> ArrayMesh:
	_st = SurfaceTool.new()
	_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	shape.call()
	var mesh := _st.commit()
	mesh.surface_set_material(0, _material)
	return mesh


## Side outline given as (z, y) points, stretched across x.
func _prism(outline: PackedVector2Array, x: float, width: float, color: Color) -> void:
	if not Geometry2D.is_polygon_clockwise(outline):
		outline.reverse()
	_st.set_color(color)
	var ends: Array[Vector3] = [Vector3(x - width / 2.0, 0, 0), Vector3(x + width / 2.0, 0, 0)]
	var at := func(p: Vector2, end: int) -> Vector3: return ends[end] + Vector3(0, p.y, p.x)
	for i in outline.size():
		var a := outline[i]
		var b := outline[(i + 1) % outline.size()]
		_face([at.call(a, 0), at.call(b, 0), at.call(b, 1), at.call(a, 1)])
	var caps := Geometry2D.triangulate_polygon(outline)
	for i in range(0, caps.size(), 3):
		var t := [outline[caps[i]], outline[caps[i + 1]], outline[caps[i + 2]]]
		if (t[1] - t[0]).cross(t[2] - t[0]) > 0.0:
			t.reverse()
		_face([at.call(t[2], 0), at.call(t[1], 0), at.call(t[0], 0)])
		_face([at.call(t[0], 1), at.call(t[1], 1), at.call(t[2], 1)])


func _box(center: Vector3, size: Vector3, color: Color) -> void:
	var y := Vector2(center.y - size.y / 2.0, center.y + size.y / 2.0)
	var z := Vector2(center.z - size.z / 2.0, center.z + size.z / 2.0)
	_prism([Vector2(z.x, y.x), Vector2(z.y, y.x), Vector2(z.y, y.y), Vector2(z.x, y.y)], center.x, size.x, color)


## Flat polygon, clockwise seen from outside.
func _face(points: Array) -> void:
	_st.set_normal((points[2] - points[0]).cross(points[1] - points[0]).normalized())
	for i in range(1, points.size() - 1):
		for p: Vector3 in [points[0], points[i], points[i + 1]]:
			_st.add_vertex(p)


func _wheel(x: float, y: float, z: float, radius: float, width: float, color: Color) -> void:
	var outline := PackedVector2Array()
	for i in 10:
		outline.append(Vector2(z, y) + Vector2.from_angle(i * TAU / 10.0) * radius)
	_prism(outline, x, width, color)


func _body() -> void:
	# Belly and engine hood with a sloped nose.
	_box(Vector3(0, 1.35, 0.2), Vector3(3.0, 1.1, 7.2), BLACK)
	_prism([Vector2(-3.9, 1.7), Vector2(0.4, 1.7), Vector2(0.4, 3.7), Vector2(-3.4, 3.35), Vector2(-3.9, 2.9)], 0.0, 2.5, YELLOW)
	for i in 4:
		_box(Vector3(0, 2.0 + i * 0.28, -3.93), Vector3(1.9, 0.12, 0.14), BLACK)
	for side: float in [-1.0, 1.0]:
		for i in 3:
			_box(Vector3(side * 1.26, 2.7, -2.7 + i * 0.75), Vector3(0.08, 0.7, 0.4), BLACK)
		# Track frame, wheels and fender.
		_box(Vector3(side * TRACK_X, 0.95, 0), Vector3(0.7, 0.6, 5.4), DARK_YELLOW)
		for z: float in [-3.0, 3.0]:
			_wheel(side * TRACK_X, WHEEL, z, 0.8, 0.9, STEEL)
		for i in 4:
			_wheel(side * TRACK_X, 0.45, -1.8 + i * 1.2, 0.36, 0.9, STEEL)
		_prism([Vector2(-0.6, 2.05), Vector2(3.6, 2.05), Vector2(3.9, 1.75), Vector2(3.9, 2.0), Vector2(3.6, 2.3), Vector2(-0.6, 2.3)], side * 2.1, 1.5, YELLOW)
	# Cab: glass block, corner posts and roof.
	_box(Vector3(0, 2.4, 1.9), Vector3(2.9, 1.0, 3.0), YELLOW)
	_prism([Vector2(0.55, 2.9), Vector2(3.3, 2.9), Vector2(3.2, 5.0), Vector2(0.8, 5.0)], 0.0, 2.5, GLASS)
	for side: float in [-1.27, 1.27]:
		_prism([Vector2(0.45, 2.9), Vector2(0.75, 2.9), Vector2(1.0, 5.0), Vector2(0.7, 5.0)], side, 0.22, YELLOW)
		_prism([Vector2(3.1, 2.9), Vector2(3.4, 2.9), Vector2(3.3, 5.0), Vector2(3.0, 5.0)], side, 0.22, YELLOW)
		_box(Vector3(side, 3.95, 2.0), Vector3(0.16, 2.1, 0.18), YELLOW)
		_box(Vector3(side * 0.7, 5.35, 0.62), Vector3(0.45, 0.28, 0.2), LAMP)
	_prism([Vector2(0.4, 5.0), Vector2(3.6, 5.0), Vector2(3.45, 5.25), Vector2(0.55, 5.25)], 0.0, 3.0, DARK_YELLOW)
	# Exhaust.
	_wheel_up(Vector3(0.7, 3.5, -1.4), 0.17, 1.5, STEEL)
	_wheel_up(Vector3(0.7, 4.0, -1.4), 0.25, 0.7, BLACK)


## Upright six sided post.
func _wheel_up(base: Vector3, radius: float, height: float, color: Color) -> void:
	_st.set_color(color)
	var ring := func(i: int, y: float) -> Vector3:
		return base + Vector3(cos(i * TAU / 6.0) * radius, y, sin(i * TAU / 6.0) * radius)
	var top := []
	for i in 6:
		_face([ring.call(i, 0.0), ring.call(i, height), ring.call(i + 1, height), ring.call(i + 1, 0.0)])
		top.append(ring.call(i, height))
	_face(top)


func _blade() -> void:
	# Curved plate, steel edge, end plates that hold the dirt in, and push arms.
	_prism([Vector2(-0.25, 0.0), Vector2(0.1, 0.0), Vector2(0.5, 1.0), Vector2(0.5, 2.0), Vector2(0.15, 3.1),
		Vector2(-0.15, 3.1), Vector2(0.2, 2.0), Vector2(0.2, 1.0)], 0.0, 7.4, YELLOW)
	_box(Vector3(0, 0.12, -0.2), Vector3(7.5, 0.3, 0.2), STEEL)
	for side: float in [-1.0, 1.0]:
		_prism([Vector2(-0.9, 0.0), Vector2(0.4, 0.0), Vector2(0.5, 2.0), Vector2(0.15, 3.1), Vector2(-0.3, 2.9)], side * 3.7, 0.16, DARK_YELLOW)
		_box(Vector3(side * 3.15, 0.85, 3.0), Vector3(0.3, 0.45, 5.4), DARK_YELLOW)
		_prism([Vector2(0.4, 2.3), Vector2(0.4, 2.55), Vector2(2.2, 2.05), Vector2(2.2, 1.8)], side * 0.8, 0.25, STEEL)


func _pad() -> void:
	_box(Vector3(0, 0.05, 0), Vector3(TRACK_WIDTH, 0.14, 0.62), Color(0.16, 0.16, 0.17))
	_box(Vector3(0, -0.06, 0), Vector3(TRACK_WIDTH, 0.12, 0.12), Color(0.24, 0.24, 0.25))

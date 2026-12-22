class_name LowPoly
extends RefCounted
## Builds flat shaded meshes, coloured per vertex, out of simple solids.

## Colours the machines share.
const STEEL := Color(0.42, 0.43, 0.45)
const BLACK := Color(0.07, 0.07, 0.08)
const GLASS := Color(0.2, 0.36, 0.44)
const LAMP := Color(1.0, 0.95, 0.75)
const SOIL := Color(0.33, 0.25, 0.18)

var material := StandardMaterial3D.new()
var _st: SurfaceTool


func _init() -> void:
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	material.roughness = 0.75


## The solids that `shape` adds become one mesh.
func build(shape: Callable) -> ArrayMesh:
	_st = SurfaceTool.new()
	_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	shape.call()
	var mesh := _st.commit()
	mesh.surface_set_material(0, material)
	return mesh


## Builds a mesh and shows it under `parent`.
func add(parent: Node3D, shape: Callable) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = build(shape)
	parent.add_child(instance)
	return instance


## Side outline given as (z, y) points, stretched across x.
func prism(outline: PackedVector2Array, x: float, width: float, color: Color) -> void:
	if not Geometry2D.is_polygon_clockwise(outline):
		outline.reverse()
	_st.set_color(color)
	var ends: Array[Vector3] = [Vector3(x - width / 2.0, 0, 0), Vector3(x + width / 2.0, 0, 0)]
	var at := func(p: Vector2, end: int) -> Vector3: return ends[end] + Vector3(0, p.y, p.x)
	for i in outline.size():
		var a := outline[i]
		var b := outline[(i + 1) % outline.size()]
		face([at.call(a, 0), at.call(a, 1), at.call(b, 1), at.call(b, 0)])
	var caps := Geometry2D.triangulate_polygon(outline)
	for i in range(0, caps.size(), 3):
		var t := [outline[caps[i]], outline[caps[i + 1]], outline[caps[i + 2]]]
		if (t[1] - t[0]).cross(t[2] - t[0]) < 0.0:
			t.reverse()
		face([at.call(t[2], 0), at.call(t[1], 0), at.call(t[0], 0)])
		face([at.call(t[0], 1), at.call(t[1], 1), at.call(t[2], 1)])


func box(center: Vector3, size: Vector3, color: Color) -> void:
	var y := Vector2(center.y - size.y / 2.0, center.y + size.y / 2.0)
	var z := Vector2(center.z - size.z / 2.0, center.z + size.z / 2.0)
	prism([Vector2(z.x, y.x), Vector2(z.y, y.x), Vector2(z.y, y.y), Vector2(z.x, y.y)], center.x, size.x, color)


## Colour of the faces added next.
func tint(color: Color) -> void:
	_st.set_color(color)


## Flat polygon, clockwise seen from outside.
func face(points: Array) -> void:
	_st.set_normal((points[2] - points[0]).cross(points[1] - points[0]).normalized())
	for i in range(1, points.size() - 1):
		for p: Vector3 in [points[0], points[i], points[i + 1]]:
			_st.add_vertex(p)


func wheel(x: float, y: float, z: float, radius: float, width: float, color: Color) -> void:
	var outline := PackedVector2Array()
	for i in 10:
		outline.append(Vector2(z, y) + Vector2.from_angle(i * TAU / 10.0) * radius)
	prism(outline, x, width, color)


## Upright six sided post.
func wheel_up(base: Vector3, radius: float, height: float, color: Color) -> void:
	lathe(base, [Vector2(radius, 0.0), Vector2(radius, height)], 6, color)


## Upright turned solid. The profile lists (radius, height) from the bottom up; only the last
## radius may be 0, for a point. `underside` closes the bottom, for solids seen from below.
func lathe(base: Vector3, profile: PackedVector2Array, sides: int, color: Color, underside := false, turn := 0.0) -> void:
	_st.set_color(color)
	var ring := func(i: int, p: Vector2) -> Vector3:
		var angle := i * TAU / sides + turn
		return base + Vector3(cos(angle) * p.x, p.y, sin(angle) * p.x)
	for band in profile.size() - 1:
		var low := profile[band]
		var high := profile[band + 1]
		for i in sides:
			if high.x > 0.0:
				face([ring.call(i, low), ring.call(i + 1, low), ring.call(i + 1, high), ring.call(i, high)])
			else:
				face([ring.call(i, low), ring.call(i + 1, low), ring.call(i, high)])
	var top := []
	var bottom := []
	for i in sides:
		top.append(ring.call(i, profile[-1]))
		bottom.push_front(ring.call(i, profile[0]))
	if profile[-1].x > 0.0:
		face(top)
	if underside:
		face(bottom)


## A lumpy ball of leaves, given as (width, height) radii.
func ball(center: Vector3, radii: Vector2, color: Color) -> void:
	var profile := PackedVector2Array()
	for p: Vector2 in [Vector2(0.5, -0.85), Vector2(1.0, -0.2), Vector2(0.85, 0.5), Vector2(0.35, 1.0)]:
		profile.append(p * radii)
	lathe(center, profile, 7, color, true, center.x)

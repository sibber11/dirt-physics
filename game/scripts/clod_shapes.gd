class_name ClodShapes
extends RefCounted
## Broken-soil shapes: a few deep fracture planes cut a blob, which is then stretched and roughened.
## Every shape has a mean radius of about 1 and comes in three levels of detail.

const COUNT := 40

## meshes[detail][shape]; detail 0 is for crumbs, 2 for big slabs.
var meshes: Array[Array] = [[], [], []]
## Collision points for each shape: [coarse, fine].
var hulls: Array[Array] = [[], []]
## volumes[detail][shape], compared with a ball of radius 1. Flat slabs hold less than blocks.
var volumes: Array[Array] = [[], [], []]


func _init(material: Material) -> void:
	var balls: Array[Array] = [_icosphere(0), _icosphere(1), _icosphere(2), _icosphere(3)]
	for i in COUNT:
		var cutter := _Cutter.new(i)
		for detail in 3:
			var mesh := _build(balls[detail + 1], cutter)
			mesh.surface_set_material(0, material)
			meshes[detail].append(mesh)
			volumes[detail].append(_volume(mesh))
		for level in 2:
			var points := PackedVector3Array()
			for dir: Vector3 in balls[level][0]:
				points.append(cutter.point(dir))
			hulls[level].append(points)


static func _volume(mesh: Mesh) -> float:
	var corners := mesh.get_faces()
	var total := 0.0
	for i in range(0, corners.size(), 3):
		total += corners[i].dot(corners[i + 2].cross(corners[i + 1])) / 6.0
	return total * 3.0 / (4.0 * PI)


func _build(ball: Array, cutter: _Cutter) -> ArrayMesh:
	var points := PackedVector3Array()
	var dryness := PackedFloat32Array()
	for dir: Vector3 in ball[0]:
		points.append(cutter.point(dir))
		dryness.append(cutter.dryness(dir))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	for i: int in ball[1]:
		st.set_color(Color(dryness[i], 0, 0))
		st.add_vertex(points[i])
	st.generate_normals()
	return st.commit()


## Returns [directions, triangle indices].
static func _icosphere(subdivisions: int) -> Array:
	var t := (1.0 + sqrt(5.0)) / 2.0
	var dirs := PackedVector3Array()
	for v: Vector3 in [Vector3(-1, t, 0), Vector3(1, t, 0), Vector3(-1, -t, 0), Vector3(1, -t, 0),
			Vector3(0, -1, t), Vector3(0, 1, t), Vector3(0, -1, -t), Vector3(0, 1, -t),
			Vector3(t, 0, -1), Vector3(t, 0, 1), Vector3(-t, 0, -1), Vector3(-t, 0, 1)]:
		dirs.append(v.normalized())
	# Clockwise from outside, which is Godot's front face.
	var tris := PackedInt32Array([0, 5, 11, 0, 1, 5, 0, 7, 1, 0, 10, 7, 0, 11, 10, 1, 9, 5, 5, 4, 11,
		11, 2, 10, 10, 6, 7, 7, 8, 1, 3, 4, 9, 3, 2, 4, 3, 6, 2, 3, 8, 6, 3, 9, 8, 4, 5, 9,
		2, 11, 4, 6, 10, 2, 8, 7, 6, 9, 1, 8])
	for s in subdivisions:
		var middles := {}
		var next := PackedInt32Array()
		for i in range(0, tris.size(), 3):
			var c := [tris[i], tris[i + 1], tris[i + 2]]
			var m := []
			for e in 3:
				var a: int = c[e]
				var b: int = c[(e + 1) % 3]
				var key := Vector2i(mini(a, b), maxi(a, b))
				if not middles.has(key):
					middles[key] = dirs.size()
					dirs.append((dirs[a] + dirs[b]).normalized())
				m.append(middles[key])
			next.append_array([c[0], m[0], m[2], m[0], c[1], m[1], m[2], m[1], c[2], m[0], m[1], m[2]])
		tris = next
	return [dirs, tris]


class _Cutter:
	const FACE_NUDGE := 0.22
	const LONGEST_CORNER := 1.2
	const ROUGHNESS := 0.1
	const GOLDEN_ANGLE := 2.399963

	var _normals: Array[Vector3] = []
	var _depths: Array[float] = []
	var _stretch: Vector3
	var _noise := FastNoiseLite.new()
	var _scale := 1.0

	func _init(shape_seed: int) -> void:
		var rng := RandomNumberGenerator.new()
		rng.seed = shape_seed * 7919 + 13
		_noise.seed = shape_seed
		_noise.frequency = 1.6
		_noise.fractal_octaves = 4
		var faces := rng.randi_range(5, 7)
		var turn := Basis.from_euler(Vector3(rng.randf(), rng.randf(), rng.randf()) * TAU)
		for i in faces:
			var nudge := Vector3(rng.randfn(), rng.randfn(), rng.randfn()) * FACE_NUDGE
			_normals.append(turn * (_evenly_spread(i, faces) + nudge).normalized())
			_depths.append(rng.randf_range(0.45, 0.8))
		match shape_seed % 4:
			0: _stretch = Vector3(1.25, rng.randf_range(0.45, 0.6), 1.1) # slab
			1: _stretch = Vector3(1.5, 0.8, rng.randf_range(0.7, 0.9)) # splinter
			_: _stretch = Vector3(rng.randf_range(1.0, 1.35), rng.randf_range(0.65, 0.9), 1.0) # block
		var total := 0.0
		var ball := ClodShapes._icosphere(1)
		for dir: Vector3 in ball[0]:
			total += pow(point(dir).length(), 3.0)
		_scale = pow(total / ball[0].size(), -1.0 / 3.0)

	static func _evenly_spread(index: int, count: int) -> Vector3:
		var height := 1.0 - 2.0 * (index + 0.5) / count
		var across := sqrt(1.0 - height * height)
		var around := index * GOLDEN_ANGLE
		return Vector3(cos(around) * across, height, sin(around) * across)

	func point(dir: Vector3) -> Vector3:
		var rough := 1.0 + ROUGHNESS * _noise.get_noise_3dv(dir)
		return dir * _cut(dir).x * rough * _stretch * _scale

	## 1 on the face that used to be the dry ground surface, 0 on fresh breaks.
	func dryness(dir: Vector3) -> float:
		return 1.0 if _cut(dir).y == 0.0 else 0.0

	## x: distance to the nearest fracture plane, y: which plane.
	func _cut(dir: Vector3) -> Vector2:
		var best := Vector2(LONGEST_CORNER, -1)
		for i in _normals.size():
			var facing := dir.dot(_normals[i])
			if facing > 0.01 and _depths[i] / facing < best.x:
				best = Vector2(_depths[i] / facing, i)
		return best

class_name ClodShapes
extends RefCounted

const POINTS: Array[Vector3] = [
	Vector3(-0.513, 0.383, 0.000), Vector3(0.812, 0.607, 0.000), Vector3(-0.548, -0.409, 0.000), Vector3(0.706, -0.528, 0.000),
	Vector3(0.000, -0.369, 1.139), Vector3(0.000, 0.237, 0.729), Vector3(0.000, -0.345, -1.064), Vector3(0.000, 0.238, -0.733),
	Vector3(0.822, 0.000, -0.447), Vector3(0.862, 0.000, 0.469), Vector3(-1.002, 0.000, -0.545), Vector3(-0.987, 0.000, 0.537),
]
const CORNERS: Array[int] = [0, 5, 11, 0, 1, 5, 0, 7, 1, 0, 10, 7, 0, 11, 10, 1, 9, 5, 5, 4, 11, 11, 2, 10, 10, 6, 7, 7, 8, 1, 3, 4, 9, 3, 2, 4, 3, 6, 2, 3, 8, 6, 3, 9, 8, 4, 5, 9, 2, 11, 4, 6, 10, 2, 8, 7, 6, 9, 1, 8]


static func chunk() -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for corner in CORNERS:
		surface.add_vertex(POINTS[corner])
	surface.generate_normals()
	return surface.commit()

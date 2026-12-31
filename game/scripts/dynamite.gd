class_name Dynamite
extends RigidBody3D

signal exploded(pos: Vector3)

var _armed := false


func _init() -> void:
	mass = 1.0
	collision_layer = 4
	collision_mask = DirtTerrain.LAYER | Trees.LOG_LAYER | Vehicle.LAYER
	continuous_cd = true
	angular_damp = 3.0
	var shape := CapsuleShape3D.new()
	shape.radius = 0.3
	shape.height = 1.8
	var collider := CollisionShape3D.new()
	collider.shape = shape
	add_child(collider)
	var stick := CylinderMesh.new()
	stick.top_radius = 0.3
	stick.bottom_radius = 0.3
	stick.height = 1.8
	var red := StandardMaterial3D.new()
	red.albedo_color = Color(0.8, 0.08, 0.05)
	stick.material = red
	var mesh := MeshInstance3D.new()
	mesh.mesh = stick
	mesh.layers = 2
	add_child(mesh)


func detonate(delay := 0.0) -> void:
	if _armed:
		return
	_armed = true
	if delay > 0.0:
		await get_tree().create_timer(delay, true, true).timeout
	exploded.emit(global_position)
	queue_free()

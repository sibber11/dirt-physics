class_name Dust
extends Node3D

const MAX_PUFFS := 600
const MAX_GRIT := 3000
const LONGEST_LIFE := 3.5
const PUFFS_PER_DIRT := 4.0
const GRIT_PER_DIRT := 40.0
const BLAST_PUFFS := 70
const BLAST_GRIT := 300
const BLAST_CRUMBS := 300
const SLAB_CRUMBS := 8
const GRIT_SIZE := Vector2(0.04, 0.13)
const GRIT_LIFE := Vector2(0.8, 2.0)
const CRUMB_SIZE := Vector2(ClodPool.MIN_RADIUS, ClodPool.LUMP_RADIUS)
const CRUMB_LIFE := Vector2(3.0, LONGEST_LIFE)
const EMIT := GPUParticles3D.EMIT_FLAG_POSITION | GPUParticles3D.EMIT_FLAG_VELOCITY | GPUParticles3D.EMIT_FLAG_CUSTOM

var puffs_raised := 0
var grit_thrown := 0
var crumbs_thrown := 0
var _puffs: GPUParticles3D
var _grit: GPUParticles3D
var _puffs_due := 0.0
var _grit_due := 0.0
var _random := RandomNumberGenerator.new()


func setup(clods: ClodPool, grain: Texture2D) -> void:
	var haze := ShaderMaterial.new()
	haze.shader = preload("res://shaders/dust_puff.gdshader")
	haze.set_shader_parameter("grain", grain)
	var crumbs := ShaderMaterial.new()
	crumbs.shader = preload("res://shaders/dust_grit.gdshader")
	_puffs = _make_emitter(MAX_PUFFS, QuadMesh.new(), haze, -0.4, 2.2)
	_grit = _make_emitter(MAX_GRIT, clods.chunk_mesh(), crumbs, ProjectSettings.get_setting("physics/3d/default_gravity"), 0.5)
	clods.dusted.connect(shed)
	clods.shattered.connect(shatter)


func shed(pos: Vector3, velocity: Vector3, dirt: float, kind: int) -> void:
	if Water.depth_at(pos) > 0.0:
		return
	_puffs_due += dirt * PUFFS_PER_DIRT * Soil.DUST[kind]
	_grit_due += dirt * GRIT_PER_DIRT
	while _puffs_due >= 1.0:
		_puffs_due -= 1.0
		_raise_puff(pos + _scatter(0.6), velocity * 0.4 + _scatter(1.2) + Vector3.UP * 0.8, _random.randf_range(1.2, 2.4), kind)
	while _grit_due >= 1.0:
		_grit_due -= 1.0
		_throw_grit(pos + _scatter(0.4), velocity * 0.7 + _scatter(1.8) + Vector3.UP * 2.5, kind)


func shatter(pos: Vector3, velocity: Vector3, kind: int) -> void:
	for i in SLAB_CRUMBS:
		var out := _outward()
		_throw_crumb(pos + out * 0.5, velocity + out * _random.randf_range(2.0, 6.0), kind)


func blast(pos: Vector3, radius: float, speed: float, ground: LooseGround) -> void:
	for i in BLAST_CRUMBS:
		var out := _outward()
		var spot := pos + Vector3(out.x, -out.y, out.z) * radius * _random.randf_range(0.1, 0.8)
		_throw_crumb(spot, (out + Vector3.UP * 0.5) * speed * _random.randf_range(0.3, 1.1), ground.kind_below(spot))
	if Water.depth_at(pos) > 0.0:
		return
	var kind := ground.kind_below(pos)
	for i in roundi(BLAST_PUFFS * Soil.DUST[kind]):
		var out := _outward()
		_raise_puff(pos + out * radius * _random.randf_range(0.1, 0.6), out * speed * _random.randf_range(0.2, 0.9), _random.randf_range(2.5, 5.0), kind)
	for i in BLAST_GRIT:
		var out := _outward()
		_throw_grit(pos + out * radius * _random.randf_range(0.1, 0.5), (out + Vector3.UP * 0.5) * speed * _random.randf_range(0.3, 1.0), kind)


func _make_emitter(amount: int, mesh: Mesh, look: Material, gravity: float, drag: float) -> GPUParticles3D:
	var motion := ShaderMaterial.new()
	motion.shader = preload("res://shaders/dust_motion.gdshader")
	motion.set_shader_parameter("gravity", gravity)
	motion.set_shader_parameter("drag", drag)
	var emitter := GPUParticles3D.new()
	emitter.emitting = false
	emitter.amount = amount
	emitter.lifetime = LONGEST_LIFE
	emitter.fixed_fps = 0
	emitter.local_coords = false
	emitter.process_material = motion
	emitter.draw_pass_1 = mesh
	emitter.material_override = look
	emitter.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	emitter.visibility_aabb = AABB(Vector3(-DirtTerrain.HALF, DirtTerrain.BOTTOM, -DirtTerrain.HALF), Vector3(DirtTerrain.HALF * 2, DirtTerrain.HEIGHT * 2, DirtTerrain.HALF * 2))
	add_child(emitter)
	return emitter


func _raise_puff(pos: Vector3, velocity: Vector3, size: float, kind: int) -> void:
	puffs_raised += 1
	_emit(_puffs, pos, velocity, size, _random.randf_range(1.4, LONGEST_LIFE), kind)


func _throw_grit(pos: Vector3, velocity: Vector3, kind: int) -> void:
	grit_thrown += 1
	_emit(_grit, pos, velocity, _between(GRIT_SIZE), _between(GRIT_LIFE), kind)


func _throw_crumb(pos: Vector3, velocity: Vector3, kind: int) -> void:
	crumbs_thrown += 1
	var size := lerpf(CRUMB_SIZE.x, CRUMB_SIZE.y, pow(_random.randf(), 2.0))
	_emit(_grit, pos, velocity, size, _between(CRUMB_LIFE), kind)


func _emit(emitter: GPUParticles3D, pos: Vector3, velocity: Vector3, size: float, life: float, kind: int) -> void:
	emitter.emit_particle(Transform3D(Basis.IDENTITY, pos), velocity, Color.WHITE, Color(kind, 0.0, size, life), EMIT)


func _between(limits: Vector2) -> float:
	return _random.randf_range(limits.x, limits.y)


func _scatter(amount: float) -> Vector3:
	return Vector3(_random.randfn(), _random.randfn(), _random.randfn()) * amount * 0.5


func _outward() -> Vector3:
	var side := _scatter(2.0)
	return Vector3(side.x, absf(side.y), side.z).normalized()

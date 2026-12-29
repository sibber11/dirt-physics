class_name HillsGenerator
extends VoxelGeneratorScript
## Turns the heights of WorldMap, with the loose dirt on top, into a signed distance field.
## VoxelGeneratorNoise2D (Voxel Tools 1.7) writes 0 instead of a negative distance
## into fully buried blocks, which breaks solidity checks, so it is not used here.

const DEEP := 20.0
## Voxels kept around the arena, because blocks are meshed with a border.
const BORDER := 20

var _half: int
var _width: int
## Worked out once and only read afterwards, so worker threads can share them.
var _heights := PackedFloat32Array()
## Height difference to distance: below 1 on cliffs and banks, exactly 1 on the hills.
var _flatness := PackedFloat32Array()
var _lowest := INF
var _highest := -INF


func _init(half := 96) -> void:
	_half = half + BORDER
	_width = _half * 2 + 1
	_heights.resize(_width * _width)
	_flatness.resize(_width * _width)
	for z in _width:
		for x in _width:
			var height := height_at(x - _half, z - _half) + WorldMap.loose_at(x - _half, z - _half)
			_heights[z * _width + x] = height
			_lowest = minf(_lowest, height)
			_highest = maxf(_highest, height)
	for z in _width:
		for x in _width:
			var here := _heights[z * _width + x]
			var rise := Vector2.ZERO
			for side: int in [-1, 1]:
				rise.x = maxf(rise.x, absf(_heights[z * _width + clampi(x + side, 0, _width - 1)] - here))
				rise.y = maxf(rise.y, absf(_heights[clampi(z + side, 0, _width - 1) * _width + x] - here))
			_flatness[z * _width + x] = lerpf(1.0, 1.0 / sqrt(1.0 + rise.length_squared()), smoothstep(0.8, 1.4, rise.length()))


## Untouched ground height, one pixel per world unit, for telling dug soil from old surface.
func height_image(half: int) -> Image:
	var image := Image.create_empty(half * 2, half * 2, false, Image.FORMAT_RF)
	for z in half * 2:
		for x in half * 2:
			image.set_pixel(x, z, Color(height_at(x - half + 0.5, z - half + 0.5), 0, 0))
	return image


func surface_at(x: int, z: int) -> float:
	return _heights[(z + _half) * _width + x + _half]


func height_at(x: float, z: float) -> float:
	return WorldMap.height_at(x, z)


func _get_used_channels_mask() -> int:
	return 1 << VoxelBuffer.CHANNEL_SDF


func _generate_block(buffer: VoxelBuffer, origin: Vector3i, lod: int) -> void:
	var size := buffer.get_size()
	var step := 1 << lod
	if origin.y > _highest + 2.0:
		buffer.fill_f(DEEP, VoxelBuffer.CHANNEL_SDF)
		return
	if origin.y + size.y * step < _lowest - 2.0:
		buffer.fill_f(-DEEP, VoxelBuffer.CHANNEL_SDF)
		return
	for z in size.z:
		var row := clampi(origin.z + z * step + _half, 0, _width - 1) * _width
		for x in size.x:
			var at := row + clampi(origin.x + x * step + _half, 0, _width - 1)
			var height := _heights[at]
			var flatness := _flatness[at]
			for y in size.y:
				buffer.set_voxel_f((origin.y + y * step - height) * flatness, x, y, z, VoxelBuffer.CHANNEL_SDF)

class_name HillsGenerator
extends VoxelGeneratorScript
## Rolling dirt hills as a signed distance field.
## VoxelGeneratorNoise2D (Voxel Tools 1.7) writes 0 instead of a negative distance
## into fully buried blocks, which breaks solidity checks, so it is not used here.

const AMPLITUDE := 8.0
const DEEP := 20.0

var _noise := FastNoiseLite.new()


func _init() -> void:
	_noise.seed = 7
	_noise.frequency = 0.012


## Untouched ground height, one pixel per world unit, for telling dug soil from old surface.
func height_image(half: int) -> Image:
	var image := Image.create_empty(half * 2, half * 2, false, Image.FORMAT_RF)
	for z in half * 2:
		for x in half * 2:
			image.set_pixel(x, z, Color(height_at(x - half + 0.5, z - half + 0.5), 0, 0))
	return image


func height_at(x: float, z: float) -> float:
	return _noise.get_noise_2d(x, z) * AMPLITUDE


func _get_used_channels_mask() -> int:
	return 1 << VoxelBuffer.CHANNEL_SDF


func _generate_block(buffer: VoxelBuffer, origin: Vector3i, lod: int) -> void:
	var size := buffer.get_size()
	var step := 1 << lod
	if origin.y > AMPLITUDE + 2.0:
		buffer.fill_f(DEEP, VoxelBuffer.CHANNEL_SDF)
		return
	if origin.y + size.y * step < -AMPLITUDE - 2.0:
		buffer.fill_f(-DEEP, VoxelBuffer.CHANNEL_SDF)
		return
	for z in size.z:
		for x in size.x:
			var height := height_at(origin.x + x * step, origin.z + z * step)
			for y in size.y:
				buffer.set_voxel_f(origin.y + y * step - height, x, y, z, VoxelBuffer.CHANNEL_SDF)

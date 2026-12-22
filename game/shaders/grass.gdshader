shader_type spatial;
render_mode diffuse_lambert, specular_disabled, cull_disabled, world_vertex_coords;

#include "wind.gdshaderinc"

// The first three are copied from the ground material by Grass, so both stay in step.
uniform sampler2D grain : filter_linear_mipmap, repeat_enable;
uniform vec3 grass_dark = vec3(0.045, 0.092, 0.016);
uniform vec3 grass_light = vec3(0.125, 0.19, 0.038);
uniform float fade_start = 75.0;
uniform float fade_end = 115.0;

varying flat vec3 col;
varying float up;

void vertex() {
	vec3 root = MODEL_MATRIX[3].xyz;
	float patches = textureLod(grain, root.xz * 0.006, 0.0).r;
	// Shrinks into the ground with distance, and stays short on bare patches.
	float size = 1.0 - smoothstep(fade_start, fade_end, distance(root, CAMERA_POSITION_WORLD));
	size *= 1.0 - 0.55 * smoothstep(0.68, 0.82, patches);
	VERTEX = mix(root, VERTEX, size);
	// Only what stands above the root sways, so hidden tufts stay a single point.
	float height = max(VERTEX.y - root.y, 0.0);
	VERTEX.xz += wind(root) * height * height * 0.22;
	col = mix(grass_dark, grass_light, clamp(patches * 0.8 + 0.1 + (fract(root.x * 7.31 + root.z * 3.17) - 0.5) * 0.35, 0.0, 1.0));
	up = UV.y;
	NORMAL = vec3(0.0, 1.0, 0.0);
}

void fragment() {
	// Lit like the ground from both sides, or the backs of the blades would turn black.
	NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	ALBEDO = col * mix(0.85, 1.55, up);
	ROUGHNESS = 1.0;
}

shader_type spatial;

#include "res://shaders/soil_colors.gdshaderinc"

const int GRID = 384;
const float CELLS_PER_UNIT = 2.0;

uniform sampler2D surface : filter_nearest, repeat_disable;

varying vec2 soil;
varying vec2 place;

float height(ivec2 cell) {
	return texelFetch(surface, clamp(cell, ivec2(0), ivec2(GRID - 1)), 0).r;
}

void vertex() {
	place = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
	ivec2 cell = clamp(ivec2(round(place * CELLS_PER_UNIT)) + GRID / 2, ivec2(0), ivec2(GRID - 1));
	vec4 here = texelFetch(surface, cell, 0);
	soil = here.gb;
	VERTEX.y = here.r;
	NORMAL = normalize(vec3(height(cell - ivec2(1, 0)) - height(cell + ivec2(1, 0)), 2.0 / CELLS_PER_UNIT, height(cell - ivec2(0, 1)) - height(cell + ivec2(0, 1))));
}

void fragment() {
	float grain = fract(sin(dot(floor(place * 4.0), vec2(12.9898, 78.233))) * 43758.5453);
	vec3 grass = mix(vec3(0.1, 0.13, 0.04), vec3(0.15, 0.18, 0.06), grain);
	vec3 dug = DAMP[0] * (1.2 + 0.5 * grain);
	vec3 loose = mix(DAMP[0], DRY[0], 0.45 + 0.4 * grain);
	vec3 color = mix(grass, dug, smoothstep(0.03, 0.12, soil.y));
	ALBEDO = mix(color, loose, smoothstep(0.02, 0.12, soil.x));
	ROUGHNESS = 1.0;
}

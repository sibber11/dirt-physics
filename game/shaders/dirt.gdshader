shader_type spatial;
render_mode diffuse_lambert, specular_disabled;

#include "soil_colors.gdshaderinc"

uniform sampler2D grain : filter_linear_mipmap, repeat_enable;
uniform sampler2D original_height : filter_linear, repeat_disable;
uniform sampler2D surface : filter_linear, repeat_disable;
uniform sampler2D soil_map : filter_linear, repeat_disable;
uniform float half_size = 96.0;
uniform float water_level = -2.5;
// Middle lines of the canals as in WorldMap.river_z and canal_x: offset, swing, frequency.
// Height alone cannot tell a bank from a dry dip between the hills.
uniform vec3 river_line = vec3(-57.0, 2.0, 0.07);
uniform vec3 canal_line = vec3(-62.0, 4.0, 0.05);
// Grass reads these two as well, so the tufts match the ground under them.
uniform vec3 grass_dark = vec3(0.045, 0.092, 0.016);
uniform vec3 grass_light = vec3(0.125, 0.19, 0.038);

varying vec3 p;
varying vec3 n;

const float CELLS_PER_UNIT = 2.0;

float ground_height(ivec2 cell) {
	return texelFetch(surface, clamp(cell, ivec2(0), textureSize(surface, 0) - 1), 0).r;
}

void vertex() {
	p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	ivec2 cell = ivec2(round((p.xz + half_size) * CELLS_PER_UNIT));
	p.y = ground_height(cell);
	VERTEX.y = p.y;
	NORMAL = normalize(vec3(
		ground_height(cell - ivec2(1, 0)) - ground_height(cell + ivec2(1, 0)),
		2.0 / CELLS_PER_UNIT,
		ground_height(cell - ivec2(0, 1)) - ground_height(cell + ivec2(0, 1))));
	n = NORMAL;
}

float triplanar(vec3 q, vec3 w) {
	return texture(grain, q.zy).r * w.x + texture(grain, q.xz).r * w.y + texture(grain, q.xy).r * w.z;
}

float channel_distance(vec2 at) {
	float river = river_line.x + river_line.y * sin(at.x * river_line.z);
	float canal = canal_line.x + canal_line.y * sin(at.y * canal_line.z);
	return min(abs(at.y - river), length(vec2(at.x - canal, max(0.0, river - at.y))));
}

// Middle of the triangular tile a point is in. One colour per tile gives the low poly look.
vec2 tile_middle(vec2 at) {
	at = vec2(at.x + at.y * 0.4, at.y) / 1.6;
	vec2 inside = fract(at);
	vec2 middle = floor(at) + (inside.x + inside.y > 1.0 ? vec2(0.667) : vec2(0.333));
	return vec2(middle.x - middle.y * 0.4, middle.y) * 1.6;
}

// Colour of ground nobody touched. `steep` is its rise over run.
vec3 untouched(float height, float steep, float coarse, float fine, float specks) {
	// Fixed mip levels: the jumps between tiles would confuse the automatic choice.
	vec2 middle = tile_middle(p.xz);
	float shade = textureLod(grain, middle * 0.035, 0.0).r;
	float patches = textureLod(grain, middle * 0.006, 0.0).r;
	vec3 col = mix(grass_dark, grass_light, clamp(patches * 0.8 + (shade - 0.5) * 0.7 + 0.1, 0.0, 1.0));
	vec3 bare = vec3(0.17, 0.125, 0.062);
	col = mix(col, bare, smoothstep(0.7, 0.78, patches + (shade - 0.5) * 0.1) * 0.8);
	// Layers of uneven thickness that dip and wobble a little, so they do not look ruled.
	float layer = p.y + coarse * 0.7 + sin(p.x * 0.05) * 0.8;
	float band = 0.5 + 0.3 * sin(layer * 1.9) + 0.2 * sin(layer * 4.3 + 1.0);
	vec3 rock = mix(vec3(0.115, 0.1, 0.08), vec3(0.175, 0.15, 0.118), smoothstep(0.25, 0.75, band));
	col = mix(col, rock, smoothstep(0.75, 1.15, steep + (fine - 0.5) * 0.3));
	float above_water = height - water_level + (shade - 0.5) * 0.5;
	if (above_water < 1.6) {
		vec3 sand = mix(vec3(0.1, 0.078, 0.045), vec3(0.26, 0.2, 0.108), smoothstep(-0.6, 0.7, above_water));
		col = mix(col, sand, smoothstep(1.6, 1.3, above_water) * smoothstep(11.0, 9.0, channel_distance(p.xz)));
	}
	return col * (0.8 + 0.25 * fine + 0.15 * specks);
}

void fragment() {
	vec3 w = pow(abs(n), vec3(4.0));
	w /= w.x + w.y + w.z;
	float coarse = triplanar(p * 0.035, w);
	float fine = triplanar(p * 0.23, w);
	float specks = triplanar(p * 0.9, w);
	vec2 at = (p.xz + half_size) / (2.0 * half_size);
	vec2 texel = vec2(0.5 / half_size, 0.0);
	vec2 middle = at + texel.xx * 0.5 / CELLS_PER_UNIT;
	float before = texture(original_height, middle).r;
	vec2 rise = max(
		abs(vec2(texture(original_height, middle + texel.xy).r, texture(original_height, middle + texel.yx).r) - before),
		abs(vec2(texture(original_height, middle - texel.xy).r, texture(original_height, middle - texel.yx).r) - before));
	float steep = length(rise);
	float off = abs(before - p.y) / sqrt(1.0 + steep * steep) - 0.2 * smoothstep(0.7, 2.0, steep);
	float kept = 1.0 - smoothstep(0.15, 0.7, off + (fine - 0.5) * 0.3);
	float covered = smoothstep(0.1, 0.4, texture(surface, middle).g);
	float packed = texture(soil_map, at + texel.xx * 0.5).r;
	kept *= 1.0 - covered;
	float loose = covered * (1.0 - packed);
	vec2 ragged = (vec2(fine, specks) - 0.5) * 1.6;
	int soil = int(texelFetch(surface, clamp(ivec2(round((p.xz + half_size + ragged) * CELLS_PER_UNIT)), ivec2(0), textureSize(surface, 0) - 1), 0).a + 0.5);
	vec3 col = mix(DAMP[soil], DRY[soil], clamp(kept * (0.7 + 0.6 * coarse), 0.0, 1.0));
	ALBEDO = col * (0.45 + 0.7 * fine + 0.45 * specks);
	ALBEDO *= mix(1.0, 0.5 + 0.55 * smoothstep(0.35, 0.65, specks), loose);
	if (soil == 3) {
		ALBEDO *= 0.55 + 0.9 * smoothstep(0.4, 0.6, specks);
	}
	if (kept > 0.0) {
		ALBEDO = mix(ALBEDO, untouched(before, steep, coarse, fine, specks), smoothstep(0.35, 0.75, kept));
		vec3 facet = normalize(cross(dFdy(VERTEX), dFdx(VERTEX)));
		NORMAL = normalize(mix(NORMAL, facet, 0.8 * smoothstep(0.7, 1.0, kept) * smoothstep(0.88, 0.96, dot(NORMAL, facet))));
	}
	ROUGHNESS = 1.0;
}

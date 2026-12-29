shader_type spatial;
render_mode diffuse_lambert, specular_disabled;

#include "soil_colors.gdshaderinc"

// Terrain samples in world space; clods in object space so the pattern does not swim.
uniform bool is_clod = false;
uniform sampler2D grain : filter_linear_mipmap, repeat_enable;
// Height of the untouched ground, one texel per world unit. Anything off it was dug or dumped.
uniform sampler2D original_height : filter_linear, repeat_disable;
uniform sampler2D loose_ground : filter_linear, repeat_disable;
uniform sampler2D ground_kind : filter_nearest, repeat_disable;
uniform float half_size = 96.0;
uniform float water_level = -2.5;
// Middle lines of the canals as in WorldMap.river_z and canal_x: offset, swing, frequency.
// Height alone cannot tell a bank from a dry dip between the hills.
uniform vec3 river_line = vec3(-57.0, 2.0, 0.07);
uniform vec3 canal_line = vec3(-62.0, 4.0, 0.05);
// Grass reads these two as well, so the tufts match the ground under them.
uniform vec3 grass_dark = vec3(0.045, 0.092, 0.016);
uniform vec3 grass_light = vec3(0.125, 0.19, 0.038);
instance uniform float tint = 1.0;
instance uniform float kind = 0.0;
instance uniform float melt = 0.0;

varying vec3 p;
varying vec3 n;
varying float dry;

void vertex() {
	if (is_clod) {
		p = VERTEX * 1.5 + vec3(tint * 40.0);
		n = NORMAL;
		dry = COLOR.r;
		if (melt > 0.0) {
			mat3 turned = mat3(MODEL_MATRIX);
			float size_squared = dot(turned[0], turned[0]);
			vec3 squash = vec3(1.0 + 0.35 * melt, 1.0 - 0.8 * melt, 1.0 + 0.35 * melt);
			VERTEX = (turned * VERTEX * squash) * turned / size_squared;
			NORMAL = normalize((turned * NORMAL / squash) * turned);
		}
	} else {
		p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
		n = normalize(MODEL_NORMAL_MATRIX * NORMAL);
		dry = 1.0;
	}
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
	float dryness = dry;
	float kept = 0.0;
	float before = 0.0;
	float steep = 0.0;
	float loose = 0.0;
	int soil = int(kind + 0.5);
	if (!is_clod) {
		vec2 at = (p.xz + half_size) / (2.0 * half_size);
		vec2 texel = vec2(0.5 / half_size, 0.0);
		before = texture(original_height, at).r;
		vec2 rise = max(
			abs(vec2(texture(original_height, at + texel.xy).r, texture(original_height, at + texel.yx).r) - before),
			abs(vec2(texture(original_height, at - texel.xy).r, texture(original_height, at - texel.yx).r) - before));
		steep = length(rise);
		// Distance to the old surface, not height above it: a cliff face is far off in height
		// after moving a little sideways. The mesh also rounds off steep edges, hence the slack.
		float off = abs(before - p.y) / sqrt(1.0 + steep * steep) - 0.2 * smoothstep(0.7, 2.0, steep);
		kept = 1.0 - smoothstep(0.15, 0.7, off + (fine - 0.5) * 0.3);
		vec2 layer = texture(loose_ground, at + texel.xx * 0.5).rg;
		float covered = smoothstep(0.1, 0.4, layer.r);
		kept *= 1.0 - covered;
		loose = covered * (1.0 - layer.g);
		vec2 ragged = (vec2(fine, specks) - 0.5) * 1.6;
		soil = int(texture(ground_kind, at + texel.xx * 0.5 + ragged * texel.x).b + 0.5);
		dryness = kept;
	} else {
		dryness *= 1.0 - melt;
		loose = melt;
	}
	vec3 col = mix(DAMP[soil], DRY[soil], clamp(dryness * (0.7 + 0.6 * coarse), 0.0, 1.0));
	ALBEDO = col * mix(tint, 1.0, melt) * (0.45 + 0.7 * fine + 0.45 * specks);
	ALBEDO *= mix(1.0, 0.5 + 0.55 * smoothstep(0.35, 0.65, specks), loose);
	if (soil == 3) {
		ALBEDO *= 0.55 + 0.9 * smoothstep(0.4, 0.6, specks);
	}
	if (kept > 0.0) {
		ALBEDO = mix(ALBEDO, untouched(before, steep, coarse, fine, specks), smoothstep(0.35, 0.75, kept));
		// Flat facets on old ground only; dug soil stays smooth. Sliver triangles of the voxel
		// mesh face anywhere and would show as black ticks, so those keep the smooth normal.
		vec3 facet = normalize(cross(dFdy(VERTEX), dFdx(VERTEX)));
		NORMAL = normalize(mix(NORMAL, facet, 0.8 * smoothstep(0.7, 1.0, kept) * smoothstep(0.88, 0.96, dot(NORMAL, facet))));
	}
	ROUGHNESS = 1.0;
}

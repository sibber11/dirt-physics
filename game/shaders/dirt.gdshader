shader_type spatial;
render_mode diffuse_lambert, specular_disabled;

// Terrain samples in world space; clods in object space so the pattern does not swim.
uniform bool is_clod = false;
uniform sampler2D grain : filter_linear_mipmap, repeat_enable;
// Height of the untouched ground, one texel per world unit. Anything off it was dug or dumped.
uniform sampler2D original_height : filter_linear, repeat_disable;
uniform float half_size = 96.0;
instance uniform float tint = 1.0;

varying vec3 p;
varying vec3 n;
varying float dry;

void vertex() {
	if (is_clod) {
		p = VERTEX * 1.5 + vec3(tint * 40.0);
		n = NORMAL;
		dry = COLOR.r;
	} else {
		p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
		n = normalize(MODEL_NORMAL_MATRIX * NORMAL);
		dry = 1.0;
	}
}

float triplanar(vec3 q, vec3 w) {
	return texture(grain, q.zy).r * w.x + texture(grain, q.xz).r * w.y + texture(grain, q.xy).r * w.z;
}

void fragment() {
	vec3 w = pow(abs(n), vec3(4.0));
	w /= w.x + w.y + w.z;
	float coarse = triplanar(p * 0.035, w);
	float fine = triplanar(p * 0.23, w);
	float specks = triplanar(p * 0.9, w);
	float dryness = dry;
	if (!is_clod) {
		float before = texture(original_height, (p.xz + half_size) / (2.0 * half_size)).r;
		dryness = 1.0 - smoothstep(0.15, 0.7, abs(before - p.y) + (fine - 0.5) * 0.3);
	}
	vec3 damp_soil = vec3(0.055, 0.031, 0.017);
	vec3 dry_soil = vec3(0.15, 0.095, 0.052);
	vec3 col = mix(damp_soil, dry_soil, clamp(dryness * (0.7 + 0.6 * coarse), 0.0, 1.0));
	ALBEDO = col * tint * (0.45 + 0.7 * fine + 0.45 * specks);
	ROUGHNESS = 1.0;
}

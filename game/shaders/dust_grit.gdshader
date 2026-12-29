shader_type spatial;
render_mode diffuse_lambert, specular_disabled;

#include "soil_colors.gdshaderinc"

varying flat vec3 soil_color;

void vertex() {
	float age = INSTANCE_CUSTOM.y;
	float phase = fract(float(INSTANCE_ID) * 0.618034);
	int soil = int(INSTANCE_CUSTOM.x + 0.5);
	soil_color = mix(DAMP[soil], DRY[soil], 0.15 + 0.4 * phase) * (0.75 + 0.5 * fract(phase * 17.0));
	float turn = phase * TAU + age * INSTANCE_CUSTOM.w * 9.0;
	mat2 spin = mat2(vec2(cos(turn), sin(turn)), vec2(-sin(turn), cos(turn)));
	VERTEX.xy = spin * VERTEX.xy;
	VERTEX.yz = spin * VERTEX.yz;
	NORMAL.xy = spin * NORMAL.xy;
	NORMAL.yz = spin * NORMAL.yz;
	VERTEX *= INSTANCE_CUSTOM.z * (1.0 - smoothstep(0.8, 1.0, age));
}

void fragment() {
	ALBEDO = soil_color;
	ROUGHNESS = 1.0;
}

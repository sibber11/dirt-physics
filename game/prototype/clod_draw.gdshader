shader_type spatial;
render_mode shadows_disabled;

#include "res://shaders/soil_colors.gdshaderinc"

varying flat float shade;

void vertex() {
	shade = fract(float(INSTANCE_ID) * 0.618034);
}

void fragment() {
	NORMAL = normalize(cross(dFdy(VERTEX), dFdx(VERTEX)));
	ALBEDO = mix(DAMP[0], DRY[0], 0.35 + 0.65 * shade) * (0.85 + 0.5 * fract(shade * 7.0));
	ROUGHNESS = 1.0;
}

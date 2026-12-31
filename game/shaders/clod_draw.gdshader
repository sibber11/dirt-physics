shader_type spatial;
render_mode shadows_disabled;

#include "res://shaders/soil_colors.gdshaderinc"

varying flat float shade;
varying flat int soil;

void vertex() {
	soil = int(INSTANCE_CUSTOM.x + 0.5);
	shade = fract(float(INSTANCE_ID) * 0.618034);
}

void fragment() {
	NORMAL = normalize(cross(dFdy(VERTEX), dFdx(VERTEX)));
	ALBEDO = mix(DAMP[soil], DRY[soil], 0.35 + 0.65 * shade) * (0.85 + 0.5 * fract(shade * 7.0));
	ROUGHNESS = 1.0;
}

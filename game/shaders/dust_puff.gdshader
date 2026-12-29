shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_never;

#include "soil_colors.gdshaderinc"

uniform sampler2D grain : filter_linear_mipmap, repeat_enable;
uniform sampler2D scene_depth : hint_depth_texture, repeat_disable, filter_nearest;
uniform float brightness = 1.7;
uniform float opacity = 0.45;
uniform float ground_softness = 1.5;

varying flat vec3 soil_color;
varying flat float fade;
varying flat float phase;

void vertex() {
	float age = INSTANCE_CUSTOM.y;
	phase = fract(float(INSTANCE_ID) * 0.618034);
	soil_color = DRY[int(INSTANCE_CUSTOM.x + 0.5)] * brightness;
	fade = smoothstep(0.0, 0.08, age) * (1.0 - smoothstep(0.25, 1.0, age));
	float turn = phase * TAU + (phase - 0.5) * age * 1.5;
	VERTEX.xy = mat2(vec2(cos(turn), sin(turn)), vec2(-sin(turn), cos(turn))) * VERTEX.xy;
	VERTEX.xy *= INSTANCE_CUSTOM.z * (0.5 + 1.5 * sqrt(age));
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
}

void fragment() {
	vec4 behind = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, texture(scene_depth, SCREEN_UV).r, 1.0);
	float gap = VERTEX.z - behind.z / behind.w;
	float disc = 1.0 - smoothstep(0.1, 1.0, length(UV * 2.0 - 1.0));
	float cloud = texture(grain, UV * 0.3 + vec2(phase * 7.0, phase * 3.0)).r;
	float near_camera = smoothstep(1.0, 5.0, -VERTEX.z);
	ALBEDO = soil_color * (0.8 + 0.4 * cloud);
	ALPHA = opacity * fade * disc * smoothstep(0.15, 0.65, cloud * 0.6 + disc * 0.5) * clamp(gap / ground_softness, 0.0, 1.0) * near_camera;
}

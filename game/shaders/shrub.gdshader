shader_type spatial;
render_mode diffuse_lambert, specular_disabled, world_vertex_coords;

#include "wind.gdshaderinc"

void vertex() {
	vec3 root = MODEL_MATRIX[3].xyz;
	float height = max(VERTEX.y - root.y, 0.0);
	VERTEX.xz += wind(root) * height * height * 0.03;
}

void fragment() {
	// Vertex colours are picked in sRGB, as in LowPoly.
	ALBEDO = mix(pow((COLOR.rgb + 0.055) / 1.055, vec3(2.4)), COLOR.rgb / 12.92, lessThan(COLOR.rgb, vec3(0.04045)));
	ROUGHNESS = 1.0;
}

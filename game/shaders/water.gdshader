shader_type spatial;
render_mode cull_disabled, diffuse_lambert;

// UV.x is the distance along the canal, so the waves drift with it. COLOR.r is random per facet.
uniform sampler2D depth_texture : hint_depth_texture, repeat_disable, filter_nearest;
uniform vec3 shallow : source_color = vec3(0.24, 0.52, 0.50);
uniform vec3 deep : source_color = vec3(0.04, 0.20, 0.27);
uniform vec3 foam : source_color = vec3(0.86, 0.93, 0.92);
uniform float wave_height = 0.07;
uniform float drift = 1.2;

varying vec3 world;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float along = UV.x - TIME * drift;
	float wave = sin(along * 0.75 + 0.4 * sin(world.z * 0.5)) + 0.7 * sin(along * 1.3 + (world.x - world.z) * 0.6);
	VERTEX.y += wave * wave_height;
	world.y += wave * wave_height;
}

void fragment() {
	// One normal per facet, steeper than the real waves so they catch the light.
	vec3 facet = normalize(cross(dFdx(world), dFdy(world)));
	facet *= sign(facet.y);
	facet = normalize(vec3(facet.x * 2.0, facet.y, facet.z * 2.0));
	vec3 normal = (VIEW_MATRIX * vec4(facet, 0.0)).xyz;
	NORMAL = FRONT_FACING ? normal : -normal;
	ROUGHNESS = 0.18;
	SPECULAR = 0.5;
	float shade = 0.9 + 0.2 * COLOR.r;
	if (FRONT_FACING) {
		// Straight down to whatever is behind the surface, so the shoreline holds still as the camera turns.
		float depth = textureLod(depth_texture, SCREEN_UV, 0.0).r;
		vec4 behind = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
		float below = world.y - (INV_VIEW_MATRIX * vec4(behind.xyz / behind.w, 1.0)).y;
		float murk = 1.0 - exp(-max(below, 0.0) * 0.9);
		float shore = 0.3 + 0.1 * sin(UV.x * 1.7 - TIME * 1.1) * sin(world.z * 1.3 + TIME * 0.7);
		float line = 1.0 - smoothstep(shore * 0.4, shore, below);
		ALBEDO = mix(mix(shallow, deep, murk) * shade, foam, line * 0.8);
		ALPHA = mix(mix(0.45, 0.9, murk), 0.85, line);
	} else {
		// From below there is no bed behind the surface to measure.
		ALBEDO = shallow * shade;
		ALPHA = 0.75;
	}
}

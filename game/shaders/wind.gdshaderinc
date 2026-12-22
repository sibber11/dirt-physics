// How far a plant rooted here leans, shared so all plants sway in the same wind.
vec2 wind(vec3 root) {
	float gust = sin(TIME * 1.3 + root.x * 0.13 + root.z * 0.09) * 0.6 + sin(TIME * 2.9 + root.x * 0.9 + root.z * 0.7) * 0.25;
	return vec2(0.8, 0.45) * gust;
}

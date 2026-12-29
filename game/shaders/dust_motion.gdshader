shader_type particles;

uniform float gravity = 19.6;
uniform float drag = 0.4;

void start() {
	CUSTOM.y = 0.0;
}

void process() {
	CUSTOM.y += DELTA / CUSTOM.w;
	ACTIVE = CUSTOM.y < 1.0;
	VELOCITY.y -= gravity * DELTA;
	VELOCITY *= exp(-drag * DELTA);
}

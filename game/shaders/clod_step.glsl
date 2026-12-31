#[compute]
#version 450

layout(constant_id = 0) const int MODE = 0;
layout(local_size_x = 64) in;

#include "res://shaders/dig_data.glslinc"

const int BEGIN = 0;
const int COUNT = 1;
const int SUM_BLOCKS = 2;
const int SCAN_SUMS = 3;
const int SCAN_BLOCKS = 4;
const int SORT = 5;
const int KEEP = 6;
const int LIST = 7;
const int PREDICT = 8;
const int SOLVE = 9;
const int FINISH = 10;
const int RECORD = 11;
const int DRAW = 12;

const float HALF_WORLD = 94.0;
const float GRAVITY = 19.6;
const float TOP_SPEED = 25.0;
const float TOP_RISE = 3.0;
const float FIRMNESS = 0.008;
const float STILL = 0.0002;
const float SETTLED = 0.001;
const float HELD_BY = 3.0;
const float RELAXATION = 1.6;
const float MOST_PUSH = 0.02;
const float STATIC_FRICTION = 0.7;
const float SLIDING_FRICTION = 0.6;
const float GROUND_FRICTION = 0.8;
const float STEEL_FRICTION = 0.3;
const float MOVING_SPEED = 0.5;
const float LANDING = 4.0;
const float ROLLING = 0.5;
const float REST_SPEED = 0.15;
const float REST_TIME = 0.4;
const float WAKING_MOVE = 0.002;
const float WAKING_DEPTH = 0.09;
const float WAKING_GAP = 0.15;
const float WAKING_HEIGHT = 0.6;
const vec2 SETTLE_TIME = vec2(1.0, 2.5);
const float SHORT_OF_SPARES = 0.15;
const float HURRY = 0.2;
const float MELT_PER_TICK = 0.0005;
const float GONE = 0.06;
const float TOUCHES_GROUND = 0.06;

ivec3 cell_of(vec3 p) {
	return ivec3(floor(p / CELL));
}

uint key_of(ivec3 cell) {
	uvec3 c = uvec3(cell + 512) & 1023u;
	return c.x | (c.y << 10) | (c.z << 20);
}

ivec3 cell_from(uint key) {
	return ivec3(key & 1023u, (key >> 10) & 1023u, (key >> 20) & 1023u) - 512;
}

uint slot_of(uint key) {
	return mixed(key) & (TABLE - 1u);
}

vec3 rubbed(vec3 slip, float depth, float still_grip, float sliding_grip) {
	float distance = length(slip);
	if (distance < 1e-7) {
		return vec3(0.0);
	}
	return slip * (distance < still_grip * depth ? 1.0 : min(1.0, sliding_grip * depth / distance));
}

void draw(uint id) {
	vec3 p = mix(last[id].xyz, now[id].xyz, fraction);
	vec4 q = spin[id];
	vec3 stretch = now[id].w * (0.85 + 0.4 * vec3(random(id * 3u), random(id * 3u + 1u), random(id * 3u + 2u)));
	vec3 x = stretch.x * vec3(1.0 - 2.0 * (q.y * q.y + q.z * q.z), 2.0 * (q.x * q.y + q.w * q.z), 2.0 * (q.x * q.z - q.w * q.y));
	vec3 y = stretch.y * vec3(2.0 * (q.x * q.y - q.w * q.z), 1.0 - 2.0 * (q.x * q.x + q.z * q.z), 2.0 * (q.y * q.z + q.w * q.x));
	vec3 z = stretch.z * vec3(2.0 * (q.x * q.z + q.w * q.y), 2.0 * (q.y * q.z - q.w * q.x), 1.0 - 2.0 * (q.x * q.x + q.y * q.y));
	drawn[id * 4u] = vec4(x.x, y.x, z.x, p.x);
	drawn[id * 4u + 1u] = vec4(x.y, y.y, z.y, p.y);
	drawn[id * 4u + 2u] = vec4(x.z, y.z, z.z, p.z);
	drawn[id * 4u + 3u] = vec4(float(kinds[id]), 0.0, 0.0, 0.0);
}

void begin() {
	state.moving = 0u;
	state.lost = 0u;
	state.shifts = 0u;
	for (int m = 0; m < MACHINES; m++) {
		state.cut_firm[m] = 0u;
		state.cut_loose[m] = 0u;
	}
	for (int n = 0; n < MACHINES * KINDS; n++) {
		state.load[n] = 0u;
	}
	state.crowded = uint(state.awake > awake_limit);
	state.awake = 0u;
	state.tiles_on = 0u;
}

void count_clod(uint i) {
	if (pos_in[i].w <= 0.0) {
		return;
	}
	uint key = key_of(cell_of(pos_in[i].xyz));
	key_in[i] = key;
	atomicAdd(counts[slot_of(key)], 1u);
}

void sum_block(uint block) {
	uint total = 0u;
	for (uint i = 0u; i < BLOCK; i++) {
		total += counts[block * BLOCK + i];
	}
	sums[block] = total;
}

void scan_sums() {
	uint total = 0u;
	for (uint i = 0u; i < TABLE / BLOCK; i++) {
		uint here = sums[i];
		sums[i] = total;
		total += here;
	}
	starts[TABLE] = total;
}

void scan_block(uint block) {
	uint total = sums[block];
	for (uint i = 0u; i < BLOCK; i++) {
		starts[block * BLOCK + i] = total;
		total += counts[block * BLOCK + i];
	}
}

void sort(uint i) {
	if (pos_in[i].w <= 0.0) {
		return;
	}
	uint slot = slot_of(key_in[i]);
	uint to = starts[slot] + atomicAdd(counts[slot], 0xffffffffu) - 1u;
	pos_out[to] = pos_in[i];
	old_out[to] = old_in[i];
	velocity_out[to] = velocity_in[i];
	key_out[to] = key_in[i];
}

bool near_steel(vec4 p) {
	for (int m = 0; m < MACHINES; m++) {
		if (motion[m].w == 0.0 || distance(p.xyz, places[m].xyz) > places[m].w + p.w) {
			continue;
		}
		for (int b = m * BOXES_PER_MACHINE; b < m * BOXES_PER_MACHINE + BOXES; b++) {
			vec3 size = boxes[b].half_size.xyz;
			vec3 q = (boxes[b].into * vec4(p.xyz, 1.0)).xyz;
			if (size.x > 0.0 && distance(q, clamp(q, -size, size)) < p.w + WAKING_GAP) {
				return true;
			}
		}
	}
	return false;
}

bool is_in_pile(int m, vec3 p) {
	if (distance(p, places[m].xyz) > places[m].w) {
		return false;
	}
	Box pile = boxes[m * BOXES_PER_MACHINE + PILE_BOX];
	return pile.half_size.x > 0.0 && all(lessThan(abs((pile.into * vec4(p, 1.0)).xyz), pile.half_size.xyz));
}

int carrier_of(vec3 p) {
	for (int m = 0; m < MACHINES; m++) {
		if (boxes[m * BOXES_PER_MACHINE + PILE_BOX].half_size.w > 0.0 && is_in_pile(m, p)) {
			return m;
		}
	}
	return -1;
}

void weigh(vec4 p, uint id) {
	for (int m = 0; m < MACHINES; m++) {
		if (is_in_pile(m, p.xyz)) {
			atomicAdd(state.load[m * KINDS + int(kinds[id])], uint(p.w * p.w * p.w * DIRT_PER_CUBE * DIRT_UNITS + 0.5));
		}
	}
}

bool lost_its_ground(vec4 p) {
	return tile_cut[tile_of(ground_cell(p.xz))] + 2u >= tick && p.y - p.w < surface_under(p.xz).w + WAKING_HEIGHT;
}

void wake_around(uint i) {
	ivec3 cell = cell_from(key_in[i]);
	for (int n = 0; n < 27; n++) {
		uint key = key_of(cell + ivec3(n % 3, (n / 3) % 3, n / 9) - 1);
		uint slot = slot_of(key);
		for (uint j = starts[slot]; j < starts[slot + 1u]; j++) {
			if (j != i && key_in[j] == key && velocity_in[j].w >= REST_TIME) {
				velocity_in[j].w = 0.0;
			}
		}
	}
}

void drop_soil(int cell, float dirt, uint kind, uint seed) {
	float share = dirt / (dirt + ground[cell].y * LOOSE_FILL * GROUND_AREA);
	if (kind != loose_kind(cell) && random(seed) < share) {
		soils[cell] = (soils[cell] & ~3u) | kind;
	}
}

void deposit(vec2 at, float dirt, uint id) {
	vec2 g = clamp(at / GROUND_CELL + float(GRID / 2), vec2(1.0), vec2(float(GRID) - 2.001));
	ivec2 c = ivec2(g);
	vec2 f = g - vec2(c);
	int whole = int(dirt * CHANGE_UNITS + 0.5);
	int b = int(float(whole) * f.x * (1.0 - f.y));
	int d = int(float(whole) * (1.0 - f.x) * f.y);
	int e = int(float(whole) * f.x * f.y);
	int parts[4] = int[4](whole - b - d - e, b, d, e);
	for (int n = 0; n < 4; n++) {
		int cell = ground_index(c + ivec2(n & 1, n >> 1));
		if (parts[n] > 0) {
			atomicAdd(change[cell], parts[n]);
			drop_soil(cell, float(parts[n]) / CHANGE_UNITS, kinds[id], tick * 4001u + id * 4u + uint(n));
		}
	}
	mark(c);
	mark(c + 1);
}

void melt(uint i, uint id, vec4 p) {
	float cube = p.w * p.w * p.w;
	float left = pow(max(cube - MELT_PER_TICK, 0.0), 1.0 / 3.0);
	if (left < GONE) {
		left = 0.0;
	}
	deposit(p.xz, (cube - left * left * left) * DIRT_PER_CUBE, id);
	p.y -= p.w - left;
	p.w = left;
	pos_in[i] = p;
	last[id] = p;
	now[id] = p;
	draw(id);
	if (left == 0.0) {
		spare_ids[atomicAdd(state.spare, 1)] = id;
		wake_around(i);
	}
}

void list_clod(uint i) {
	vec4 p = pos_in[i];
	uint id = uint(old_in[i].w + 0.5);
	float slow = velocity_in[i].w;
	int carrier = slow >= REST_TIME || state.crowded == 1u ? carrier_of(p.xyz) : -1;
	weigh(p, id);
	if (state.crowded == 1u && slow > 0.0 && carrier < 0) {
		slow = max(slow, REST_TIME);
	}
	if (slow >= REST_TIME) {
		if (near_steel(p) || lost_its_ground(p) || (carrier >= 0 && motion[carrier].w > 0.0)) {
			slow = 0.0;
		} else {
			slow += delta * float(SUBSTEPS);
			velocity_in[i].xyz = vec3(0.0);
		}
		velocity_in[i].w = slow;
	}
	if (slow >= REST_TIME && settles == 1u && carrier < 0) {
		float height = surface_under(p.xz).w;
		float wait = mix(SETTLE_TIME.x, SETTLE_TIME.y, random(id));
		if (float(state.live) > float(limit) * (1.0 - SHORT_OF_SPARES)) {
			wait = max(REST_TIME, wait * HURRY);
		}
		if (p.y < height || (slow > wait && p.y - p.w < height + TOUCHES_GROUND)) {
			melt(i, id, p);
		}
	}
	pos_out[i] = pos_in[i];
	if (slow < REST_TIME) {
		uint n = atomicAdd(state.awake, 1u);
		if (n < awake_limit) {
			awake_ids[n] = i;
		} else if (length(velocity_in[i].xyz) < REST_SPEED) {
			velocity_in[i].w += delta * float(SUBSTEPS);
		}
	}
}

void predict(uint i) {
	vec4 p = pos_in[i];
	vec4 under = surface_under(p.xz);
	float depth = p.w - (p.y - under.w) * under.y;
	if (depth > 0.0) {
		p.xyz += under.xyz * depth;
	}
	vec3 v = velocity_in[i].xyz;
	v.y -= GRAVITY * delta;
	old_in[i].xyz = p.xyz;
	pos_in[i].xyz = p.xyz + v * delta;
	eased_and_touching[i] = vec4(0.0);
}

vec3 without_bounce(vec3 moved, vec3 normal) {
	return normal * max(0.0, dot(moved, normal));
}

vec3 pushed_by_machine(int m, vec3 p, inout vec3 old, float radius) {
	int first = m * BOXES_PER_MACHINE + int(substep) * BOXES;
	for (int b = first; b < first + BOXES; b++) {
		Box box = boxes[b];
		if (box.half_size.x == 0.0) {
			continue;
		}
		vec3 q = (box.into * vec4(p, 1.0)).xyz;
		vec3 nearest = clamp(q, -box.half_size.xyz, box.half_size.xyz);
		vec3 gap = q - nearest;
		float distance = length(gap);
		vec3 normal;
		float depth;
		if (distance > 1e-5) {
			if (distance >= radius) {
				continue;
			}
			normal = gap / distance;
			depth = radius - distance;
		} else {
			vec3 inside = box.half_size.xyz - abs(q);
			float up = box.half_size.y - q.y;
			vec3 side = vec3(q.x < 0.0 ? -1.0 : 1.0, 1.0, q.z < 0.0 ? -1.0 : 1.0);
			if (inside.x < inside.z && inside.x < up) {
				normal = vec3(side.x, 0.0, 0.0);
				depth = inside.x + radius;
			} else if (inside.z < up) {
				normal = vec3(0.0, 0.0, side.z);
				depth = inside.z + radius;
			} else {
				normal = vec3(0.0, 1.0, 0.0);
				depth = up + radius;
			}
		}
		normal = mat3(box.out_of) * normal;
		vec3 carried = (box.out_of * vec4(q, 1.0) - box.out_of_before * vec4(q, 1.0)).xyz;
		p += normal * depth;
		old += without_bounce(p - old - carried, normal);
		vec3 slip = p - old - carried;
		slip -= normal * dot(slip, normal);
		p -= rubbed(slip, depth, STEEL_FRICTION, STEEL_FRICTION);
	}
	return p;
}

vec3 pushed_by_boxes(vec3 p, inout vec3 old, float radius) {
	for (int m = 0; m < MACHINES; m++) {
		if (distance(p, places[m].xyz) < places[m].w + radius) {
			p = pushed_by_machine(m, p, old, radius);
		}
	}
	return p;
}

void solve(uint i) {
	vec4 a = pos_in[i];
	vec3 moved = a.xyz - old_in[i].xyz;
	bool pushing = length(moved) > WAKING_MOVE;
	float lightness = 1.0 / (a.w * a.w * a.w);
	ivec3 cell = cell_from(key_in[i]);
	vec3 push = vec3(0.0);
	vec3 quiet = vec3(0.0);
	float contacts = 0.0;
	for (int z = -1; z <= 1; z++) {
		for (int y = -1; y <= 1; y++) {
			for (int x = -1; x <= 1; x++) {
				uint key = key_of(cell + ivec3(x, y, z));
				uint slot = slot_of(key);
				uint end = starts[slot + 1u];
				for (uint j = starts[slot]; j < end; j++) {
					if (j == i || key_in[j] != key) {
						continue;
					}
					vec4 b = pos_in[j];
					vec3 apart = a.xyz - b.xyz;
					float reach = a.w + b.w;
					float squared = dot(apart, apart);
					if (b.w <= 0.0 || squared >= reach * reach || squared < 1e-10) {
						continue;
					}
					float distance = sqrt(squared);
					vec3 normal = apart / distance;
					float depth = reach - distance;
					bool resting = velocity_in[j].w >= REST_TIME;
					if (resting && (pushing || depth > WAKING_DEPTH)) {
						velocity_in[j].w = 0.0;
					}
					float share = resting ? 1.0 : lightness / (lightness + 1.0 / (b.w * b.w * b.w));
					vec3 slip = moved - (resting ? vec3(0.0) : b.xyz - old_in[j].xyz);
					float closing = max(0.0, -dot(slip, normal));
					slip -= normal * dot(slip, normal);
					push += (normal * depth - rubbed(slip, depth, STATIC_FRICTION, SLIDING_FRICTION)) * share;
					quiet += normal * max(0.0, depth - closing - FIRMNESS) * share;
					contacts += 1.0;
				}
			}
		}
	}
	vec3 p = a.xyz;
	vec3 old = old_in[i].xyz;
	if (contacts > 0.0) {
		float eased = min(1.0, RELAXATION / contacts);
		eased *= min(1.0, MOST_PUSH / max(length(push) * eased, 1e-6));
		p += push * eased;
		old += quiet * eased;
	}
	p = pushed_by_boxes(p, old, a.w);
	vec4 under = surface_under(p.xz);
	float depth = a.w - (p.y - under.w) * under.y;
	if (depth > 0.0) {
		p += under.xyz * depth;
		old += without_bounce(p - old, under.xyz);
		vec3 slip = p - old;
		slip -= under.xyz * dot(slip, under.xyz);
		p -= rubbed(slip, depth, GROUND_FRICTION, GROUND_FRICTION);
		contacts += HELD_BY;
	}
	p.xz = clamp(p.xz, vec2(-HALF_WORLD), vec2(HALF_WORLD));
	pos_out[i] = vec4(p, a.w);
	eased_and_touching[i] = vec4(eased_and_touching[i].xyz + old - old_in[i].xyz, contacts);
	old_in[i].xyz = old;
}

void finish(uint i) {
	vec3 moved = pos_in[i].xyz - old_in[i].xyz;
	vec4 eased = eased_and_touching[i];
	if (length(moved + eased.xyz) < (eased.w >= HELD_BY ? SETTLED : STILL)) {
		pos_in[i].xyz = old_in[i].xyz - eased.xyz;
		moved = vec3(0.0);
	}
	vec3 v = moved / delta;
	int carrier = v.y > TOP_RISE ? carrier_of(pos_in[i].xyz) : -1;
	v.y = min(v.y, TOP_RISE + (carrier < 0 ? 0.0 : max(0.0, motion[carrier].y)));
	velocity_in[i].xyz = v * min(1.0, TOP_SPEED / max(length(v), 1e-5));
}

vec4 turned(vec4 a, vec4 b) {
	return vec4(a.w * b.xyz + b.w * a.xyz + cross(a.xyz, b.xyz), a.w * b.w - dot(a.xyz, b.xyz));
}

void record(uint i) {
	vec4 p = pos_in[i];
	uint id = uint(old_in[i].w + 0.5);
	vec3 moved = p.xyz - now[id].xyz;
	vec3 before = now[id].xyz - last[id].xyz;
	last[id] = now[id];
	now[id] = p;
	float across = length(moved.xz);
	if (across > 0.002) {
		vec3 axis = vec3(moved.z, 0.0, -moved.x) / across;
		float angle = min(across / p.w * ROLLING, 0.6);
		spin[id] = normalize(turned(vec4(axis * sin(angle * 0.5), cos(angle * 0.5)), spin[id]));
	}
	float tick_time = delta * float(SUBSTEPS);
	float speed = length(moved) / tick_time;
	velocity_in[i].w = speed < REST_SPEED ? velocity_in[i].w + tick_time : 0.0;
	if (length(before) / tick_time - speed > LANDING) {
		report(p.xyz, moved / tick_time, p.w * p.w * p.w * DIRT_PER_CUBE, kinds[id], id * 31u + tick * 7919u);
	}
	if (speed > MOVING_SPEED) {
		atomicAdd(state.moving, 1u);
	}
	if (!(p.y > -40.0 && p.y < 200.0)) {
		atomicAdd(state.lost, 1u);
	}
}

void main() {
	uint i = gl_GlobalInvocationID.x;
	if (MODE == BEGIN) {
		if (i == 0u) {
			begin();
		}
	} else if (MODE == SUM_BLOCKS) {
		sum_block(i);
	} else if (MODE == SCAN_SUMS) {
		if (i == 0u) {
			scan_sums();
		}
	} else if (MODE == SCAN_BLOCKS) {
		scan_block(i);
	} else if (MODE == KEEP) {
		if (i == 0u) {
			state.live = starts[TABLE];
		}
	} else if (MODE == COUNT || MODE == SORT || MODE == LIST) {
		if (i < state.live) {
			if (MODE == COUNT) {
				count_clod(i);
			} else if (MODE == SORT) {
				sort(i);
			} else {
				list_clod(i);
			}
		}
	} else if (i < min(state.awake, awake_limit)) {
		uint clod = awake_ids[i];
		if (MODE == PREDICT) {
			predict(clod);
		} else if (MODE == SOLVE) {
			solve(clod);
		} else if (MODE == FINISH) {
			finish(clod);
		} else if (MODE == RECORD) {
			record(clod);
		} else if (MODE == DRAW) {
			draw(uint(old_in[clod].w + 0.5));
		}
	}
}

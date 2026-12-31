#[compute]
#version 450

layout(constant_id = 0) const int MODE = 0;
layout(local_size_x = 64) in;

#include "res://shaders/dig_data.glslinc"

const int CUT = 0;
const int LIST_TILES = 1;
const int SLIDE = 2;
const int APPLY = 3;
const int COPY_TOPS = 4;
const int EDIT = 5;
const int BIRTH = 6;

const int CUT_WIDTH = 32;
const float DEEPEST_DIG = 1.0;
const float DEEPEST_BITE = 1.5;
const float LEAST_BITE = 0.02;
const int CLODS_PER_CELL = 6;
const float SHARE = 0.2;
const float CRUMBLE = 0.05;
const float DUG = 0.05;
const float CREEP = 0.002;
const float RUNNING = 0.03;
const float FALLING_AWAY = 0.01;
const uint DRAIN_EVERY = 15u;

const ivec2 AROUND[4] = ivec2[4](ivec2(1, 0), ivec2(-1, 0), ivec2(0, 1), ivec2(0, -1));

bool is_on(int tile) {
	return tile_changed[tile] + TILE_ACTIVE >= tick;
}

bool place_clod(vec4 p, vec3 velocity, uint kind) {
	int left = atomicAdd(state.spare, -1);
	if (left <= 0) {
		atomicAdd(state.spare, 1);
		return false;
	}
	uint i = atomicAdd(state.live, 1u);
	if (i >= limit) {
		atomicAdd(state.live, 0xffffffffu);
		atomicAdd(state.spare, 1);
		return false;
	}
	uint id = spare_ids[left - 1];
	pos_in[i] = p;
	old_in[i] = vec4(p.xyz, float(id));
	velocity_in[i] = vec4(velocity, 0.0);
	kinds[id] = kind;
	last[id] = p;
	now[id] = p;
	return true;
}

bool make_clod(vec2 at, float bottom, float height, float radius, uint kind, uint seed) {
	vec2 aside = (vec2(random(seed + 1u), random(seed + 2u)) - 0.5) * GROUND_CELL;
	vec4 p = vec4(at.x + aside.x, bottom + radius + random(seed + 3u) * max(0.0, height - radius), at.y + aside.y, radius);
	Box spout = boxes[int(tool) * BOXES_PER_MACHINE + SPOUT_BOX];
	if (spout.half_size.x > 0.0) {
		vec3 inside = vec3(random(seed + 1u), random(seed + 2u), random(seed + 3u)) * 2.0 - 1.0;
		p.xyz = (spout.out_of * vec4(inside * spout.half_size.xyz, 1.0)).xyz;
	}
	return place_clod(p, vec3(0.0), kind);
}

void birth(uint k) {
	vec4 p = birth_list[k * 2u];
	vec4 start = birth_list[k * 2u + 1u];
	if (!place_clod(p, start.xyz, uint(start.w + 0.5))) {
		ivec2 c = ground_cell(p.xz);
		atomicAdd(change[ground_index(c)], int(p.w * p.w * p.w * DIRT_PER_CUBE * CHANGE_UNITS + 0.5));
		mark(c);
	}
}

void cut(uint k) {
	Box blade = boxes[int(tool) * BOXES_PER_MACHINE + CUT_BOX];
	vec3 up = blade.out_of[1].xyz;
	ivec2 c = ground_cell(blade.out_of[3].xz) - CUT_WIDTH / 2 + ivec2(int(k) % CUT_WIDTH, int(k) / CUT_WIDTH);
	if (blade.half_size.x == 0.0 || up.y < 0.3 || any(lessThan(c, ivec2(2))) || any(greaterThan(c, ivec2(GRID - 3)))) {
		return;
	}
	vec2 at = ground_place(c);
	vec3 middle = blade.out_of[3].xyz;
	float edge = middle.y - dot(up.xz, at - middle.xz) / up.y;
	vec3 q = (blade.into * vec4(at.x, edge, at.y, 1.0)).xyz;
	if (abs(q.x) > blade.half_size.x || abs(q.z) > blade.half_size.z) {
		return;
	}
	int here = ground_index(c);
	vec2 g = ground[here];
	float bite = min(g.x + g.y - max(edge, min(natural[here] - DEEPEST_DIG, g.x)), DEEPEST_BITE);
	if (bite < LEAST_BITE) {
		return;
	}
	float from_loose = min(bite, g.y);
	float from_firm = bite - from_loose;
	ground[here] = g - vec2(from_firm, from_loose);
	atomicAdd(state.cut_firm[tool], uint(from_firm * GROUND_AREA * DIRT_UNITS));
	atomicAdd(state.cut_loose[tool], uint(from_loose * GROUND_AREA * DIRT_UNITS));
	mark(c);
	tile_cut[tile_of(c)] = tick;
	float dirt = pending[here] + (from_firm + from_loose * LOOSE_FILL) * GROUND_AREA;
	float bottom = g.x + g.y - bite;
	report(vec3(at.x, bottom, at.y), motion[tool].xyz, (from_firm + from_loose * LOOSE_FILL) * GROUND_AREA, from_loose > from_firm ? loose_kind(here) : natural_kind(here), uint(here) + tick * 7919u);
	for (int n = 0; n < CLODS_PER_CELL; n++) {
		uint seed = mixed(uint(here) * 31u + tick * 7919u) + uint(n) * 6u;
		float radius = mix(SMALLEST, BIGGEST, random(seed));
		float needed = radius * radius * radius * DIRT_PER_CUBE;
		uint kind = random(seed + 5u) * bite < from_loose ? loose_kind(here) : natural_kind(here);
		if (needed > dirt || !make_clod(at, bottom, bite, radius, kind, seed)) {
			break;
		}
		dirt -= needed;
	}
	pending[here] = dirt;
}

void slide(ivec2 c) {
	int here = ground_index(c);
	vec2 g = ground[here];
	float gained = 0.0;
	float crumbled = 0.0;
	float arrived = 0.0;
	uint newcomer = 0u;
	for (int n = 0; n < 4; n++) {
		ivec2 beside = c + AROUND[n];
		if (any(lessThan(beside, ivec2(0))) || any(greaterThan(beside, ivec2(GRID - 1))) || !is_on(tile_of(beside))) {
			continue;
		}
		int there = ground_index(beside);
		vec2 other = ground[there];
		float drop = g.x + g.y - other.x - other.y;
		float over = drop - repose[loose_kind(here)] * GROUND_CELL;
		float under = -drop - repose[loose_kind(there)] * GROUND_CELL;
		if (over > 0.0) {
			gained -= min(over * SHARE, g.y * 0.25);
		} else if (under > 0.0) {
			float part = min(under * SHARE, other.y * 0.25);
			gained += part;
			arrived += part;
			if (random(uint(here) * 5u + uint(n) + tick * 7919u) * arrived < part) {
				newcomer = loose_kind(there) + 1u;
			}
		}
		float wall = g.x - other.x - other.y - firm_slope[natural_kind(here)] * GROUND_CELL - max(0.0, natural[here] - natural[there]);
		if (wall > 0.0 && natural[there] - other.x > DUG) {
			crumbled = max(crumbled, min(CRUMBLE, wall * SHARE));
		}
	}
	if (random(uint(here) + tick * 104729u) * (g.y + arrived) >= arrived) {
		newcomer = 0u;
	}
	flow[here] = vec2(float(newcomer) + crumbled, gained);
}

void set_loose_kind(int cell, uint kind) {
	soils[cell] = (soils[cell] & ~3u) | kind;
}

void apply(ivec2 c) {
	int here = ground_index(c);
	vec2 g = ground[here];
	float crumbled = fract(flow[here].x);
	uint newcomer = uint(flow[here].x);
	float dirt = float(change[here]) / CHANGE_UNITS;
	change[here] = 0;
	if (tick % DRAIN_EVERY == 0u) {
		dirt += pending[here];
		pending[here] = 0.0;
	}
	float rise = flow[here].y + (crumbled + dirt / GROUND_AREA) / LOOSE_FILL;
	g = vec2(g.x - crumbled, max(0.0, g.y + rise));
	ground[here] = g;
	if (newcomer > 0u) {
		set_loose_kind(here, newcomer - 1u);
	}
	if (g.y < BARE || random(uint(here) + tick * 15485863u) * g.y < crumbled) {
		set_loose_kind(here, natural_kind(here));
	}
	if (abs(rise) + crumbled > CREEP) {
		mark(c);
	}
	if (flow[here].y > RUNNING) {
		report(vec3(ground_place(c).x, g.x + g.y, ground_place(c).y), vec3(0.0), flow[here].y * LOOSE_FILL * GROUND_AREA, loose_kind(here), uint(here) * 3u + tick * 6151u);
	}
	if (rise - crumbled < -FALLING_AWAY) {
		tile_cut[tile_of(c)] = tick;
	}
	imageStore(surface, c, vec4(g.x + g.y, g.y, natural[here] - g.x, float(loose_kind(here))));
}

void copy_top(int k) {
	int chunk = k / (CHUNK_POINTS * CHUNK_POINTS);
	int inside = k % (CHUNK_POINTS * CHUNK_POINTS);
	ivec2 c = ivec2(chunk % CHUNKS, chunk / CHUNKS) * CHUNK + ivec2(inside % CHUNK_POINTS, inside / CHUNK_POINTS);
	tops[k] = top_of(min(c, ivec2(GRID - 1))) / GROUND_CELL;
}

void edit(vec4 wanted) {
	int here = int(wanted.x + 0.5);
	ivec2 c = ivec2(here % GRID, here / GRID);
	vec2 g = ground[here] + wanted.yz;
	float missing = min(0.0, g.y);
	ground[here] = vec2(g.x + missing * LOOSE_FILL, g.y - missing);
	if (wanted.w > 0.5) {
		set_loose_kind(here, uint(wanted.w - 0.5));
	}
	mark(c);
	if (wanted.y + wanted.z < -FALLING_AWAY) {
		tile_cut[tile_of(c)] = tick;
	}
}

void main() {
	uint i = gl_GlobalInvocationID.x;
	if (MODE == CUT) {
		cut(i);
	} else if (MODE == LIST_TILES) {
		if (i < TILE_COUNT && is_on(int(i))) {
			tile_ids[atomicAdd(state.tiles_on, 1u)] = i;
		}
	} else if (MODE == COPY_TOPS) {
		if (i < uint(CHUNKS * CHUNKS * CHUNK_POINTS * CHUNK_POINTS) && state.tiles_on > 0u) {
			copy_top(int(i));
		}
	} else if (MODE == EDIT) {
		if (i < edits) {
			edit(edit_list[i]);
		}
	} else if (MODE == BIRTH) {
		if (i < births) {
			birth(i);
		}
	} else if (i < state.tiles_on * TILE_CELLS) {
		int tile = int(tile_ids[i / TILE_CELLS]);
		int inside = int(i % TILE_CELLS);
		ivec2 c = ivec2(tile % TILES, tile / TILES) * TILE + ivec2(inside % TILE, inside / TILE);
		if (MODE == SLIDE) {
			slide(c);
		} else if (MODE == APPLY) {
			apply(c);
		}
	}
}

#[compute]
#version 450

layout(constant_id = 0) const int MODE = 0;
layout(local_size_x = 64) in;

#include "res://prototype/dig_data.glslinc"

const int CUT = 0;
const int LIST_TILES = 1;
const int SLIDE = 2;
const int APPLY = 3;
const int COPY_PATCH = 4;

const int CUT_WIDTH = 32;
const float DEEPEST_DIG = 1.0;
const float DEEPEST_BITE = 1.5;
const float LEAST_BITE = 0.02;
const int CLODS_PER_CELL = 6;
const float REPOSE = 0.7;
const float FIRM_SLOPE = 1.7;
const float SHARE = 0.2;
const float CRUMBLE = 0.05;
const float DUG = 0.05;
const float CREEP = 0.002;
const float FALLING_AWAY = 0.01;
const uint DRAIN_EVERY = 15u;

const ivec2 AROUND[4] = ivec2[4](ivec2(1, 0), ivec2(-1, 0), ivec2(0, 1), ivec2(0, -1));

bool is_on(int tile) {
	return tile_changed[tile] + TILE_ACTIVE >= tick;
}

bool make_clod(vec2 at, float bottom, float height, float radius, uint seed) {
	int left = atomicAdd(state.spare, -1);
	if (left <= 0) {
		atomicAdd(state.spare, 1);
		return false;
	}
	uint i = atomicAdd(state.live, 1u);
	if (i >= capacity) {
		atomicAdd(state.live, 0xffffffffu);
		atomicAdd(state.spare, 1);
		return false;
	}
	uint id = spare_ids[left - 1];
	vec2 aside = (vec2(random(seed + 1u), random(seed + 2u)) - 0.5) * GROUND_CELL;
	vec4 p = vec4(at.x + aside.x, bottom + radius + random(seed + 3u) * max(0.0, height - radius), at.y + aside.y, radius);
	pos_in[i] = p;
	old_in[i] = vec4(p.xyz, float(id));
	velocity_in[i] = vec4(0.0);
	last[id] = p;
	now[id] = p;
	return true;
}

void cut(uint k) {
	Box blade = boxes[CUT_BOX];
	vec3 up = blade.out_of[1].xyz;
	ivec2 c = cut_from + ivec2(int(k) % CUT_WIDTH, int(k) / CUT_WIDTH);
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
	float bite = min(g.x + g.y - max(edge, natural[here] - DEEPEST_DIG), DEEPEST_BITE);
	if (bite < LEAST_BITE) {
		return;
	}
	float from_loose = min(bite, g.y);
	float from_firm = bite - from_loose;
	ground[here] = g - vec2(from_firm, from_loose);
	atomicAdd(state.cut_firm, uint(from_firm * GROUND_AREA * DIRT_UNITS));
	atomicAdd(state.cut_loose, uint(from_loose * GROUND_AREA * DIRT_UNITS));
	mark(c);
	tile_cut[tile_of(c)] = tick;
	float dirt = pending[here] + (from_firm + from_loose * LOOSE_FILL) * GROUND_AREA;
	float bottom = g.x + g.y - bite;
	for (int n = 0; n < CLODS_PER_CELL; n++) {
		uint seed = mixed(uint(here) * 31u + tick * 7919u) + uint(n) * 5u;
		float radius = mix(SMALLEST, BIGGEST, random(seed));
		float needed = radius * radius * radius * DIRT_PER_CUBE;
		if (needed > dirt || !make_clod(at, bottom, bite, radius, seed)) {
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
	for (int n = 0; n < 4; n++) {
		ivec2 beside = c + AROUND[n];
		if (any(lessThan(beside, ivec2(0))) || any(greaterThan(beside, ivec2(GRID - 1))) || !is_on(tile_of(beside))) {
			continue;
		}
		int there = ground_index(beside);
		vec2 other = ground[there];
		float drop = g.x + g.y - other.x - other.y;
		float limit = REPOSE * GROUND_CELL;
		if (drop > limit) {
			gained -= min((drop - limit) * SHARE, g.y * 0.25);
		} else if (-drop > limit) {
			gained += min((-drop - limit) * SHARE, other.y * 0.25);
		}
		float wall = g.x - other.x - other.y - FIRM_SLOPE * GROUND_CELL - max(0.0, natural[here] - natural[there]);
		if (wall > 0.0 && natural[there] - other.x > DUG) {
			crumbled = max(crumbled, min(CRUMBLE, wall * SHARE));
		}
	}
	flow[here] = vec2(crumbled, gained);
}

void apply(ivec2 c) {
	int here = ground_index(c);
	vec2 g = ground[here];
	vec2 moved = flow[here];
	float dirt = float(change[here]) / CHANGE_UNITS;
	change[here] = 0;
	if (tick % DRAIN_EVERY == 0u) {
		dirt += pending[here];
		pending[here] = 0.0;
	}
	float rise = moved.y + (moved.x + dirt / GROUND_AREA) / LOOSE_FILL;
	g = vec2(g.x - moved.x, max(0.0, g.y + rise));
	ground[here] = g;
	if (abs(rise) + moved.x > CREEP) {
		mark(c);
	}
	if (rise - moved.x < -FALLING_AWAY) {
		tile_cut[tile_of(c)] = tick;
	}
	imageStore(surface, c, vec4(g.x + g.y, g.y, natural[here] - g.x, 0.0));
}

void copy_patch(uint k) {
	ivec2 c = patch_from + ivec2(int(k) % PATCH, int(k) / PATCH);
	patch_heights[k] = top_of(clamp(c, ivec2(0), ivec2(GRID - 1)));
	if (k == 0u) {
		patch_from_world = vec4(ground_place(patch_from), 0.0, 0.0);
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
	} else if (MODE == COPY_PATCH) {
		if (i < uint(PATCH * PATCH)) {
			copy_patch(i);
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

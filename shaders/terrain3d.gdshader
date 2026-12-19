shader_type spatial;
// The whole map floor: fertile meadow, bare ground, forest floor, rock, water and dirt trails.
// terrain_map holds one-hot types (R meadow, G forest, B rock, A water); bare ground is whatever is left.
// overlay_map tints tiles while placing buildings (warm zone, footprint, harvested tiles).

uniform sampler2D terrain_map : filter_linear;
uniform sampler2D trail_map : filter_linear;
uniform sampler2D overlay_map : filter_nearest;
uniform vec2 map_tiles = vec2(224.0, 224.0);
uniform float grid_alpha = 0.0;
uniform float overlay_alpha = 0.0;
// the world's palette (set per world by world3d.gd)
uniform vec3 meadow_a : source_color = vec3(0.24, 0.33, 0.14);
uniform vec3 meadow_b : source_color = vec3(0.34, 0.42, 0.18);
uniform vec3 bare_a : source_color = vec3(0.36, 0.32, 0.22);
uniform vec3 bare_b : source_color = vec3(0.42, 0.38, 0.26);
uniform vec3 bare_c : source_color = vec3(0.33, 0.34, 0.21);
uniform vec3 forest_a : source_color = vec3(0.11, 0.14, 0.09);
uniform vec3 forest_b : source_color = vec3(0.17, 0.19, 0.12);
uniform vec3 rock_a : source_color = vec3(0.30, 0.29, 0.27);
uniform vec3 rock_b : source_color = vec3(0.41, 0.39, 0.36);
uniform vec3 dirt_a : source_color = vec3(0.31, 0.24, 0.16);
uniform vec3 dirt_b : source_color = vec3(0.40, 0.32, 0.22);
uniform vec3 water_a : source_color = vec3(0.07, 0.11, 0.13);
uniform vec3 water_b : source_color = vec3(0.13, 0.19, 0.22);
uniform vec3 shore_c : source_color = vec3(0.30, 0.27, 0.20);

global uniform sampler2D fog_vis_map : filter_linear;
global uniform sampler2D fog_seen_map : filter_linear;
global uniform vec2 fog_world;

varying vec3 wpos;

// 1 = watched now, 0.4 = explored earlier, near-black = never seen
float fog_at(vec2 uv) {
	float vis = texture(fog_vis_map, uv).r;
	float seen = texture(fog_seen_map, uv).r;
	return mix(0.03, mix(0.4, 1.0, vis), seen);
}

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), u.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), u.x), u.y);
}
float fbm(vec2 p) {
	float v = 0.0, a = 0.5;
	for (int i = 0; i < 4; i++) { v += a * noise(p); p *= 2.03; a *= 0.5; }
	return v;
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 tile = wpos.xz;    // one world unit per tile
	vec2 wob = vec2(fbm(tile * 0.9), fbm(tile * 0.9 + 17.3)) - 0.5;
	vec4 t = texture(terrain_map, (tile + wob * 0.8) / map_tiles);
	float trail = smoothstep(0.25, 0.6, texture(trail_map, (tile + wob * 0.7) / map_tiles).r);
	float n = fbm(tile * 0.35);
	float fine = fbm(tile * 3.1);

	// micro detail: grass blades in meadows, grit and small stones in soil
	vec2 rt = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * tile;
	float blades = noise(rt * 9.0) * 0.6 + noise(rt * 17.0 + 5.0) * 0.4;
	// fine detail fades out once it gets smaller than a pixel or two, so it never sparkles
	float pxs = length(fwidth(tile));
	float fine_fade = 1.0 - smoothstep(0.03, 0.09, pxs);
	float grit = mix(0.5, noise(tile * 14.0), fine_fade);
	float stones = smoothstep(0.8, 0.9, noise(tile * 7.0 + 31.0)) * (1.0 - smoothstep(0.05, 0.14, pxs));
	vec3 meadow = mix(meadow_a, meadow_b, n) * (0.88 + fine * 0.22 + (blades - 0.5) * 0.14);
	meadow = mix(meadow, meadow * vec3(1.15, 1.1, 0.75), smoothstep(0.55, 0.8, fbm(tile * 0.25 + 9.0)) * 0.5);   // sun-dried patches
	vec3 bare = mix(bare_a, bare_b, n) * (0.84 + fine * 0.22 + grit * 0.12);
	bare = mix(bare, bare * vec3(0.86, 0.85, 0.84), stones * 0.4);   // small embedded stones, a touch darker than the soil
	bare = mix(bare, bare_c, smoothstep(0.45, 0.75, fbm(tile * 0.6 + 3.0)) * 0.6);
	vec3 forest = mix(forest_a, forest_b, n) * (0.85 + fine * 0.3);
	vec3 rock = mix(rock_a, rock_b, fine) * (0.85 + grit * 0.25);
	vec3 dirt = mix(dirt_a, dirt_b, fine) * (0.85 + grit * 0.2);
	// wheel ruts and footprints along trails
	dirt *= 1.0 - smoothstep(0.6, 0.9, noise(vec2(tile.x * 3.0, tile.y * 3.0) + fine)) * 0.15;
	float ripple = fbm(tile * 1.2 + vec2(TIME * 0.2, TIME * 0.1)) * fbm(tile * 2.0 - vec2(TIME * 0.15, 0.0));
	// deeper water (further from any shore) is darker; sun glints sparkle on the ripples
	float depth = smoothstep(0.75, 1.0, t.a);
	vec3 water = mix(water_a, water_b, ripple * 1.6) * mix(1.15, 0.7, depth);
	float glint = smoothstep(0.62, 0.7, fbm(tile * 4.0 + vec2(TIME * 0.35, -TIME * 0.25)));
	water += vec3(0.5, 0.48, 0.4) * glint * 0.18;

	float plain = clamp(1.0 - (t.r + t.g + t.b + t.a), 0.0, 1.0);
	float sum = max(t.r + t.g + t.b + t.a + plain, 0.001);
	vec3 col = (meadow * t.r + forest * t.g + rock * t.b + water * t.a + bare * plain) / sum;
	float shore = smoothstep(0.15, 0.5, t.a) * (1.0 - smoothstep(0.5, 0.85, t.a));
	col = mix(col, shore_c, shore * 0.7);
	// a thin, slowly breathing line of foam where land meets water
	float foam_band = smoothstep(0.42, 0.55, t.a) * (1.0 - smoothstep(0.6, 0.72, t.a));
	float foam = foam_band * smoothstep(0.35, 0.65, fbm(tile * 2.5 + vec2(TIME * 0.3, TIME * 0.12)) + 0.15 * sin(TIME * 1.3 + tile.x * 0.7));
	col = mix(col, vec3(0.72, 0.74, 0.7), foam * 0.45);
	// soft shade under the forest canopy edge
	col *= 1.0 - smoothstep(0.1, 0.6, t.g) * 0.12;
	col = mix(col, dirt, trail * (1.0 - t.a));

	vec4 ov = texture(overlay_map, tile / map_tiles);
	col = mix(col, ov.rgb, ov.a * overlay_alpha);

	vec2 f = fract(tile);
	vec2 px = fwidth(tile);
	vec2 edge = min(f, 1.0 - f) / max(px, vec2(0.0001));
	float line = 1.0 - smoothstep(0.0, 1.2, min(edge.x, edge.y));
	col = mix(col, col * 0.45, line * grid_alpha);

	// relief: a bump from the same noise, stronger on rough ground, none on water
	float hgt = fbm(tile * 1.7) * 0.6 + fine * 0.25 + stones * plain * 0.08;
	hgt *= (1.0 - t.a);
	vec3 dpdx = dFdx(VERTEX), dpdy = dFdy(VERTEX);
	float dhx = dFdx(hgt), dhy = dFdy(hgt);
	vec3 r1 = cross(dpdy, NORMAL), r2 = cross(NORMAL, dpdx);
	float det = dot(dpdx, r1);
	NORMAL = normalize(abs(det) * NORMAL - sign(det) * (dhx * r1 + dhy * r2) * 0.004);
	// soft cavity shading in the dips
	col *= 0.9 + hgt * 0.22;

	float fog = fog_at(wpos.xz / fog_world);
	ALBEDO = col * fog;
	ROUGHNESS = mix(0.95, 0.25, t.a);
	SPECULAR = mix(0.1, 0.5, t.a) * fog;
}

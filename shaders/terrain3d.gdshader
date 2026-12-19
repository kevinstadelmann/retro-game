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

	vec3 meadow = mix(vec3(0.24, 0.33, 0.14), vec3(0.34, 0.42, 0.18), n) * (0.86 + fine * 0.26);
	vec3 bare = mix(vec3(0.36, 0.32, 0.22), vec3(0.42, 0.38, 0.26), n) * (0.88 + fine * 0.22);
	bare = mix(bare, vec3(0.33, 0.34, 0.21), smoothstep(0.45, 0.75, fbm(tile * 0.6 + 3.0)) * 0.6);
	vec3 forest = mix(vec3(0.11, 0.14, 0.09), vec3(0.17, 0.19, 0.12), n) * (0.85 + fine * 0.3);
	vec3 rock = mix(vec3(0.30, 0.29, 0.27), vec3(0.41, 0.39, 0.36), fine);
	vec3 dirt = mix(vec3(0.31, 0.24, 0.16), vec3(0.40, 0.32, 0.22), fine);
	float ripple = fbm(tile * 1.2 + vec2(TIME * 0.2, TIME * 0.1)) * fbm(tile * 2.0 - vec2(TIME * 0.15, 0.0));
	vec3 water = mix(vec3(0.07, 0.11, 0.13), vec3(0.13, 0.19, 0.22), ripple * 1.6);

	float plain = clamp(1.0 - (t.r + t.g + t.b + t.a), 0.0, 1.0);
	float sum = max(t.r + t.g + t.b + t.a + plain, 0.001);
	vec3 col = (meadow * t.r + forest * t.g + rock * t.b + water * t.a + bare * plain) / sum;
	float shore = smoothstep(0.15, 0.5, t.a) * (1.0 - smoothstep(0.5, 0.85, t.a));
	col = mix(col, vec3(0.30, 0.27, 0.20), shore * 0.7);
	col = mix(col, dirt, trail * (1.0 - t.a));

	vec4 ov = texture(overlay_map, tile / map_tiles);
	col = mix(col, ov.rgb, ov.a * overlay_alpha);

	vec2 f = fract(tile);
	vec2 px = fwidth(tile);
	vec2 edge = min(f, 1.0 - f) / max(px, vec2(0.0001));
	float line = 1.0 - smoothstep(0.0, 1.2, min(edge.x, edge.y));
	col = mix(col, col * 0.45, line * grid_alpha);

	float fog = fog_at(wpos.xz / fog_world);
	ALBEDO = col * fog;
	ROUGHNESS = mix(0.95, 0.25, t.a);
	SPECULAR = mix(0.1, 0.5, t.a) * fog;
}

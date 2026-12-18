shader_type canvas_item;
// Paints the whole map: blended meadow, forest floor, rocky ground, dirt trails and animated water.
// terrain_map holds one-hot terrain types (R grass, G forest, B rock, A water), one texel per tile,
// sampled with linear filtering so the borders between types blend smoothly.

uniform sampler2D terrain_map : filter_linear;
uniform sampler2D trail_map : filter_linear;
uniform vec2 map_tiles = vec2(96.0, 96.0);
uniform float grid_alpha = 0.0;   // tile grid lines: 0 = hidden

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

void fragment() {
	vec2 tile = UV * map_tiles;                       // position in tiles
	// wobble the lookup a little so borders look organic instead of square
	vec2 wob = vec2(fbm(tile * 0.9), fbm(tile * 0.9 + 17.3)) - 0.5;
	vec4 t = texture(terrain_map, (tile + wob * 0.9) / map_tiles);
	float trail = smoothstep(0.25, 0.6, texture(trail_map, (tile + wob * 0.7) / map_tiles).r);

	float n = fbm(tile * 0.35);
	float fine = fbm(tile * 3.1);
	vec3 meadow = mix(vec3(0.30, 0.47, 0.22), vec3(0.44, 0.58, 0.26), n);
	meadow = mix(meadow, vec3(0.55, 0.60, 0.30), smoothstep(0.62, 0.8, fbm(tile * 0.18 + 5.0)) * 0.6);
	meadow *= 0.88 + fine * 0.24;
	vec3 forest = mix(vec3(0.13, 0.24, 0.13), vec3(0.20, 0.30, 0.15), n) * (0.85 + fine * 0.3);
	vec3 rock = mix(vec3(0.36, 0.35, 0.38), vec3(0.50, 0.48, 0.50), fine);
	vec3 dirt = mix(vec3(0.47, 0.36, 0.22), vec3(0.58, 0.46, 0.30), fine);

	// water: deep blue with drifting ripples and a pale shoreline
	float ripple = fbm(tile * 1.4 + vec2(TIME * 0.25, TIME * 0.12)) * fbm(tile * 2.2 - vec2(TIME * 0.18, 0.0));
	vec3 water = mix(vec3(0.10, 0.22, 0.38), vec3(0.17, 0.36, 0.55), ripple * 1.6);
	water += vec3(0.5, 0.6, 0.7) * smoothstep(0.42, 0.5, ripple) * 0.25;

	float sum = max(t.r + t.g + t.b + t.a, 0.001);
	t /= sum;
	vec3 col = meadow * t.r + forest * t.g + rock * t.b + water * t.a;
	// sandy shore where water meets land
	float shore = smoothstep(0.15, 0.5, t.a) * (1.0 - smoothstep(0.5, 0.85, t.a));
	col = mix(col, vec3(0.62, 0.56, 0.40), shore * 0.7);
	col = mix(col, dirt, trail * (1.0 - t.a));
	// tile grid, kept about one screen pixel wide at any zoom
	vec2 f = fract(tile);
	vec2 px = fwidth(tile);
	vec2 edge = min(f, 1.0 - f) / max(px, vec2(0.0001));
	float line = 1.0 - smoothstep(0.0, 1.2, min(edge.x, edge.y));
	col = mix(col, col * 0.45, line * grid_alpha);
	COLOR = vec4(col, 1.0);
}

shader_type spatial;
render_mode cull_disabled;
// Grass clumps scattered over the meadows (and a few dry ones on bare ground). Each blade is a
// thin tapered strip; COLOR.r is the height along the blade (0 root, 1 tip). Blades bend in a slow
// wind, shrink away under buildings (flatten_map), shade dark at the root and catch light at the tip.
// Lit with an upward normal, like the ground, so a clump reads as part of the field, not as cards.

uniform vec3 root_col : source_color = vec3(0.10, 0.15, 0.05);
uniform vec3 tip_a : source_color = vec3(0.42, 0.50, 0.18);
uniform vec3 tip_b : source_color = vec3(0.55, 0.52, 0.22);
uniform float wind = 1.0;
uniform float grow = 1.0;   // 0..1, shrinks the blades away as the camera zooms out
uniform sampler2D flatten_map : filter_nearest;
uniform vec2 map_tiles = vec2(224.0, 224.0);

global uniform sampler2D fog_vis_map : filter_linear;
global uniform sampler2D fog_seen_map : filter_linear;
global uniform vec2 fog_world;

varying vec3 wpos;
varying float hgt;
varying float var_c;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), u.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), u.x), u.y);
}

float fog_at(vec2 uv) {
	float vis = texture(fog_vis_map, uv).r;
	float seen = texture(fog_seen_map, uv).r;
	return mix(0.03, mix(0.4, 1.0, vis), seen);
}

void vertex() {
	vec3 inst = MODEL_MATRIX[3].xyz;
	hgt = COLOR.r;
	// gone under buildings and walls
	float flat_k = texture(flatten_map, inst.xz / map_tiles).r;
	VERTEX *= (1.0 - flat_k) * grow;
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// gusts roll across the field; the tip moves most
	float gust = noise(inst.xz * 0.15 + vec2(TIME * 0.35, TIME * 0.12));
	float sway = sin(TIME * 1.7 + inst.x * 0.9 + inst.z * 0.6) * 0.04 + (gust - 0.4) * 0.12;
	w.x += sway * hgt * hgt * wind;
	w.z += sway * 0.5 * hgt * hgt * wind;
	wpos = w;
	VERTEX = (inverse(MODEL_MATRIX) * vec4(w, 1.0)).xyz;
	NORMAL = (inverse(MODEL_MATRIX) * vec4(0.0, 1.0, 0.0, 0.0)).xyz;
	var_c = noise(inst.xz * 0.21) * 0.7 + hash(inst.xz) * 0.3;
}

void fragment() {
	vec3 tip = mix(tip_a, tip_b, var_c);
	vec3 col = mix(root_col, tip, smoothstep(0.0, 0.95, hgt));
	col *= 0.9 + 0.2 * hash(floor(wpos.xz * 9.0));
	float f = fog_at(wpos.xz / fog_world);
	ALBEDO = col * f;
	ROUGHNESS = 0.9;
	SPECULAR = 0.15 * f;
	BACKLIGHT = vec3(0.25, 0.3, 0.1) * hgt * f;
}

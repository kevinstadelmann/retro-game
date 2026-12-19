shader_type spatial;
// Milky veil over a building under construction: the part still to be built is a thick
// frosted white, the finished part a thin haze, with a bright line where the work is.
render_mode unshaded, blend_mix, depth_draw_never, cull_back, shadows_disabled;

uniform float cut = 0.0;          // model-space height built so far
uniform float t_off = 0.0;

varying float vy;
varying vec3 vn;

void vertex() {
	vy = VERTEX.y;
	vn = NORMAL;
}

void fragment() {
	float above = step(cut, vy);
	float fres = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), 2.0);
	float shimmer = 0.5 + 0.5 * sin(vy * 18.0 - TIME * 2.0 + t_off);
	float edge = 1.0 - smoothstep(0.0, 0.06, abs(vy - cut));
	ALBEDO = mix(vec3(0.86, 0.9, 0.96), vec3(1.0, 0.86, 0.55), edge);
	ALPHA = clamp(mix(0.15, 0.5 + 0.08 * shimmer, above) + fres * 0.25 + edge * 0.6, 0.0, 0.92);
}

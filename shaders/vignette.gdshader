shader_type canvas_item;
// Darkened, slightly warm screen edges for a cinematic frame.
uniform float strength = 0.75;
void fragment() {
	vec2 d = UV - 0.5;
	float v = smoothstep(0.28, 0.82, length(d * vec2(1.2, 1.0)));
	COLOR = vec4(0.04, 0.02, 0.05, v * strength);
}

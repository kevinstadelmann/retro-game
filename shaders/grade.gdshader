shader_type canvas_item;
// Full-screen colour grade for a grim, cinematic tone: desaturate, add contrast,
// cool the shadows, warm the highlights, and lay a fine film grain over everything.
uniform sampler2D screen_texture : hint_screen_texture, filter_linear;
uniform float saturation = 0.8;
uniform float contrast = 1.12;
uniform float grain = 0.025;

void fragment() {
	vec3 c = texture(screen_texture, SCREEN_UV).rgb;
	float l = dot(c, vec3(0.299, 0.587, 0.114));
	c = mix(vec3(l), c, saturation);
	c = (c - 0.5) * contrast + 0.5;
	c += vec3(-0.025, 0.0, 0.035) * (1.0 - l) + vec3(0.035, 0.018, -0.025) * l;  // split tone
	float n = fract(sin(dot(SCREEN_UV * vec2(12.9898, 78.233) + fract(TIME) * 7.0, vec2(1.0, 1.0))) * 43758.5453);
	c += (n - 0.5) * grain;
	COLOR = vec4(clamp(c, 0.0, 1.0), 1.0);
}

shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;
// Translucent preview of a building that is being placed.
uniform vec4 tint : source_color = vec4(0.5, 1.0, 0.5, 0.45);
void fragment() {
	ALBEDO = tint.rgb;
	ALPHA = tint.a;
}

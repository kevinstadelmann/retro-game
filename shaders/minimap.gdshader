shader_type canvas_item;
// Minimap: darkens unexplored and unwatched land using the world's fog textures.
// Pixels drawn with alpha just under 1 (camera frame, horde warning) skip the fog.
global uniform sampler2D fog_vis_map : filter_linear;
global uniform sampler2D fog_seen_map : filter_linear;
void fragment() {
	vec4 c = texture(TEXTURE, UV);
	if (c.a > 0.995) {
		float vis = texture(fog_vis_map, UV).r;
		float seen = texture(fog_seen_map, UV).r;
		c.rgb *= mix(0.08, mix(0.45, 1.0, vis), seen);
	}
	COLOR = vec4(c.rgb, 1.0);
}

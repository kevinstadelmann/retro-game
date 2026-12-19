shader_type spatial;
// Material for the modeled buildings and Gloam (art/models/*.glb): the colour, baked ambient occlusion and
// surface normals come from textures painted in Blender. Reads the fog of war like lowpoly.

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D rough_tex : hint_default_white, filter_linear_mipmap, repeat_disable;
uniform bool has_rough = false;
uniform vec4 albedo : source_color = vec4(1.0);
uniform float roughness = 0.82;
uniform float normal_depth = 1.0;
uniform float flash = 0.0;
uniform float lift = 0.0;             // faint self-light so dark creatures read at dusk

global uniform sampler2D fog_vis_map : filter_linear;
global uniform sampler2D fog_seen_map : filter_linear;
global uniform vec2 fog_world;

varying vec3 wpos;

#include "res://shaders/rig.gdshaderinc"

void vertex() {
	rig(VERTEX, NORMAL, UV2, INSTANCE_CUSTOM);
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float vis = texture(fog_vis_map, wpos.xz / fog_world).r;
	float seen = texture(fog_seen_map, wpos.xz / fog_world).r;
	float f = mix(0.03, mix(0.4, 1.0, vis), seen);
	vec3 c = texture(albedo_tex, UV).rgb * albedo.rgb;
	// a touch of contact shading on top of the baked occlusion
	c *= mix(0.8, 1.0, smoothstep(0.0, 0.3, wpos.y));
	c = mix(c, vec3(1.0), flash);
	ALBEDO = c * f;
	NORMAL_MAP = texture(normal_tex, UV).rgb;
	NORMAL_MAP_DEPTH = normal_depth;
	float r = has_rough ? clamp(texture(rough_tex, UV).g, 0.2, 1.0) : roughness;
	ROUGHNESS = r;
	SPECULAR = mix(0.7, 0.25, smoothstep(0.25, 0.8, r)) * f;
	EMISSION = c * lift * f;
	RIM = 0.2 + lift * 3.0;
	RIM_TINT = 0.4;
}

shader_type spatial;
// Flat-coloured low-poly material for every model, tree and rock.
// Reads the fog of war from a global texture, so unexplored land goes black and
// explored-but-unwatched land goes dim, with no work on the CPU.

uniform vec4 albedo : source_color = vec4(1.0);
uniform float roughness = 0.85;
uniform vec4 emission : source_color = vec4(0.0, 0.0, 0.0, 1.0);
uniform float emission_energy = 0.0;
uniform float flash = 0.0;            // hit flash on units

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

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float f = fog_at(wpos.xz / fog_world);
	vec3 c = mix(albedo.rgb, vec3(1.0), flash);
	ALBEDO = c * f;
	ROUGHNESS = roughness;
	SPECULAR = 0.3 * f;
	EMISSION = emission.rgb * emission_energy * f;
}

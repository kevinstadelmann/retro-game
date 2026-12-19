shader_type spatial;
// Material for every model, tree and rock. Flat colours get a subtle procedural surface by kind
// (wood grain, stone speckle, brushed metal, cloth weave, mottled leaves, straw), a matching bump,
// contact shading near the ground and a soft rim. Reads the fog of war from global textures, so
// unexplored land goes black and explored-but-unwatched land goes dim, with no work on the CPU.

uniform vec4 albedo : source_color = vec4(1.0);
uniform float roughness = 0.85;
uniform vec4 emission : source_color = vec4(0.0, 0.0, 0.0, 1.0);
uniform float emission_energy = 0.0;
uniform float flash = 0.0;            // hit flash on units
uniform int kind = 0;                 // 0 plain, 1 wood, 2 stone, 3 metal, 4 cloth, 5 leaves, 6 straw, 7 flesh
uniform float detail = 1.0;           // strength of the surface detail
uniform float scale = 1.0;            // detail size (world units per pattern)

global uniform sampler2D fog_vis_map : filter_linear;
global uniform sampler2D fog_seen_map : filter_linear;
global uniform vec2 fog_world;

varying vec3 wpos;
varying vec3 lpos;
varying vec3 lnorm;

float fog_at(vec2 uv) {
	float vis = texture(fog_vis_map, uv).r;
	float seen = texture(fog_seen_map, uv).r;
	return mix(0.03, mix(0.4, 1.0, vis), seen);
}

float hash3(vec3 p) { return fract(sin(dot(p, vec3(127.1, 311.7, 74.7))) * 43758.5453); }
float vnoise(vec3 p) {
	vec3 i = floor(p), f = fract(p);
	vec3 u = f * f * (3.0 - 2.0 * f);
	float a = mix(mix(hash3(i), hash3(i + vec3(1, 0, 0)), u.x), mix(hash3(i + vec3(0, 1, 0)), hash3(i + vec3(1, 1, 0)), u.x), u.y);
	float b = mix(mix(hash3(i + vec3(0, 0, 1)), hash3(i + vec3(1, 0, 1)), u.x), mix(hash3(i + vec3(0, 1, 1)), hash3(i + vec3(1, 1, 1)), u.x), u.y);
	return mix(a, b, u.z);
}
float fbm3(vec3 p) {
	float v = 0.0, a = 0.5;
	for (int i = 0; i < 3; i++) { v += a * vnoise(p); p *= 2.1; a *= 0.5; }
	return v;
}

// Walk cycle: limbs (UV2.x = limb code) swing about their hip or shoulder. The MultiMesh passes
// each unit's stride phase in INSTANCE_CUSTOM.x and swing strength (radians) in .y.
vec3 swing(vec3 v, float a, float py, float pz) {
	v.y -= py;
	v.z -= pz;
	float c = cos(a), s = sin(a);
	v = vec3(v.x, v.y * c - v.z * s, v.y * s + v.z * c);
	v.y += py;
	v.z += pz;
	return v;
}

void vertex() {
	if (UV2.x > 0.5) {
		float code = floor(UV2.x / 4.0);
		float pz = mod(UV2.x, 4.0) - 1.0;
		float side = (code == 1.0 || code == 4.0) ? 1.0 : -1.0;   // left leg moves with the right arm
		float arm = code > 2.5 ? 0.5 : 1.0;
		// fighting: INSTANCE_CUSTOM.z is the strike (0..1), .w the style plus how engaged (fraction)
		float style = floor(INSTANCE_CUSTOM.w);
		float aim = clamp(fract(INSTANCE_CUSTOM.w) / 0.98, 0.0, 1.0);
		float r = INSTANCE_CUSTOM.z;
		float a = sin(INSTANCE_CUSTOM.x) * INSTANCE_CUSTOM.y * side * arm * (code > 2.5 ? 1.0 - aim * 0.8 : 1.0);
		if (style == 1.0) {          // sword or hammer: right arm chops, shield comes up
			if (code == 4.0) a += -0.5 * aim - 2.2 * r;
			if (code == 3.0) a += -0.6 * aim;
		} else if (style == 2.0) {   // bow: bow arm out, string hand draws back
			if (code == 3.0) a += -1.35 * aim;
			if (code == 4.0) a += -1.35 * aim * (1.0 - 0.55 * r);
		} else if (style == 3.0) {   // staff: thrust it up at the cast
			if (code == 4.0) a += -0.4 * aim - 1.7 * r;
		} else if (style == 4.0) {   // Gloam: both claws rake
			if (code == 3.0) a += -0.5 * aim - 1.3 * r;
			if (code == 4.0) a += -0.5 * aim - 1.3 * (1.0 - r) * aim;
		}
		float py = UV2.y;
		VERTEX = swing(VERTEX, a, py, pz);
		NORMAL = swing(NORMAL, a, 0.0, 0.0);
	}
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// pattern space: the model's own space, shifted per instance so copies don't look stamped
	vec3 inst = MODEL_MATRIX[3].xyz;
	lpos = VERTEX + vec3(fract(inst.x * 0.37) * 17.0, 0.0, fract(inst.z * 0.53) * 13.0);
	lnorm = NORMAL;
}

void fragment() {
	float f = fog_at(wpos.xz / fog_world);
	vec3 p = lpos * (8.0 / scale);
	float h = 0.0;          // height for the bump
	float shade = 1.0;      // albedo multiplier
	float rough = roughness;
	float spec = 0.3;
	vec3 tint = vec3(1.0);
	if (kind == 1) {        // wood: long grain along the longest axis, darker knots
		vec3 an = abs(lnorm);
		vec3 q = an.y > 0.7 ? p.xzy : p;
		float g = vnoise(vec3(q.x * 0.6, q.y * 7.0, q.z * 0.6)) * 0.6 + vnoise(q * vec3(0.3, 2.0, 0.3)) * 0.4;
		h = g;
		shade = 0.82 + g * 0.3;
	} else if (kind == 2) { // stone: speckles, darker cracks and lichen-ish blotches
		float s = fbm3(p * 1.4);
		float crack = smoothstep(0.03, 0.0, abs(vnoise(p * 0.7) - 0.5) - 0.0);
		h = s - crack * 0.4;
		shade = 0.8 + s * 0.35 - crack * 0.25;
	} else if (kind == 3) { // metal: fine brushed streaks, shinier
		float b = vnoise(vec3(p.x * 0.5, p.y * 14.0, p.z * 0.5));
		h = b * 0.3;
		shade = 0.92 + b * 0.14;
		rough = min(roughness, 0.38);
		spec = 0.65;
	} else if (kind == 4) { // cloth: weave and soft folds
		float w = sin(p.x * 9.0) * sin(p.y * 9.0) * 0.5 + 0.5;
		float fold = vnoise(p * 0.5);
		h = w * 0.25 + fold * 0.6;
		shade = 0.86 + fold * 0.22 + w * 0.05;
		rough = max(roughness, 0.9);
		spec = 0.15;
	} else if (kind == 5) { // leaves: mottled clumps, sunlit tops warmer
		float m = fbm3(p * 0.9);
		h = m;
		shade = 0.72 + m * 0.5;
		tint = mix(vec3(0.92, 0.98, 0.9), vec3(1.12, 1.06, 0.82), clamp(lnorm.y * 0.5 + 0.5, 0.0, 1.0) * m);
		spec = 0.12;
	} else if (kind == 6) { // straw / thatch: streaks downhill
		float s = vnoise(vec3(p.x * 6.0, p.y * 0.8, p.z * 6.0));
		h = s;
		shade = 0.8 + s * 0.35;
		spec = 0.1;
	} else if (kind == 7) { // flesh / fungus: blotchy, slightly wet
		float m = fbm3(p * 1.1);
		h = m * 0.7;
		shade = 0.75 + m * 0.4;
		rough = 0.55;
		spec = 0.45;
	} else {
		float m = vnoise(p * 1.3);
		h = m * 0.4;
		shade = 0.94 + m * 0.1;
	}
	shade = mix(1.0, shade, detail);
	// bump from the detail height (screen-space derivatives: no tangents needed)
	vec3 dpdx = dFdx(VERTEX), dpdy = dFdy(VERTEX);
	float dhx = dFdx(h), dhy = dFdy(h);
	vec3 r1 = cross(dpdy, NORMAL), r2 = cross(NORMAL, dpdx);
	float det = dot(dpdx, r1);
	vec3 grad = sign(det) * (dhx * r1 + dhy * r2);
	NORMAL = normalize(abs(det) * NORMAL - grad * 0.0025 * detail * (kind == 0 ? 0.5 : 1.0));
	// contact shading: things darken where they meet the ground
	float ao = mix(0.62, 1.0, smoothstep(0.0, 0.45, wpos.y));
	vec3 c = albedo.rgb * shade * tint * ao;
	c = mix(c, vec3(1.0), flash);
	ALBEDO = c * f;
	ROUGHNESS = rough;
	SPECULAR = spec * f;
	RIM = 0.25;
	RIM_TINT = 0.4;
	EMISSION = emission.rgb * emission_energy * f;
}

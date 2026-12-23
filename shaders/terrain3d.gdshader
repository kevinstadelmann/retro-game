shader_type spatial;
// The whole map floor: fertile meadow, bare ground, forest floor, rock, water and dirt trails.
// terrain_map holds one-hot types (R meadow, G forest, B rock, A water); bare ground is whatever is left.
// overlay_map tints tiles while placing buildings (warm zone, footprint, harvested tiles).

uniform sampler2D terrain_map : filter_linear;
uniform sampler2D trail_map : filter_linear;
uniform sampler2D overlay_map : filter_nearest;
uniform vec2 map_tiles = vec2(224.0, 224.0);
uniform float grid_alpha = 0.0;
uniform float overlay_alpha = 0.0;
// the world's palette (set per world by world3d.gd)
uniform vec3 meadow_a : source_color = vec3(0.24, 0.33, 0.14);
uniform vec3 meadow_b : source_color = vec3(0.34, 0.42, 0.18);
uniform vec3 bare_a : source_color = vec3(0.36, 0.32, 0.22);
uniform vec3 bare_b : source_color = vec3(0.42, 0.38, 0.26);
uniform vec3 bare_c : source_color = vec3(0.33, 0.34, 0.21);
uniform vec3 forest_a : source_color = vec3(0.11, 0.14, 0.09);
uniform vec3 forest_b : source_color = vec3(0.17, 0.19, 0.12);
uniform vec3 rock_a : source_color = vec3(0.30, 0.29, 0.27);
uniform vec3 rock_b : source_color = vec3(0.41, 0.39, 0.36);
uniform vec3 dirt_a : source_color = vec3(0.31, 0.24, 0.16);
uniform vec3 dirt_b : source_color = vec3(0.40, 0.32, 0.22);
uniform vec3 water_a : source_color = vec3(0.07, 0.11, 0.13);
uniform vec3 water_b : source_color = vec3(0.13, 0.19, 0.22);
uniform vec3 shore_c : source_color = vec3(0.30, 0.27, 0.20);
// richer ground: ragged meadow edges, large colour drifts, soil cracks, leaf litter
uniform int style = 0;
uniform vec3 lush_c : source_color = vec3(0.16, 0.30, 0.14);
uniform vec3 dry_c : source_color = vec3(0.48, 0.44, 0.22);
uniform vec3 litter_c : source_color = vec3(0.36, 0.22, 0.10);
uniform float detail_k = 1.0;
uniform float grass_k = 1.0;   // how much the grass meshes are shown; the ground stands in for them when they're gone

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

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), u.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), u.x), u.y);
}
// distance to the nearest cell edge of a jittered grid: soil cracks and paving-like stones
vec2 cells(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	float d1 = 8.0, d2 = 8.0;
	for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) {
		vec2 g = vec2(float(x), float(y));
		vec2 o = vec2(hash(i + g), hash(i + g + 19.7));
		float d = length(g + o - f);
		if (d < d1) { d2 = d1; d1 = d; } else if (d < d2) { d2 = d; }
	}
	return vec2(d1, d2 - d1);
}
float fbm(vec2 p) {
	float v = 0.0, a = 0.5;
	for (int i = 0; i < 4; i++) { v += a * noise(p); p *= 2.03; a *= 0.5; }
	return v;
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 tile = wpos.xz;    // one world unit per tile
	vec2 wob = vec2(fbm(tile * 0.9), fbm(tile * 0.9 + 17.3)) - 0.5;
	vec4 t = texture(terrain_map, (tile + wob * 0.8) / map_tiles);
	float trail = smoothstep(0.25, 0.6, texture(trail_map, (tile + wob * 0.7) / map_tiles).r);
	// ley lines (G): a thin bright core in a soft violet haze, with a slow pulse running along it
	float ley_f = texture(trail_map, (tile + wob * 0.35) / map_tiles).g;
	float ley_halo = smoothstep(0.1, 0.8, ley_f);
	// cracks of light: ridges of the noise, only where the vein runs
	float ley_r = abs(fbm(tile * 1.5 + 41.0) - 0.5) + abs(fbm(tile * 0.8 + 7.0) - 0.5) * 0.35;
	float ley_core = ley_halo * (1.0 - smoothstep(0.015, 0.075, ley_r));
	float n = fbm(tile * 0.35);
	float fine = fbm(tile * 3.1);

	// micro detail: grass blades in meadows, grit and small stones in soil
	vec2 rt = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * tile;
	float blades = noise(rt * 9.0) * 0.6 + noise(rt * 17.0 + 5.0) * 0.4;
	// fine detail fades out once it gets smaller than a pixel or two, so it never sparkles
	float pxs = length(fwidth(tile));
	float fine_fade = 1.0 - smoothstep(0.03, 0.09, pxs);
	float grit = mix(0.5, noise(tile * 14.0), fine_fade);
	float stones = smoothstep(0.8, 0.9, noise(tile * 7.0 + 31.0)) * (1.0 - smoothstep(0.05, 0.14, pxs));
	vec3 meadow = mix(meadow_a, meadow_b, n) * (0.88 + fine * 0.22 + (blades - 0.5) * 0.14);
	meadow = mix(meadow, meadow * vec3(1.15, 1.1, 0.75), smoothstep(0.55, 0.8, fbm(tile * 0.25 + 9.0)) * 0.5);   // sun-dried patches
	vec3 bare = mix(bare_a, bare_b, n) * (0.84 + fine * 0.22 + grit * 0.12);
	bare = mix(bare, bare * vec3(0.86, 0.85, 0.84), stones * 0.4);   // small embedded stones, a touch darker than the soil
	bare = mix(bare, bare_c, smoothstep(0.45, 0.75, fbm(tile * 0.6 + 3.0)) * 0.6);
	vec3 forest = mix(forest_a, forest_b, n) * (0.85 + fine * 0.3);
	vec3 rock = mix(rock_a, rock_b, fine) * (0.85 + grit * 0.25);
	vec3 dirt = mix(dirt_a, dirt_b, fine) * (0.85 + grit * 0.2);
	// wheel ruts and footprints along trails
	dirt *= 1.0 - smoothstep(0.6, 0.9, noise(vec2(tile.x * 3.0, tile.y * 3.0) + fine)) * 0.15;
	// water work only where there is water near (most of the map has none)
	bool wet_px = t.a > 0.01;
	float ripple = 0.0;
	vec3 water = water_a;
	if (wet_px) {
		ripple = fbm(tile * 1.2 + vec2(TIME * 0.2, TIME * 0.1)) * fbm(tile * 2.0 - vec2(TIME * 0.15, 0.0));
		// deeper water (further from any shore) is darker; sun glints sparkle on the ripples
		float depth = smoothstep(0.75, 1.0, t.a);
		water = mix(water_a, water_b, ripple * 1.6) * mix(1.15, 0.7, depth);
		if (style == 0) {
			float glint = smoothstep(0.62, 0.7, fbm(tile * 4.0 + vec2(TIME * 0.35, -TIME * 0.25)));
			water += vec3(0.5, 0.48, 0.4) * glint * 0.18;
		}
	}

	if (style > 0) {
		// big slow colour drifts across the land: lusher hollows, sun-dried rises
		float m1 = fbm(tile * 0.045 + 3.0), m2 = fbm(tile * 0.11 + 40.0);
		float lush = smoothstep(0.42, 0.7, m1), dry = smoothstep(0.5, 0.75, m2) * (1.0 - lush);
		// brush-like strokes running one way, and darker clumps, so the meadow reads as grass
		float stroke = 0.5;
		if (fine_fade > 0.01) stroke = noise(vec2(rt.x * 3.0, rt.y * 13.0)) * 0.55 + noise(vec2(rt.x * 7.0, rt.y * 31.0) + 3.0) * 0.45;
		float clump = smoothstep(0.5, 0.78, noise(tile * 1.9 + 11.0));
		vec3 g = mix(meadow_a, meadow_b, n);
		g = mix(g, lush_c, lush * 0.55);
		g = mix(g, dry_c, dry * 0.45);
		g *= 0.86 + mix(0.5, stroke, fine_fade) * 0.26;
		g *= 1.0 - clump * 0.16;
		g = mix(g, g * vec3(1.2, 1.18, 0.9), smoothstep(0.72, 0.9, noise(tile * 5.0 + 2.0)) * 0.3 * fine_fade);
		// the soil between the blades: darker than the blade tips, so the field has depth
		meadow = g * mix(0.86, 0.72, grass_k);
		// soil: dry cracks, a few lighter pebbles, damp darker patches, sparse grass creeping in
		// cracks and pebbles are the costliest detail: only close up, and only on open soil
		float crack = 0.0, pebble = 0.0;
		if (fine_fade > 0.01 && t.r + t.g + t.b + t.a < 0.98) {
			float crack_mask = smoothstep(0.6, 0.8, fbm(tile * 0.25 + 21.0));
			if (crack_mask > 0.0) {
				vec2 cr = cells(tile * 1.1 + vec2(fbm(tile * 2.2), fbm(tile * 2.2 + 9.0)) * 1.4);
				crack = (1.0 - smoothstep(0.0, 0.025, cr.y)) * crack_mask * fine_fade * (0.5 + 0.5 * noise(tile * 3.0));
			}
			vec2 pb = cells(tile * 5.5 + 7.0);
			pebble = (1.0 - smoothstep(0.12, 0.2, pb.x)) * step(0.72, hash(floor(tile * 5.5 + 7.0))) * fine_fade;
		}
		vec3 b = mix(bare_a, bare_b, n) * (0.84 + fine * 0.22 + grit * 0.14);
		b = mix(b, bare_c, smoothstep(0.45, 0.75, fbm(tile * 0.6 + 3.0)) * 0.6);
		b = mix(b, meadow_a * 0.95, smoothstep(0.55, 0.85, fbm(tile * 0.7 + 50.0)) * 0.45);
		b *= 1.0 - smoothstep(0.55, 0.8, fbm(tile * 0.5 + 60.0)) * 0.12;
		b *= 1.0 - crack * 0.22;
		b = mix(b, b * 1.35 + 0.03, pebble * 0.6);
		bare = b;
		// forest floor: needles and leaf litter
		float lit = smoothstep(0.6, 0.8, noise(tile * 6.0 + 4.0)) * fine_fade;
		forest = mix(forest, litter_c, lit * 0.45);
		// ragged meadow edges: grass gives way to soil in tongues and holes, not a soft blob
		float edge_n = (fbm(tile * 1.3 + 5.0) - 0.5) * 1.1 + (noise(tile * 4.0) - 0.5) * 0.25;
		float r_m = smoothstep(0.38, 0.62, t.r + edge_n * (1.0 - t.r * 0.35));
		// water: a wavier shoreline, a shallow rim where the bed shows through, deep teal further out
		float raw_a = t.a;
		if (wet_px) {
		t.a = smoothstep(0.32, 0.62, t.a + (fbm(tile * 1.5 + 80.0) - 0.5) * 0.4);
		float shallow = 1.0 - smoothstep(0.55, 0.95, raw_a);
		vec3 bed = mix(bare_a, shore_c, 0.5) * 0.55;
		water = mix(water_a, water_b, 0.4 + ripple * 0.4) * mix(1.15, 0.8, smoothstep(0.8, 1.0, raw_a));
		// the sky in the water: brighter toward the screen's top, where we look across it
		float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.0);
		water += vec3(0.09, 0.13, 0.17) * (0.35 + fres * 1.5);
		water = mix(water, bed, shallow * 0.55);
		float caust = smoothstep(0.55, 0.75, fbm(tile * 3.0 + vec2(TIME * 0.2, TIME * 0.27))) * shallow;
		water += vec3(0.07, 0.08, 0.06) * caust;
		float glint2 = smoothstep(0.7, 0.76, fbm(tile * 9.0 + vec2(TIME * 0.5, -TIME * 0.3))) * fine_fade;
		water += vec3(0.45, 0.45, 0.38) * glint2 * 0.15;
		}
		t.r = r_m * (1.0 - t.g - t.b - t.a);
		// litter spills out of the woods onto the ground around them
		if (lit > 0.0) {
			float near_wood = smoothstep(0.02, 0.4, texture(terrain_map, tile / map_tiles).g + (fbm(tile * 2.0) - 0.5) * 0.3);
			meadow = mix(meadow, litter_c * 1.1, near_wood * lit * 0.5);
			bare = mix(bare, litter_c, near_wood * lit * 0.5);
		}
	}
	float plain = clamp(1.0 - (t.r + t.g + t.b + t.a), 0.0, 1.0);
	float sum = max(t.r + t.g + t.b + t.a + plain, 0.001);
	vec3 col = (meadow * t.r + forest * t.g + rock * t.b + water * t.a + bare * plain) / sum;
	float shore = smoothstep(0.15, 0.5, t.a) * (1.0 - smoothstep(0.5, 0.85, t.a));
	if (style > 0) {
		// wet, darker ground right at the water's edge instead of a pale band
		float wet = smoothstep(0.0, 0.3, t.a) * (1.0 - smoothstep(0.35, 0.6, t.a));
		col = mix(col, col * 0.55 + shore_c * 0.1, wet * 0.8);
		shore = 0.0;
	}
	col = mix(col, shore_c, shore * 0.7);
	// a thin, slowly breathing line of foam where land meets water
	float foam_band = smoothstep(0.42, 0.55, t.a) * (1.0 - smoothstep(0.6, 0.72, t.a));
	float foam = foam_band <= 0.0 ? 0.0 : foam_band * smoothstep(0.35, 0.65, fbm(tile * 2.5 + vec2(TIME * 0.3, TIME * 0.12)) + 0.15 * sin(TIME * 1.3 + tile.x * 0.7));
	col = mix(col, vec3(0.72, 0.74, 0.7), foam * (style > 0 ? 0.22 : 0.45));
	// soft shade under the forest canopy edge
	col *= 1.0 - smoothstep(0.1, 0.6, t.g) * 0.12;
	if (style > 0) {
		// trodden trails: two worn ruts, scattered gravel, puddle-dark patches
		vec2 pb2 = cells(tile * 6.0 + 3.0);
		float grav = (1.0 - smoothstep(0.1, 0.18, pb2.x)) * step(0.6, hash(floor(tile * 6.0 + 3.0))) * fine_fade;
		dirt = mix(dirt, dirt * 1.3 + 0.02, grav * 0.5);
		dirt *= 1.0 - smoothstep(0.6, 0.85, fbm(tile * 0.8 + 70.0)) * 0.18;
		trail = smoothstep(0.0, 1.0, trail + (fbm(tile * 2.0 + 30.0) - 0.5) * 0.6 * trail * (1.0 - trail) * 4.0);
	}
	col = mix(col, dirt, trail * (1.0 - t.a));

	vec4 ov = texture(overlay_map, tile / map_tiles);
	col = mix(col, ov.rgb, ov.a * overlay_alpha);

	vec2 f = fract(tile);
	vec2 px = fwidth(tile);
	vec2 edge = min(f, 1.0 - f) / max(px, vec2(0.0001));
	float line = 1.0 - smoothstep(0.0, 1.2, min(edge.x, edge.y));
	col = mix(col, col * 0.45, line * grid_alpha);

	// relief: a bump from the same noise, stronger on rough ground, none on water
	float hgt = fbm(tile * 1.7) * 0.6 + fine * 0.25 + stones * plain * 0.08;
	hgt *= (1.0 - t.a);
	vec3 dpdx = dFdx(VERTEX), dpdy = dFdy(VERTEX);
	float dhx = dFdx(hgt), dhy = dFdy(hgt);
	vec3 r1 = cross(dpdy, NORMAL), r2 = cross(NORMAL, dpdx);
	float det = dot(dpdx, r1);
	NORMAL = normalize(abs(det) * NORMAL - sign(det) * (dhx * r1 + dhy * r2) * 0.004);
	// soft cavity shading in the dips
	col *= 0.9 + hgt * 0.22;

	float fog = fog_at(wpos.xz / fog_world);
	col = mix(col, col * vec3(0.62, 0.52, 0.9), ley_halo * 0.65);
	ALBEDO = col * fog;
	float pulse = 0.65 + 0.35 * sin(TIME * 1.8 - (tile.x + tile.y) * 0.45);
	float sparks = smoothstep(0.6, 0.75, fbm(tile * 5.0 + vec2(TIME * 0.4, -TIME * 0.3)));
	EMISSION = vec3(0.50, 0.28, 1.0) * (ley_core * (0.85 * pulse + sparks * 0.4) + ley_halo * 0.07 * pulse) * fog * fog;
	ROUGHNESS = mix(0.95, 0.25, t.a);
	SPECULAR = mix(0.1, 0.5, t.a) * fog;
}

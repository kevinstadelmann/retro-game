// Shared walk / attack rig for the unit shaders (lowpoly and lowpoly_tex).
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

void rig(inout vec3 v, inout vec3 n, vec2 uv2, vec4 ic) {
	if (uv2.x > 0.5) {
		float code = floor(uv2.x / 4.0);
		float pz = mod(uv2.x, 4.0) - 1.0;
		float side = (code == 1.0 || code == 4.0) ? 1.0 : -1.0;   // left leg moves with the right arm
		float arm = code > 2.5 ? 0.5 : 1.0;
		// fighting: ic.z is the strike (0..1), .w the style plus how engaged (fraction)
		float style = floor(ic.w);
		float aim = clamp(fract(ic.w) / 0.98, 0.0, 1.0);
		float r = ic.z;
		float a = sin(ic.x) * ic.y * side * arm * (code > 2.5 ? 1.0 - aim * 0.8 : 1.0);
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
		float py = uv2.y;
		v = swing(v, a, py, pz);
		n = swing(n, a, 0.0, 0.0);
	}
}

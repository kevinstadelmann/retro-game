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

// Turn about the vertical axis through the limb's own line (x of the vertex, z = pz): limbs are
// thin, so each vertex's x stands in for the shoulder's.
vec3 yaw_about(vec3 v, float a, float pz) {
	float dz = v.z - pz;
	return vec3(v.x + dz * sin(a), v.y, pz + dz * cos(a));
}

vec3 yaw_n(vec3 n, float a) {
	return vec3(n.x * cos(a) + n.z * sin(a), n.y, -n.x * sin(a) + n.z * cos(a));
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
		float variant = floor(ic.z / 2.0);   // melee: 0 overhead chop, 1 sideways slash
		float r = ic.z - 2.0 * variant;
		float a = sin(ic.x) * ic.y * side * arm * (code > 2.5 ? 1.0 - aim * 0.8 : 1.0);
		float yw = 0.0;
		if (style == 1.0) {          // sword or hammer: the arm rises high, then cuts down and across
			if (code == 4.0) {
				if (variant < 0.5) { a += -0.6 * aim - 2.5 * r; yw = -0.5 * (1.0 - r) * aim; }
				else { a += -1.3 * aim - 0.3 * r; yw = (-0.9 + 2.0 * r) * aim; }   // out wide, then across
			}
			if (code == 3.0) { a += -0.45 * aim; yw = 0.3 * aim; }   // shield up and in front, still upright
		} else if (style == 2.0) {   // bow, body side-on: bow arm straight at the target,
			// string hand draws back towards the shoulder and flies back on the loose
			if (code == 3.0) { a += -1.52 * aim; yw = -1.2 * aim; }
			// string hand: starts at the bow, draws back past the shoulder, away from the target
			if (code == 4.0) { a += -1.5 * aim; yw = (-1.25 + 1.2 * min(r, 1.25)) * aim; }
		} else if (style == 3.0) {   // staff: thrust it up at the cast
			if (code == 4.0) a += -0.4 * aim - 1.7 * r;
		} else if (style == 4.0) {   // Gloam: both claws rake
			if (code == 3.0) a += -0.5 * aim - 1.3 * r;
			if (code == 4.0) a += -0.5 * aim - 1.3 * (1.0 - r) * aim;
		} else if (style == 5.0) {   // crossbow: shouldered with both hands, dips to be spanned
			float dip5 = (r - 0.5) * 2.0;
			if (code == 4.0) { a += (-1.5 - 0.7 * dip5) * aim; yw = -0.12 * aim; }
			if (code == 3.0) { a += (-1.3 - 0.7 * dip5) * aim; yw = 0.75 * aim; }
		}
		float py = uv2.y;
		v = swing(v, a, py, pz);
		n = swing(n, a, 0.0, 0.0);
		if (yw != 0.0) {
			v = yaw_about(v, yw, pz);
			n = yaw_n(n, yw);
		}
	}
}

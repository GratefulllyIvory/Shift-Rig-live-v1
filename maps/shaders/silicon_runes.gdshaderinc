// Shared techno and celtic glyph strokes for the Silicon deck.
// Coordinates are glyph space, about -1 to 1.

float rune_hash(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float rune_hash1(float n) {
	return fract(sin(n * 127.1) * 43758.5453);
}

vec2 rune_rot(vec2 p, float a) {
	float c = cos(a);
	float s = sin(a);
	return vec2(c * p.x - s * p.y, s * p.x + c * p.y);
}

float rune_spiral(vec2 p) {
	float r = length(p);
	float phase = atan(p.y, p.x) * 0.15915494 - r * 1.25;
	float w = 0.05 / max(r, 0.2);
	float arm_a = abs(fract(phase) - 0.5);
	float arm_b = abs(fract(phase + 0.5) - 0.5);
	float arms = max(
		1.0 - smoothstep(w, w + 0.028, arm_a),
		(1.0 - smoothstep(w * 0.72, w * 0.72 + 0.022, arm_b)) * 0.9
	);
	float disk = 1.0 - smoothstep(0.88, 1.02, r);
	float hole = smoothstep(0.045, 0.11, r);
	float core = 1.0 - smoothstep(0.05, 0.1, r);
	return clamp(max(arms * disk * hole, core), 0.0, 1.0);
}

float rune_triskele(vec2 p) {
	float acc = 0.0;
	for (int i = 0; i < 3; i++) {
		float ang = float(i) * TAU / 3.0;
		vec2 center = vec2(cos(ang), sin(ang)) * 0.33;
		vec2 q = rune_rot(p - center, -ang);
		acc = max(acc, rune_spiral(q / 0.4));
	}
	float ring = abs(length(p) - 0.33);
	float hoop = (1.0 - smoothstep(0.038, 0.064, ring)) * (1.0 - smoothstep(0.95, 1.08, length(p)));
	return clamp(max(acc, hoop), 0.0, 1.0);
}

float rune_knot(vec2 p) {
	float a = abs(length(p - vec2(0.22, 0.12)) - 0.46);
	float b = abs(length(p - vec2(-0.26, 0.12)) - 0.46);
	float c = abs(length(p - vec2(-0.02, -0.26)) - 0.46);
	float rings = 1.0 - smoothstep(0.05, 0.082, min(a, min(b, c)));
	float n0 = 1.0 - smoothstep(0.055, 0.095, length(p - vec2(0.0, 0.3)));
	float n1 = 1.0 - smoothstep(0.05, 0.09, length(p - vec2(0.32, -0.16)));
	float n2 = 1.0 - smoothstep(0.05, 0.09, length(p - vec2(-0.32, -0.16)));
	return clamp(max(rings, max(n0, max(n1, n2))), 0.0, 1.0);
}

float rune_tick(vec2 p, float y, float side, float slant) {
	float along = p.y - y - p.x * slant * side;
	float line = 1.0 - smoothstep(0.042, 0.07, abs(along));
	float on_side = step(0.02, p.x * side);
	float reach = 1.0 - smoothstep(0.12, 0.62, abs(p.x));
	float band = 1.0 - smoothstep(0.1, 0.18, abs(p.y - y));
	float node = 1.0 - smoothstep(0.055, 0.095, length(p - vec2(side * 0.52, y)));
	return max(line * on_side * reach * band, node);
}

float rune_ogham(vec2 p) {
	float stem = 1.0 - smoothstep(0.048, 0.078, abs(p.x));
	stem *= 1.0 - smoothstep(0.76, 0.9, abs(p.y));
	float ticks = 0.0;
	ticks = max(ticks, rune_tick(p, -0.58, 1.0, 0.2));
	ticks = max(ticks, rune_tick(p, -0.28, -1.0, -0.35));
	ticks = max(ticks, rune_tick(p, 0.02, 1.0, 0.0));
	ticks = max(ticks, rune_tick(p, 0.32, -1.0, 0.42));
	ticks = max(ticks, rune_tick(p, 0.58, 1.0, -0.18));
	float cap_a = 1.0 - smoothstep(0.07, 0.11, length(p - vec2(0.0, 0.72)));
	float cap_b = 1.0 - smoothstep(0.07, 0.11, length(p - vec2(0.0, -0.72)));
	return clamp(max(max(stem, ticks), max(cap_a, cap_b)), 0.0, 1.0);
}

float rune_circuit(vec2 p) {
	float chev = abs(p.y + 0.05 - abs(p.x) * 0.85);
	float c0 = (1.0 - smoothstep(0.042, 0.072, chev)) * (1.0 - smoothstep(0.62, 0.78, abs(p.x)));
	float chev_b = abs(p.y - 0.38 - abs(p.x) * 0.45);
	float c1 = (1.0 - smoothstep(0.036, 0.062, chev_b)) * (1.0 - smoothstep(0.42, 0.56, abs(p.x)));
	float spine = (1.0 - smoothstep(0.036, 0.062, abs(p.x))) * (1.0 - smoothstep(0.7, 0.86, abs(p.y)));
	float bar = (1.0 - smoothstep(0.032, 0.055, abs(p.y + 0.42))) * (1.0 - smoothstep(0.48, 0.62, abs(p.x)));
	float n0 = 1.0 - smoothstep(0.055, 0.095, length(p - vec2(0.0, 0.62)));
	float n1 = 1.0 - smoothstep(0.05, 0.085, length(p - vec2(0.5, -0.42)));
	float n2 = 1.0 - smoothstep(0.05, 0.085, length(p - vec2(-0.5, -0.42)));
	float n3 = 1.0 - smoothstep(0.045, 0.08, length(p - vec2(0.0, -0.42)));
	return clamp(max(max(max(c0, c1), max(spine, bar)), max(max(n0, n1), max(n2, n3))), 0.0, 1.0);
}

float rune_glyph(vec2 p, float pick) {
	float k = fract(pick);
	float mark = 0.0;
	if (k < 0.2) {
		mark = rune_spiral(p);
	} else if (k < 0.4) {
		mark = rune_triskele(p);
	} else if (k < 0.6) {
		mark = rune_knot(p);
	} else if (k < 0.8) {
		mark = rune_ogham(p);
	} else {
		mark = rune_circuit(p);
	}
	float rim = 1.0 - smoothstep(0.036, 0.062, abs(length(p) - 0.92));
	rim *= 1.0 - smoothstep(1.02, 1.18, length(p));
	return clamp(max(mark, rim), 0.0, 1.0);
}

float rune_sheet(vec2 uv, float cell, float salt, float bias) {
	vec2 id = floor(uv / max(cell, 0.001));
	vec2 local = fract(uv / max(cell, 0.001)) - 0.5;
	float h = rune_hash(id + vec2(salt, salt * 1.37));
	vec2 q = rune_rot(local * 1.9, h * TAU);
	float mask = 1.0 - smoothstep(0.45, 0.5, max(abs(local.x), abs(local.y)));
	return rune_glyph(q, h + bias) * mask;
}

vec2 rune_planar(vec3 world, vec3 normal) {
	vec3 n = abs(normal);
	if (n.x > n.y && n.x > n.z) {
		return world.yz;
	}
	if (n.y >= n.z) {
		return world.xz;
	}
	return world.xy;
}

// Pointy hex, signed. Negative is inside.
float rune_hex_dist(vec2 p, float radius) {
	const vec3 k = vec3(-0.866025404, 0.5, 0.577350269);
	p = abs(p);
	p -= 2.0 * min(dot(k.xy, p), 0.0) * k.xy;
	p -= vec2(clamp(p.x, -k.z * radius, k.z * radius), radius);
	return length(p) * sign(p.y);
}

float rune_hex_border(vec2 p, float radius, float width) {
	float dist = rune_hex_dist(p, radius);
	float aa = max(fwidth(dist) * 1.35, 0.002);
	return 1.0 - smoothstep(width, width + aa, abs(dist));
}

float rune_stroke(float d, float width) {
	float aa = max(fwidth(d) * 1.35, 0.0015);
	return 1.0 - smoothstep(width, width + aa, abs(d));
}

float rune_spokes(vec2 p) {
	float acc = 0.0;
	for (int i = 0; i < 3; i++) {
		vec2 q = rune_rot(p, float(i) * TAU / 3.0);
		float span = step(-0.02, q.y) * (1.0 - smoothstep(0.1, 0.58, q.y));
		acc = max(acc, rune_stroke(q.x, 0.05) * span);
	}
	float core_dist = rune_hex_dist(p, 0.1);
	float core_aa = max(fwidth(core_dist), 0.002);
	float core = 1.0 - smoothstep(-core_aa, core_aa, core_dist);
	return max(acc, core);
}

float rune_ogham_clean(vec2 p) {
	float stem = rune_stroke(p.x, 0.046) * (1.0 - smoothstep(0.5, 0.64, abs(p.y)));
	float ticks = 0.0;
	ticks = max(ticks, rune_stroke(p.y + 0.28, 0.04) * step(0.0, p.x) * (1.0 - smoothstep(0.06, 0.4, p.x)));
	ticks = max(ticks, rune_stroke(p.y, 0.04) * step(p.x, 0.0) * (1.0 - smoothstep(0.06, 0.4, -p.x)));
	ticks = max(ticks, rune_stroke(p.y - 0.28, 0.04) * step(0.0, p.x) * (1.0 - smoothstep(0.06, 0.36, p.x)));
	return max(stem, ticks);
}

float rune_chevron_clean(vec2 p) {
	float chev = rune_stroke(p.y - abs(p.x) * 0.72 + 0.02, 0.042);
	chev *= 1.0 - smoothstep(0.12, 0.52, abs(p.x));
	float bar = rune_stroke(p.y + 0.3, 0.04) * (1.0 - smoothstep(0.08, 0.46, abs(p.x)));
	float spine = rune_stroke(p.x, 0.04) * (1.0 - smoothstep(0.05, 0.34, abs(p.y + 0.02)));
	return max(chev, max(bar, spine));
}

// One centered hex outline and one thick inner mark. No circular rim.
float rune_badge(vec2 p, float pick) {
	float border = rune_hex_border(p, 0.9, 0.06);
	float inside_dist = rune_hex_dist(p, 0.76);
	float inside_aa = max(fwidth(inside_dist), 0.002);
	float inside = 1.0 - smoothstep(-inside_aa, inside_aa, inside_dist);
	float k = fract(pick);
	float glyph = 0.0;
	if (k < 0.25) {
		glyph = rune_spokes(p);
	} else if (k < 0.5) {
		glyph = rune_ogham_clean(p);
	} else if (k < 0.75) {
		glyph = max(rune_hex_border(p, 0.46, 0.048), rune_hex_border(p, 0.22, 0.042));
	} else {
		glyph = rune_chevron_clean(p);
	}
	return clamp(max(border, glyph * inside), 0.0, 1.0);
}

float rune_hex_sheet(vec2 uv, float cell, float salt, float bias) {
	vec2 id = floor(uv / max(cell, 0.001));
	vec2 local = fract(uv / max(cell, 0.001)) - 0.5;
	float h = rune_hash(id + vec2(salt, salt * 1.37));
	return rune_badge(local * 1.65, h + bias);
}

// Twelve shared blink groups. One shader clock. Rates are slow and uneven,
// and each mark keeps its own phase so a group does not flash as one block.
float rune_pulse(float seed) {
	float group = floor(rune_hash1(seed + 0.31) * 12.0);
	float rate = 0.10 + rune_hash1(group + 1.7) * 0.28;
	float phase = rune_hash1(group * 2.3 + 4.1) * TAU + rune_hash1(seed + 6.5) * 2.4;
	float wave = sin(TIME * rate + phase);
	return smoothstep(-0.05, 0.82, wave);
}

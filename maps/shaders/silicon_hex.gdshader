shader_type spatial;
render_mode cull_disabled, specular_schlick_ggx;

uniform vec2 centers[4];
uniform float rots[4];

varying vec3 world_pos;

#include "res://maps/shaders/silicon_runes.gdshaderinc"

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float hex_cap_badge(vec2 p, vec2 center) {
	float mark = rune_badge(p / 9.0, rune_hash(center + vec2(2.0, 0.4)));
	float inside = 1.0 - smoothstep(14.6, 15.8, length(p));
	return clamp(mark * inside, 0.0, 1.0);
}

void fragment() {
	vec3 geo = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	NORMAL = FRONT_FACING ? geo : -geo;
	vec3 axis = cross(dFdx(world_pos), dFdy(world_pos));
	float len_sq = dot(axis, axis);
	vec3 world_normal = len_sq > 0.000001 ? axis * inversesqrt(len_sq) : vec3(0.0, 1.0, 0.0);
	vec2 xz = world_pos.xz;
	float d0 = distance(xz, centers[0]);
	float d1 = distance(xz, centers[1]);
	float d2 = distance(xz, centers[2]);
	float d3 = distance(xz, centers[3]);
	vec2 center = centers[0];
	float rot = rots[0];
	float best = d0;
	if (d1 < best) {
		best = d1;
		center = centers[1];
		rot = rots[1];
	}
	if (d2 < best) {
		best = d2;
		center = centers[2];
		rot = rots[2];
	}
	if (d3 < best) {
		best = d3;
		center = centers[3];
		rot = rots[3];
	}
	vec2 local = rune_rot(xz - center, -rot);
	float cap_weight = smoothstep(0.45, 0.82, abs(world_normal.y));
	float mark = hex_cap_badge(local, center) * cap_weight;
	float glow = rune_pulse(rune_hash(center));
	float shown = mark * glow;
	vec3 rune_col = vec3(0.42, 0.96, 1.0);
	vec3 metal = vec3(0.012, 0.014, 0.018);
	ALBEDO = mix(metal, rune_col, shown);
	METALLIC = mix(0.84, 0.0, shown);
	ROUGHNESS = mix(0.2, 0.4, shown);
	SPECULAR = 0.55;
	EMISSION = rune_col * shown * 5.2;
}

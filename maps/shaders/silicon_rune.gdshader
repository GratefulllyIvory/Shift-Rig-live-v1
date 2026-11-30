shader_type spatial;
render_mode cull_disabled, specular_schlick_ggx;

uniform int style = 0;
uniform vec3 rune_color : source_color = vec3(1.0, 0.86, 0.2);
uniform float energy = 3.6;

varying vec3 world_pos;

#include "res://maps/shaders/silicon_runes.gdshaderinc"

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 geo = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	NORMAL = FRONT_FACING ? geo : -geo;
	vec3 axis = cross(dFdx(world_pos), dFdy(world_pos));
	float len_sq = dot(axis, axis);
	vec3 world_normal = len_sq > 0.000001 ? axis * inversesqrt(len_sq) : vec3(0.0, 1.0, 0.0);
	vec2 uv = rune_planar(world_pos, world_normal);
	float bias = float(style) * 0.17;
	// One hex badge per cell. The old double sheet read as a noise texture.
	float line = rune_hex_sheet(uv, 4.2, 2.0 + bias, bias);
	float glow = rune_pulse(rune_hash(floor(uv / 18.0)));
	float shown = line * mix(0.04, 1.0, glow);
	vec3 metal = vec3(0.015, 0.017, 0.022);
	ALBEDO = mix(metal, rune_color, shown);
	METALLIC = mix(1.0, 0.08, shown);
	ROUGHNESS = mix(0.16, 0.34, shown);
	SPECULAR = 0.55;
	EMISSION = rune_color * shown * energy;
}

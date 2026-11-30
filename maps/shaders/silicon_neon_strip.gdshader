shader_type spatial;
render_mode blend_mix, cull_disabled, specular_schlick_ggx;

uniform float strip_width = 0.55;
uniform vec3 neon_color : source_color = vec3(0.55, 0.95, 1.0);

void fragment() {
	vec3 geo = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	NORMAL = FRONT_FACING ? geo : -geo;
	float d = abs(UV.x - strip_width * 0.5);
	float core = 1.0 - smoothstep(0.05, 0.12, d);
	float rail = smoothstep(0.12, 0.16, d);
	vec3 silver = vec3(0.74, 0.77, 0.81);
	ALBEDO = mix(silver, neon_color, core);
	METALLIC = mix(1.0, 0.05, core);
	ROUGHNESS = mix(0.14, 0.04, core);
	EMISSION = neon_color * core * 5.0 + silver * rail * 0.06;
	ALPHA = mix(rail, 1.0, core);
}

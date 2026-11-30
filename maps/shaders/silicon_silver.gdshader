shader_type spatial;
render_mode cull_disabled, specular_schlick_ggx;

void fragment() {
	vec3 geo = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	NORMAL = FRONT_FACING ? geo : -geo;
	ALBEDO = vec3(0.73, 0.76, 0.8);
	METALLIC = 1.0;
	ROUGHNESS = 0.16;
	SPECULAR = 0.8;
	EMISSION = vec3(0.55, 0.6, 0.66) * 0.04;
}

shader_type spatial;
render_mode cull_disabled, specular_schlick_ggx;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 geo = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	NORMAL = FRONT_FACING ? geo : -geo;
	float lane = smoothstep(0.47, 0.5, abs(fract(world_pos.x * 0.05) - 0.5));
	ALBEDO = mix(vec3(0.011, 0.013, 0.018), vec3(0.028, 0.03, 0.036), lane);
	METALLIC = 1.0;
	ROUGHNESS = mix(0.07, 0.14, lane);
	SPECULAR = 0.72;
}

shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, specular_schlick_ggx;

uniform float alpha_face = 0.035;
uniform float alpha_rim = 0.2;
uniform float metal = 0.62;

void fragment() {
	vec3 geo = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	NORMAL = FRONT_FACING ? geo : -geo;
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.4);
	ALBEDO = vec3(0.86, 0.94, 0.98);
	METALLIC = metal;
	ROUGHNESS = mix(0.004, 0.0, fres);
	SPECULAR = 1.0;
	EMISSION = vec3(0.75, 0.95, 1.0) * fres * 0.34;
	ALPHA = mix(alpha_face, alpha_rim, fres);
}

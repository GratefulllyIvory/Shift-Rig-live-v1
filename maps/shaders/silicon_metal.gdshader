shader_type spatial;
render_mode cull_disabled, specular_schlick_ggx;

varying vec3 local_pos;

void vertex() {
	local_pos = VERTEX;
}

void fragment() {
	vec3 geo = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	NORMAL = FRONT_FACING ? geo : -geo;
	vec3 p = abs(local_pos);
	float face_extent = max(p.x, max(p.y, p.z));
	float a;
	float b;
	if (p.y >= p.x && p.y >= p.z) {
		a = p.x;
		b = p.z;
	} else if (p.x >= p.z) {
		a = p.y;
		b = p.z;
	} else {
		a = p.x;
		b = p.y;
	}
	float seam = min(face_extent - a, face_extent - b);
	float trim = 1.0 - smoothstep(face_extent * 0.035, face_extent * 0.09, seam);
	vec2 panel = vec2(a, b) / max(face_extent, 0.001);
	vec2 grid = abs(fract(panel * 2.0) - 0.5);
	float line = smoothstep(0.46, 0.5, max(grid.x, grid.y));
	vec3 black = vec3(0.012, 0.014, 0.018);
	vec3 silver = vec3(0.62, 0.66, 0.7);
	float panel_line = line * (1.0 - trim);
	ALBEDO = mix(black, black * 1.8, panel_line);
	ALBEDO = mix(ALBEDO, silver, trim * 0.35);
	float face_rough = mix(0.22, 0.1, trim);
	METALLIC = 0.84;
	ROUGHNESS = face_rough;
	SPECULAR = 0.58;
	EMISSION = vec3(0.45, 0.7, 0.85) * trim * 0.03;
}

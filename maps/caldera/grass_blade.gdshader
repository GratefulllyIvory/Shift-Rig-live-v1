// Blade mesh for the Caldera grass painter.
// Started from the Terrain3D particle example (MIT).
// Copyright © 2023-2026 Cory Petkovsek, Roope Palmroos, and Contributors.

shader_type spatial;

render_mode skip_vertex_transform, cull_disabled, blend_mix;

uniform vec2 wind_direction = vec2(1.0, 0.35);
uniform vec3 base_color : source_color = vec3(0.09, 0.17, 0.04);
uniform vec3 mid_color : source_color = vec3(0.26, 0.44, 0.09);
uniform vec3 tip_color : source_color = vec3(0.64, 0.70, 0.24);

varying vec4 data;

void vertex() {
	data[2] = (VERTEX.y + 0.55);
	data[2] *= data[2];

	// Pinch the ribbon into a thin blade. Extra taper above the base.
	VERTEX.xz *= (1.0 - data[2]);
	VERTEX.xz *= mix(1.0, 0.62, smoothstep(0.08, 0.7, data[2]));

	COLOR = mix(COLOR, vec4(1.0), smoothstep(0.9, 1.0, data[2]));
	COLOR *= INSTANCE_CUSTOM[3] < 0.35 ? 1. : mix(1.0, 0.75, smoothstep(0.35, 0.0, data[2]));
	data.rg = INSTANCE_CUSTOM.rg;

	vec3 w_vertex = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float scale = pow(INSTANCE_CUSTOM[3] * INSTANCE_CUSTOM[3], 0.707);
	float force = INSTANCE_CUSTOM[2] * data[2] * scale;
	force -= fract(force * 256.0) * force * 0.05;
	force = pow(force, 0.707);

	float lateral_wobble = sin(TIME * 1.7 * (1.0 + data.r + data.g)) * 0.22 * (1.0 - INSTANCE_CUSTOM[2]);
	vec2 direction = normalize(wind_direction);
	w_vertex.xz -= (vec2(-direction.y, direction.x) * lateral_wobble + direction) * force;
	w_vertex.y -= INSTANCE_CUSTOM[2] * force * data[2];

	data[3] = force;

	VERTEX = (VIEW_MATRIX * vec4(w_vertex, 1.0)).xyz;
	NORMAL = MODELVIEW_NORMAL_MATRIX * NORMAL;
	BINORMAL = MODELVIEW_NORMAL_MATRIX * BINORMAL;
	TANGENT = MODELVIEW_NORMAL_MATRIX * TANGENT;
}

void fragment() {
	float along = clamp(data[2], 0.0, 1.0);
	vec3 blade = mix(base_color, mid_color, smoothstep(0.0, 0.42, along));
	blade = mix(blade, tip_color, smoothstep(0.45, 1.0, along));
	blade.r += (data.r - 0.5) * 0.07;
	blade.g += (data.g - 0.5) * 0.11;
	blade.b += (data.r - 0.5) * 0.025;
	ALBEDO = blade * (along * 0.28 + 0.78);
	ALBEDO *= pow(max(COLOR.rgb, vec3(0.02)), vec3(1.35));
	ALBEDO = clamp(ALBEDO, vec3(0.0), vec3(1.0));

	float spec_rough = clamp(max(along, data[3]), 0.0, 1.0);
	ROUGHNESS = clamp(0.92 - spec_rough * 0.45, 0.35, 0.95);
	SPECULAR = clamp(spec_rough * 0.18, 0.0, 0.12);
	BACKLIGHT = vec3(0.42, 0.5, 0.12);

	#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	ALBEDO = pow(ALBEDO, vec3(0.4));
	#endif
}

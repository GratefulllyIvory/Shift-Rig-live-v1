shader_type spatial;
render_mode blend_add, unshaded, cull_back, shadows_disabled, depth_draw_never;

uniform vec4 beam_color : source_color = vec4(1.0, 0.35, 0.28, 1.0);
uniform float energy = 5.0;
uniform float fade = 1.0;
uniform float seed = 0.0;
uniform float beam_length = 8.0;
uniform float softness = 1.4;
uniform float alpha_scale = 1.0;
uniform float unit_span = 1.0;

varying float along;

void vertex() {
	along = VERTEX.y;
}

void fragment() {
	float facing = clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0);
	float spine = pow(facing, softness);
	// Cylinders are a height-1 mesh scaled to the shot. Spheres keep their own size.
	float t = unit_span > 0.5
		? clamp(along + 0.5, 0.0, 1.0)
		: clamp(along / max(beam_length, 0.001) + 0.5, 0.0, 1.0);
	float meters = unit_span > 0.5 ? along * max(beam_length, 0.001) : along;
	float ends = smoothstep(0.0, 0.07, t) * (1.0 - smoothstep(0.93, 1.0, t));
	float wave = sin(meters * 15.0 - TIME * 34.0 + seed);
	float streak = smoothstep(0.2, 1.0, wave * 0.5 + 0.5);
	vec3 hot = vec3(1.0, 0.98, 0.95);
	vec3 color = mix(beam_color.rgb, hot, spine);
	color += hot * streak * spine * 0.65;
	float alpha = (0.05 + 0.95 * spine) * ends * fade * alpha_scale;
	ALBEDO = color * energy * fade;
	ALPHA = clamp(alpha, 0.0, 1.0);
}

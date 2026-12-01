shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, shadows_disabled;

uniform vec3 beam_color : source_color = vec3(0.28, 1.0, 0.5);
uniform float energy = 4.2;
uniform float gain = 1.0;

void fragment() {
	float along = UV.y;
	float radial = abs(fract(UV.x) - 0.5) * 2.0;
	float core = pow(1.0 - clamp(radial, 0.0, 1.0), 1.6);
	float fade = smoothstep(0.0, 0.12, along) * (1.0 - smoothstep(0.62, 1.0, along));
	ALBEDO = beam_color;
	EMISSION = beam_color * energy * gain;
	ALPHA = core * fade * clamp(0.5 * gain, 0.0, 0.82);
}

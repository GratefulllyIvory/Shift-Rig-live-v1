shader_type spatial;
render_mode blend_add, unshaded, cull_disabled, depth_draw_never;

uniform vec3 beam_color : source_color = vec3(0.3, 0.95, 1.0);
uniform float energy = 3.4;
uniform float half_length = 4.0;
uniform float half_thick = 0.03;

varying vec3 local_pos;

void vertex() {
	local_pos = VERTEX;
}

void fragment() {
	float along = clamp(abs(local_pos.y) / max(half_length, 0.001), 0.0, 1.0);
	float across = clamp(max(abs(local_pos.x), abs(local_pos.z)) / max(half_thick, 0.001), 0.0, 1.0);
	float core = 1.0 - smoothstep(0.15, 1.0, across);
	float tip = 1.0 - smoothstep(0.78, 1.0, along);
	ALBEDO = beam_color * energy;
	ALPHA = core * tip;
}

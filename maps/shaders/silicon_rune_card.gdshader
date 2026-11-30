shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, unshaded, shadows_disabled;

instance uniform vec3 block_center;
instance uniform float forced = 0.0;
uniform float cover = 0.78;

varying vec2 face_uv;

#include "res://maps/shaders/silicon_runes.gdshaderinc"

void vertex() {
	face_uv = (UV * 2.0 - 1.0) * cover;
}

void fragment() {
	float seed = rune_hash(block_center.xz + vec2(block_center.y, 2.0));
	float chosen = step(0.6, rune_hash1(seed + 4.4));
	if (forced < 0.5 && chosen < 0.5) {
		discard;
	}
	float tint = rune_hash1(seed + 9.0);
	vec3 rune_col = vec3(0.35, 0.95, 1.0);
	if (tint > 0.82) {
		rune_col = vec3(1.0, 0.78, 0.22);
	} else if (tint > 0.55) {
		rune_col = vec3(0.42, 1.0, 0.5);
	}
	vec2 glyph_uv = face_uv / 0.62;
	float mark = rune_badge(glyph_uv, rune_hash1(seed + 12.7));
	float glow = rune_pulse(forced > 0.5 ? rune_hash(block_center.xz) : seed);
	float shown = mark * glow;
	if (shown < 0.02) {
		discard;
	}
	ALBEDO = rune_col;
	ALPHA = clamp(shown, 0.0, 1.0);
}

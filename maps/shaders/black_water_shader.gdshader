// Copyright © 2023-2026 Cory Petkovsek, Roope Palmroos, and Contributors.
// Terrain3D ocean shader, recolored for The Silicon Underground.
// Gray water, silver streams along the crests, and a few sparkles.

shader_type spatial;
render_mode cull_back, depth_draw_always, diffuse_burley, specular_schlick_ggx, shadows_disabled, skip_vertex_transform;

const int ITERATIONS_VERTEX = 1;
const int ITERATIONS_FRAGMENT = 3;

group_uniforms water;
uniform float sea_level : hint_range(-50.0, 50.0, 0.001) = 1.0;
uniform vec3 water_color : source_color = vec3(0.045, 0.045, 0.046);
uniform vec3 silver_color : source_color = vec3(0.62, 0.62, 0.63);
uniform vec3 neon_color : source_color = vec3(0.07, 0.07, 0.072);
uniform vec3 sparkle_color : source_color = vec3(0.9, 0.9, 0.91);
uniform float sparkle_amount : hint_range(0.0, 1.0) = 0.35;
uniform float visible_depth : hint_range(0.001, 10000.0, 0.1) = 256.0;
uniform float depth_curve : hint_range(0.001, 5.0) = 0.1;
uniform float shore_blend : hint_range(0.0, 10.0, 0.001) = 1.0;
uniform float refraction_strength : hint_range(0.0, 0.2, 0.001) = 0.02;
group_uniforms;

group_uniforms waves;
uniform float time_scale : hint_range(0.0, 64.0) = 8.0;
uniform float height_scale : hint_range(0.0, 16.0) = 3.0;
uniform float ocean_scale : hint_range(0.1, 16.0) = 2.0;
group_uniforms;

group_uniforms reflections;
uniform float fresnel_scale : hint_range(0.0, 1.0) = 0.5;
uniform float fresnel_power : hint_range(0.0, 10.0) = 1.0;
uniform float specular : hint_range(0.0, 10.0) = 1.0;
group_uniforms;

group_uniforms foam;
uniform bool foam_enabled = true;
uniform float foam_height : hint_range(0.0, 5.0) = 1.35;
uniform float foam_top_intensity : hint_range(0.1, 100.0) = 2.0;
uniform float foam_distance : hint_range(0.1, 16384.0) = 3072.0;
uniform bool foam_shore_enabled = true;
uniform float foam_shore_intensity : hint_range(0.1, 100.0) = 1.3;
uniform sampler2D foam_noise_texture;
uniform float foam_noise_scale : hint_range(0.1, 5.0) = 1.5;
group_uniforms;

group_uniforms light_scattering;
uniform bool light_scattering_enabled = true;
uniform float height_scattering : hint_range(0.0, 15.0) = 3.0;
uniform float height_threshold : hint_range(0.0, 1.0) = 0.1;
uniform float height_angle_threshold : hint_range(0.0, 1.0) = 0.21;
uniform float fersnel_scattering : hint_range(0.0, 70.0) = 20.0;
uniform float direct_scattering : hint_range(0.0, 70.0) = 10.0;
group_uniforms;

group_uniforms private_set_by_terrain;
uniform float _mesh_size = 32.0;
uniform float _subdiv = 1.0;
uniform float _vertex_spacing = 1.0;
uniform float _vertex_density = 1.0;
uniform vec3 _target_pos = vec3(0.0);
uniform vec3 _light_direction = vec3(0.0);
uniform vec3 _light_color : source_color = vec3(1.0);
group_uniforms;

uniform sampler2D depth_texture : hint_depth_texture, repeat_disable, filter_nearest;
uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_nearest;
// Five glass wells. Left at zero, so the saved water is unchanged.
uniform vec4 well_data[5];
uniform vec3 well_color[5];
uniform float well_glow = 0.0;

varying vec3 v_vertex;
varying float v_vertex_distance;

float hash(vec2 p) {
	uvec2 q = uvec2(ivec2(p)) * uvec2(1597334673u, 3812015801u);
	uint n = (q.x ^ q.y) * 1597334673u;
	return float(n) * (1.0 / float(0xffffffffu));
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = smoothstep(0.0, 1.0, f);
	vec2 i1 = i + 1.0;
	float a = hash(i);
	float b = hash(vec2(i1.x, i.y));
	float c = hash(vec2(i.x, i1.y));
	float d = hash(i1);
	return 2.0 * mix(mix(a, b, u.x), mix(c, d, u.x), u.y) - 1.0;
}

float octave(vec2 uv) {
	uv += noise(uv * 0.5) * 2.0;
	vec2 wave = 1.0 - abs(sin(uv));
	float v = wave.x * wave.y + 0.000001;
	float s = v * inversesqrt(v);
	return 1.0 - 2.0 * s + v;
}

float star_arm(vec2 p, vec2 dir, float len, float width) {
	float along = dot(p, dir);
	float across = abs(dot(p, vec2(-dir.y, dir.x)));
	float taper = width * clamp(1.0 - along / max(len, 0.001), 0.0, 1.0);
	float side = 1.0 - smoothstep(max(taper * 0.2, 0.001), max(taper, 0.002), across);
	float reach = 1.0 - smoothstep(len * 0.45, len, along);
	return side * reach * step(0.0, along);
}

float star_glyph(vec2 p, float len, float width, float points) {
	float glyph = 0.0;
	glyph = max(glyph, star_arm(p, vec2(1.0, 0.0), len, width));
	glyph = max(glyph, star_arm(p, vec2(-1.0, 0.0), len, width));
	glyph = max(glyph, star_arm(p, vec2(0.0, 1.0), len, width));
	glyph = max(glyph, star_arm(p, vec2(0.0, -1.0), len, width));
	if (points > 5.0) {
		vec2 diag = vec2(0.70710678, 0.70710678);
		glyph = max(glyph, star_arm(p, diag, len * 0.7, width * 0.65));
		glyph = max(glyph, star_arm(p, vec2(diag.x, -diag.y), len * 0.7, width * 0.65));
		glyph = max(glyph, star_arm(p, vec2(-diag.x, diag.y), len * 0.7, width * 0.65));
		glyph = max(glyph, star_arm(p, vec2(-diag.x, -diag.y), len * 0.7, width * 0.65));
	}
	float core = 1.0 - smoothstep(width * 0.7, width * 1.5, length(p));
	return clamp(max(glyph, core), 0.0, 1.0);
}

float twinkles(vec2 world) {
	float cell_size = 9.0;
	vec2 base = floor(world / cell_size);
	float sum = 0.0;
	float gate_at = mix(0.982, 0.94, sparkle_amount);
	float pixel = max(length(fwidth(world)), 0.012);
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 cell = base + vec2(float(x), float(y));
			float id = hash(cell);
			float gate = step(gate_at, id);
			vec2 jitter = vec2(hash(cell + vec2(1.7, 2.3)), hash(cell + vec2(4.1, 8.2)));
			vec2 center = (cell + vec2(0.2) + jitter * 0.6) * cell_size;
			float spin = hash(cell + vec2(9.0, 1.1)) * 6.28318;
			spin += TIME * mix(-0.4, 0.4, hash(cell + vec2(3.1, 6.4)));
			float cs = cos(spin);
			float sn = sin(spin);
			vec2 local = world - center;
			local = vec2(cs * local.x - sn * local.y, sn * local.x + cs * local.y);
			float len = mix(0.22, 0.62, hash(cell + vec2(2.2, 5.5)));
			len = clamp(max(len, pixel * 9.0), 0.16, 1.2);
			float width = len * mix(0.07, 0.12, hash(cell + vec2(0.4, 7.2)));
			float points = hash(cell + vec2(6.0, 0.8)) > 0.45 ? 4.0 : 8.0;
			float speed = mix(1.2, 5.0, hash(cell + vec2(3.3, 7.7)));
			float phase = hash(cell + vec2(8.0, 2.8)) * 6.28318;
			float blink = pow(sin(TIME * speed + phase) * 0.5 + 0.5, mix(1.6, 5.5, hash(cell + vec2(5.0, 1.6))));
			len *= mix(0.6, 1.0, blink);
			width *= mix(0.7, 1.0, blink);
			float bright = mix(0.4, 1.0, hash(cell + vec2(0.6, 4.4)));
			sum = max(sum, star_glyph(local, len, width, points) * gate * blink * bright);
		}
	}
	return sum;
}

float ocean_height(vec2 pos, int iterations) {
	float freq = 0.03 * ocean_scale;
	float amp = 4.0;
	vec2 uv = pos;
	float h = 0.0;
	float t = TIME * time_scale;
	for (int i = 0; i < iterations; i++) {
		h += (octave((uv + t) * freq) + octave((uv - t) * freq)) * amp;
		uv *= mat2(vec2(1.8, 0.8), vec2(-0.8, 1.8));
		freq *= 1.9;
		amp *= 0.2;
	}
	return h * 0.1 * height_scale;
}

void vertex() {
	v_vertex = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;

	float scale = MODEL_MATRIX[0][0];
	float inv_scale = 1.0 / scale;
	float max_xz = max(abs(v_vertex.x - _target_pos.x), abs(v_vertex.z - _target_pos.z));
	float vertex_lerp = smoothstep(0.0, 1.0, (max_xz * inv_scale - _mesh_size - 4.0) / (_mesh_size - 4.0));
	vec2 vertex_fract = fract(VERTEX.xz * 0.5) * 2.0;
	vec2 shift = (scale < _vertex_spacing / _subdiv + 0.000001) ?
		mix(vertex_fract, vec2(vertex_fract.x, -vertex_fract.y),
			round(fract(round(mod(v_vertex.z * inv_scale, 4.0)) *
			round(mod(v_vertex.x * inv_scale, 4.0)) * 0.25))) :
		vertex_fract * round((fract(v_vertex.xz * 0.25 * inv_scale) - 0.5) * 4.0);
	v_vertex.xz -= shift * scale * vertex_lerp;

	UV = v_vertex.xz;
	v_vertex.y = sea_level + ocean_height(UV, ITERATIONS_VERTEX);
	VERTEX = (VIEW_MATRIX * vec4(v_vertex, 1.0)).xyz;
	v_vertex_distance = length(v_vertex - _target_pos);
}

void fragment() {
	float wave_height = 0.0;
	float dv = max(0.25, length(fwidth(VERTEX)));
	vec2 n_uv = UV + dv * -0.66;
	wave_height = ocean_height(n_uv, ITERATIONS_FRAGMENT);
	float u = ocean_height(n_uv + vec2(dv, 0.0), ITERATIONS_FRAGMENT);
	float v = ocean_height(n_uv + vec2(0.0, dv), ITERATIONS_FRAGMENT);
	vec3 world_normal = normalize(vec3(wave_height - u, max(0.1, v_vertex_distance / 512.0), wave_height - v));
	NORMAL = mat3(VIEW_MATRIX) * world_normal;
	TANGENT = normalize(cross(NORMAL, VIEW_MATRIX[2].xyz));
	BINORMAL = normalize(cross(NORMAL, TANGENT));

	float daytime_mask = smoothstep(0.0, 0.1, _light_direction.y);
	float cos_theta = max(0.0, dot(NORMAL, VIEW));
	float fresnel_base = pow(1.0 - cos_theta, fresnel_power);
	float fresnel = clamp(fresnel_scale * fresnel_base, 0.0, 1.0);
	ROUGHNESS = mix(0.02, 0.8, fresnel) * daytime_mask;
	SPECULAR = clamp(specular * fresnel - 0.5 * (1.0 - daytime_mask), 0.15, 1.0);

	float depth_raw = textureLod(depth_texture, SCREEN_UV, 0.0).r;
	vec4 clip_pos = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth_raw, 1.0);
	vec3 view_pos = clip_pos.xyz / clip_pos.w;
	vec4 world_pos_hom = INV_VIEW_MATRIX * vec4(view_pos, 1.0);
	vec3 terrain_position = world_pos_hom.xyz / world_pos_hom.w;

	float shore_mask = 1.0 - clamp(1.0 - smoothstep(view_pos.z + 2.0 * shore_blend, view_pos.z, VERTEX.z), 0.0, 1.0);
	ALPHA = 1.0 - shore_mask;

	vec3 light_mult = light_scattering_enabled ? _light_color : vec3(1.0);
	ALBEDO = water_color * light_mult;

	vec2 refract_offset = NORMAL.xz * refraction_strength;
	float vp_y_mask = 1.0 - smoothstep(0.0, length(refract_offset) * 2.0, 1.0 - SCREEN_UV.y);
	refract_offset = mix(refract_offset, vec2(0.0), max(shore_mask, vp_y_mask));
	vec2 refract_uv = clamp(SCREEN_UV + refract_offset, vec2(0.001), vec2(0.999));

	float refract_depth_raw = textureLod(depth_texture, refract_uv, 0.0).r;
	vec4 refract_clip_pos = INV_PROJECTION_MATRIX * vec4(refract_uv * 2.0 - 1.0, refract_depth_raw, 1.0);
	vec3 refract_view_pos = refract_clip_pos.xyz / refract_clip_pos.w;
	vec4 refract_world_hom = INV_VIEW_MATRIX * vec4(refract_view_pos, 1.0);
	vec3 refract_world_pos = refract_world_hom.xyz / refract_world_hom.w;

	bool pixel_above_water = refract_world_pos.y >= v_vertex.y;
	bool in_refraction_depth = VERTEX.z < refract_view_pos.z + 2.0 * visible_depth;
	bool use_refracted = !pixel_above_water && in_refraction_depth;
	vec2 final_refract_uv = use_refracted ? refract_uv : SCREEN_UV;
	vec3 background_color = texture(screen_texture, final_refract_uv).rgb;
	float background_gray = dot(background_color, vec3(0.299, 0.587, 0.114));
	background_color = mix(background_color, vec3(background_gray), 0.92);

	float water_depth = max(20.0, sea_level + v_vertex.y - terrain_position.y);
	float normalized_depth = water_depth / visible_depth;
	float depth_fade = pow(clamp(normalized_depth, 0.0, 1.0), depth_curve);
	ALBEDO = mix(background_color, ALBEDO, depth_fade);

	float foam_mask = 0.0;
	if (foam_enabled) {
		float detail_wave = wave_height * 0.005;
		float foam_noise = texture(foam_noise_texture, UV * 0.1 * foam_noise_scale).r;
		foam_mask = clamp(wave_height * 0.5 + (detail_wave * foam_top_intensity + float(foam_shore_enabled) * shore_mask * foam_shore_intensity) * foam_noise * 1.5 - foam_height, 0.0, 1.0);
		float dist_fade = 1.0 - smoothstep(0.0, 1.0, v_vertex_distance / foam_distance);
		foam_mask *= dist_fade;
		ALBEDO = mix(ALBEDO, silver_color, foam_mask);
	}

	ALBEDO = mix(ALBEDO, water_color, 0.92);
	ALBEDO = mix(ALBEDO, silver_color, fresnel * 0.18);

	float stream_n = noise(vec2(UV.x * 0.012 - TIME * 0.35, UV.y * 0.03)) * 0.5 + 0.5;
	float stream = smoothstep(0.66, 0.92, stream_n);
	ALBEDO = mix(ALBEDO, silver_color, stream * fresnel * 0.36);

	float spark = twinkles(UV);
	ALBEDO += sparkle_color * spark;
	float belly = mix(0.7, depth_fade, 0.22);
	vec3 under = mix(neon_color, vec3(0.035, 0.035, 0.036), belly);
	EMISSION = under * 0.55 + sparkle_color * spark;
	if (well_glow > 0.001) {
		vec3 pools = vec3(0.0);
		float cover = 0.0;
		for (int i = 0; i < 5; i++) {
			vec4 data = well_data[i];
			float radius = max(data.w, 0.001);
			float dist = distance(v_vertex.xz, data.xz);
			float pool = 1.0 - smoothstep(radius * 0.72, radius, dist);
			float core = 1.0 - smoothstep(radius * 0.08, radius * 0.34, dist);
			pools += well_color[i] * (pool * 0.9 + core * 0.7);
			cover = max(cover, pool);
		}
		ALBEDO += pools * 0.16;
		EMISSION += pools * well_glow;
		ALPHA = mix(ALPHA, 1.0, cover);
	}

	if (light_scattering_enabled) {
		vec3 ray_dir = normalize(mat3(INV_VIEW_MATRIX) * VIEW);
		vec3 light_factor = height_scattering * max(wave_height, height_threshold)
			* max(pow(dot(_light_direction, -ray_dir), 4.0), height_angle_threshold)
			* _light_color
			* pow(0.5 - 0.5 * dot(_light_direction, world_normal), 3.0);
		light_factor += fersnel_scattering * pow(dot(ray_dir, world_normal), 2.0) * _light_color * silver_color;
		light_factor += direct_scattering * dot(_light_direction, world_normal) * water_color * _light_color;
		BACKLIGHT = light_factor * 4.0 * clamp(depth_fade, 0.4, 1.0) * max(1.0 - foam_mask, 0.5) * daytime_mask;
	}
}

// Lava surface for the caldera ocean clipmap.
// The vertex block through v_vertex.xz is the Terrain3D clipmap placement.
// Cooling skin sits dark. Molten channels run downstream with feathered margins.

shader_type spatial;
render_mode cull_back, depth_draw_always, diffuse_burley, specular_schlick_ggx, shadows_disabled, skip_vertex_transform;

#include "res://maps/shaders/lava_surface.gdshaderinc"

group_uniforms lava;
uniform float sea_level : hint_range(-50.0, 50.0, 0.001) = 5.0;
uniform vec2 flow_direction = vec2(1.0, 0.35);
uniform float flow_speed : hint_range(0.0, 16.0) = 8.0;
uniform float wave_height : hint_range(0.0, 4.0) = 0.72;
group_uniforms;

group_uniforms private_set_by_terrain;
uniform float _mesh_size = 32.0;
uniform float _subdiv = 1.0;
uniform float _vertex_spacing = 1.0;
uniform float _vertex_density = 1.0;
uniform vec3 _target_pos = vec3(0.0);
uniform vec3 _light_direction = vec3(0.0, 1.0, 0.0);
uniform vec3 _light_color : source_color = vec3(1.0);
group_uniforms;

varying vec3 v_vertex;
varying float v_vertex_distance;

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
	v_vertex.y = sea_level + lava_surface_height(UV, flow_direction, flow_speed, wave_height);
	VERTEX = (VIEW_MATRIX * vec4(v_vertex, 1.0)).xyz;
	v_vertex_distance = length(v_vertex - _target_pos);
}

void fragment() {
	float dv = max(0.3, length(fwidth(UV)));
	vec2 n_uv = UV + dv * -0.66;
	float h = lava_swell_height(n_uv, flow_direction, flow_speed, wave_height);
	float hx = lava_swell_height(n_uv + vec2(dv, 0.0), flow_direction, flow_speed, wave_height);
	float hz = lava_swell_height(n_uv + vec2(0.0, dv), flow_direction, flow_speed, wave_height);
	vec3 world_normal = normalize(vec3(h - hx, max(0.12, v_vertex_distance / 500.0), h - hz));
	NORMAL = mat3(VIEW_MATRIX) * world_normal;

	vec3 lava_albedo;
	float lava_rough;
	float lava_spec;
	vec3 lava_emit;
	lava_pbr(UV, flow_direction, flow_speed, lava_albedo, lava_rough, lava_spec, lava_emit);
	ALBEDO = lava_albedo;
	ROUGHNESS = lava_rough;
	SPECULAR = lava_spec;
	EMISSION = lava_emit;
	ALPHA = 1.0;
}

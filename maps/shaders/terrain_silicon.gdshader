// Silicon Underground paint. Neon is texture id 1. Caldera keeps its own shaders.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx, skip_vertex_transform;

#define NEON_PAINT
#include "res://maps/shaders/terrain_surface.gdshaderinc"

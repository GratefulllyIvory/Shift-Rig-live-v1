// Lower cave floor. The back face stays hidden. Paint Autoshader lays the same lava surface.
// open_lava_above stays 0 in the editor, so the cave floor stays whole there.
// Match sets it while the cart is above the cave.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx, skip_vertex_transform;

#define CAVE_FLOOR_WINDOW
uniform float open_lava_above = 0.0;
uniform float viewer_y = 0.0;
uniform float floor_window = 40.0;

#include "res://maps/shaders/terrain_surface.gdshaderinc"

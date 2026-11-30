// The cave looks up at this floor. The back face uses the lower layer's rock.
// The top face stays clay and grass. Paint Autoshader still lays lava on both.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_burley, specular_schlick_ggx, skip_vertex_transform;

#define CAVE_CEILING
#include "res://maps/shaders/terrain_surface.gdshaderinc"

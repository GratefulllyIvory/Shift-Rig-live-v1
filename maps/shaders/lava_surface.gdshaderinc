// Shared lava look. The ocean mesh and the terrain Paint Autoshader both call this.
// Cooling skin stays dark. Molten channels run downstream with feathered margins.

float lava_hash(vec2 p) {
	uvec2 q = uvec2(ivec2(p)) * uvec2(1597334673u, 3812015801u);
	uint n = (q.x ^ q.y) * 1597334673u;
	return float(n) * (1.0 / float(0xffffffffu));
}

float lava_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	vec2 i1 = i + 1.0;
	float a = lava_hash(i);
	float b = lava_hash(vec2(i1.x, i.y));
	float c = lava_hash(vec2(i.x, i1.y));
	float d = lava_hash(i1);
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

// One octave. The sine veins carry the channels. A second octave on every
// cave lava pixel was most of the fill cost when a shot lit the floor.
float lava_fbm(vec2 p) {
	return lava_noise(p);
}

vec2 lava_flow_dir(vec2 flow_dir) {
	return normalize(flow_dir + vec2(0.0001));
}

// 0 is cold crust. 1 is the white-hot core of a channel.
float lava_molten(vec2 pos, vec2 flow_dir, float speed) {
	vec2 dir = lava_flow_dir(flow_dir);
	vec2 side = vec2(-dir.y, dir.x);
	float bend = sin(dot(pos, side) * 0.006) * 0.16;
	dir = normalize(dir + side * bend);
	side = vec2(-dir.y, dir.x);
	float along = dot(pos, dir);
	float across = dot(pos, side);
	float travel = TIME * speed;
	float along_m = along - travel;
	float warp = lava_fbm(vec2(along_m * 0.008, across * 0.022));
	float warp_b = lava_noise(vec2(along_m * 0.015 + 11.0, across * 0.04));
	float cord = across * 0.055 + along_m * 0.01 + warp * 2.1;
	float vein = pow(0.5 + 0.5 * sin(cord), 4.0);
	float feather = pow(0.5 + 0.5 * sin(cord * 2.15 + warp_b * 2.4), 2.2);
	feather *= smoothstep(0.25, 0.7, warp_b);
	float thread = pow(0.5 + 0.5 * sin(cord * 4.6 + along_m * 0.02), 7.0);
	thread *= smoothstep(0.45, 0.8, vein + feather * 0.35);
	float pool = smoothstep(0.55, 0.9, warp) * vein;
	return clamp(vein * 0.72 + feather * 0.38 + thread * 0.22 + pool * 0.28, 0.0, 1.0);
}

float lava_swell_height(vec2 pos, vec2 flow_dir, float speed, float amp) {
	vec2 dir = lava_flow_dir(flow_dir);
	float along = dot(pos, dir);
	float swell = sin(along * 0.018 - TIME * speed * 0.018) * 0.22;
	return swell * amp;
}

float lava_surface_height(vec2 pos, vec2 flow_dir, float speed, float amp) {
	vec2 dir = lava_flow_dir(flow_dir);
	float along = dot(pos, dir);
	float travel = TIME * speed;
	float heat = lava_molten(pos, flow_dir, speed);
	float swell = sin(along * 0.018 - travel * 0.018) * 0.22;
	float rope = (1.0 - heat) * 0.34 - heat * 0.1;
	return (swell + rope) * amp;
}

vec3 lava_temperature(float heat) {
	vec3 crust = vec3(0.01, 0.007, 0.006);
	vec3 warm = vec3(0.11, 0.012, 0.006);
	vec3 red = vec3(0.62, 0.03, 0.0);
	vec3 orange = vec3(1.0, 0.28, 0.015);
	vec3 yellow = vec3(1.0, 0.72, 0.16);
	vec3 white = vec3(1.0, 0.94, 0.72);
	float t = smoothstep(0.18, 0.96, heat);
	vec3 color = mix(crust, warm, smoothstep(0.0, 0.22, t));
	color = mix(color, red, smoothstep(0.12, 0.36, t));
	color = mix(color, orange, smoothstep(0.3, 0.55, t));
	color = mix(color, yellow, smoothstep(0.5, 0.74, t));
	color = mix(color, white, smoothstep(0.74, 0.96, t));
	return color;
}

void lava_pbr(vec2 pos, vec2 flow_dir, float speed, out vec3 albedo, out float roughness, out float specular, out vec3 emission) {
	float heat = lava_molten(pos, flow_dir, speed);
	float rock = lava_noise(pos * 0.018);
	vec3 crust = mix(vec3(0.008, 0.006, 0.005), vec3(0.028, 0.01, 0.007), rock);
	vec3 hot = lava_temperature(heat);
	float glow = smoothstep(0.22, 0.92, heat);
	float core = smoothstep(0.72, 1.0, heat);
	albedo = mix(crust, hot, glow * 0.55);
	// Matte enough that the clustered lava lights skip a sharp specular lobe.
	roughness = mix(0.94, 0.58, glow);
	specular = mix(0.04, 0.15, glow);
	emission = hot * (glow * 2.4 + core * 2.8);
}

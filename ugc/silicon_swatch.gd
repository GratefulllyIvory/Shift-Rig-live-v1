extends RefCounted

# Silicon surfaces are procedural shaders. Copy needs a picture of that look.
# The bake stays on the CPU. Reading the GPU texture array drops the D3D12 device.

const SIZE := 64

static var _cache: Dictionary = {}


static func from_material(mat: Material) -> Image:
	if not mat is ShaderMaterial:
		return null
	var shader_mat := mat as ShaderMaterial
	var file := _shader_file(shader_mat)
	if file == "silicon_glass.gdshader":
		return _stored("glass", _glass())
	if file == "silicon_metal.gdshader":
		return _stored("metal", _metal())
	if file == "silicon_slab.gdshader" or file == "silicon_neon_strip.gdshader":
		return _stored("ramp", _ramp())
	if file == "silicon_rune_card.gdshader" or file == "silicon_hex.gdshader":
		return _stored("rune_ground", _rune_ground(Color(0.35, 0.95, 1.0)))
	if file == "silicon_silver.gdshader":
		return _stored("silver", _fill(Color(0.73, 0.76, 0.8)))
	if file == "silicon_rune.gdshader":
		var tint := _rune_color(shader_mat)
		var key := "rune:%d:%d:%d" % [
			clampi(int(round(tint.r * 255.0)), 0, 255),
			clampi(int(round(tint.g * 255.0)), 0, 255),
			clampi(int(round(tint.b * 255.0)), 0, 255),
		]
		return _stored(key, _rune_ground(tint))
	return null


# Terrain asset names on The Silicon Underground. Black is the bare deck.
# Neon is the rune print. Both source images are flat fills, so the copy
# uses the same pictures as the floor meshes.
static func for_ground(asset_name: String) -> Image:
	var key := asset_name.to_lower()
	if key == "neon" or key.contains("rune"):
		return _stored("rune_ground", _rune_ground(Color(0.35, 0.95, 1.0)))
	if key == "black" or key.contains("metal"):
		return _stored("metal", _metal())
	return null


static func _shader_file(mat: ShaderMaterial) -> String:
	var shader := mat.shader
	if shader == null:
		return ""
	return shader.resource_path.get_file()


static func _rune_color(mat: ShaderMaterial) -> Color:
	var value = mat.get_shader_parameter("rune_color")
	if value is Color:
		return value
	if value is Vector3:
		var rgb: Vector3 = value
		return Color(rgb.x, rgb.y, rgb.z)
	return Color(1.0, 0.86, 0.2)


static func _stored(key: String, image: Image) -> Image:
	if _cache.has(key):
		var cached = _cache[key]
		if cached is Image:
			return (cached as Image).duplicate() as Image
	if image == null:
		return null
	_cache[key] = image
	return image.duplicate() as Image


static func _glass() -> Image:
	var image := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	for y in SIZE:
		for x in SIZE:
			var u := (float(x) + 0.5) / float(SIZE) * 2.0 - 1.0
			var v := (float(y) + 0.5) / float(SIZE) * 2.0 - 1.0
			var edge := maxf(absf(u), absf(v))
			var rim := _fade(0.62, 0.94, edge)
			var frame := _fade(0.86, 0.95, edge) * (1.0 - _fade(0.95, 1.0, edge))
			var rgb := Color(0.62, 0.84, 0.94).lerp(Color(0.86, 0.94, 0.98), 1.0 - rim * 0.45)
			rgb = rgb.lerp(Color(0.72, 0.94, 1.0), frame)
			var alpha := lerpf(0.42, 0.78, maxf(rim, frame))
			image.set_pixel(x, y, Color(rgb.r, rgb.g, rgb.b, alpha))
	return image


static func _metal() -> Image:
	var image := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	var black := Color(0.05, 0.055, 0.065)
	var panel := Color(0.1, 0.11, 0.13)
	var silver := Color(0.62, 0.66, 0.7)
	var last := float(SIZE - 1)
	for y in SIZE:
		for x in SIZE:
			var u := float(x) / last
			var v := float(y) / last
			var seam := minf(minf(u, v), minf(1.0 - u, 1.0 - v))
			var trim := 1.0 - _fade(0.04, 0.1, seam)
			var gx := absf(fmod(u * 2.0, 1.0) - 0.5)
			var gy := absf(fmod(v * 2.0, 1.0) - 0.5)
			var line := _fade(0.42, 0.5, maxf(gx, gy))
			var rgb := black.lerp(panel, line * (1.0 - trim))
			rgb = rgb.lerp(silver, trim * 0.62)
			image.set_pixel(x, y, Color(rgb.r, rgb.g, rgb.b, 1.0))
	return image


static func _ramp() -> Image:
	var image := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	var dark := Color(0.045, 0.05, 0.06)
	var lane := Color(0.12, 0.13, 0.15)
	var neon := Color(0.55, 0.95, 1.0)
	for y in SIZE:
		for x in SIZE:
			var u := float(x) / float(SIZE)
			var band := _fade(0.4, 0.5, absf(fmod(u * 4.0, 1.0) - 0.5))
			var across := absf((float(x) + 0.5) / float(SIZE) - 0.5)
			var core := 1.0 - _fade(0.03, 0.07, across)
			var rgb := dark.lerp(lane, band)
			rgb = rgb.lerp(neon, core)
			image.set_pixel(x, y, Color(rgb.r, rgb.g, rgb.b, 1.0))
	return image


static func _rune_ground(accent: Color) -> Image:
	var image := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	var field := Color(0.045, 0.05, 0.058)
	for y in SIZE:
		for x in SIZE:
			var p := Vector2(
				(float(x) + 0.5) / float(SIZE) * 2.0 - 1.0,
				(float(y) + 0.5) / float(SIZE) * 2.0 - 1.0
			)
			var mark := _badge_mask(p)
			var rgb := field.lerp(accent, mark)
			image.set_pixel(x, y, Color(rgb.r, rgb.g, rgb.b, 1.0))
	return image


static func _fill(color: Color) -> Image:
	var image := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	image.fill(Color(color.r, color.g, color.b, 1.0))
	return image


static func _badge_mask(p: Vector2) -> float:
	var dist := _hex_dist(p, 0.72)
	var border := 1.0 - _fade(0.04, 0.09, absf(dist))
	var inside := 1.0 - _fade(0.0, 0.03, dist)
	var spoke := 0.0
	for index in 3:
		var ang := float(index) * TAU / 3.0
		var q := Vector2(
			cos(ang) * p.x + sin(ang) * p.y,
			-sin(ang) * p.x + cos(ang) * p.y
		)
		var line := (1.0 - _fade(0.028, 0.07, absf(q.x))) * (1.0 - _fade(0.04, 0.46, absf(q.y)))
		spoke = maxf(spoke, line)
	var core := 1.0 - _fade(0.05, 0.12, p.length())
	return clampf(maxf(border, maxf(spoke, core) * clampf(inside, 0.0, 1.0)), 0.0, 1.0)


static func _hex_dist(point: Vector2, radius: float) -> float:
	var px := absf(point.x)
	var py := absf(point.y)
	var kx := -0.866025404
	var ky := 0.5
	var kz := 0.577350269
	var dot := kx * px + ky * py
	if dot < 0.0:
		px -= 2.0 * dot * kx
		py -= 2.0 * dot * ky
	px -= clampf(px, -kz * radius, kz * radius)
	py -= radius
	return Vector2(px, py).length() * signf(py)


static func _fade(edge0: float, edge1: float, value: float) -> float:
	var t := clampf((value - edge0) / maxf(edge1 - edge0, 0.0001), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)

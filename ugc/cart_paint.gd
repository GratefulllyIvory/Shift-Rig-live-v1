@tool
extends RefCounted

# The cart body has no UVs, so each triangle is projected onto the same six
# atlas cells the boxes use. A tire is round: those cells crush the crown,
# so a wheel is unwrapped around its axle instead. The tread, including the
# top, is one continuous chart.

const TEX := 256
const _SiliconSwatch := preload("res://ugc/silicon_swatch.gd")
# The circle sits on the upper notch. Stretch is shifted up by one notch:
# the top is twice as wide, the middle notch is twice as tall, the lower
# notch is three times as tall, and the bottom is four times as tall.
const BRUSH_SHAPE_CIRCLE := 0.75
const BRUSH_SHAPE_FULL := 3.0
const CELL_ORIGIN: Array[Vector2i] = [
	Vector2i(0, 0), Vector2i(85, 0), Vector2i(170, 0),
	Vector2i(0, 128), Vector2i(85, 128), Vector2i(170, 128),
]
const CELL_SIZE: Array[Vector2i] = [
	Vector2i(85, 128), Vector2i(85, 128), Vector2i(86, 128),
	Vector2i(85, 128), Vector2i(85, 128), Vector2i(86, 128),
]
const _NORMALS: Array[Vector3] = [
	Vector3(1, 0, 0), Vector3(-1, 0, 0),
	Vector3(0, 1, 0), Vector3(0, -1, 0),
	Vector3(0, 0, 1), Vector3(0, 0, -1),
]
const _TANGENTS: Array[Vector3] = [
	Vector3(0, 0, -1), Vector3(0, 0, 1),
	Vector3(1, 0, 0), Vector3(1, 0, 0),
	Vector3(1, 0, 0), Vector3(-1, 0, 0),
]
const _BITANGENTS: Array[Vector3] = [
	Vector3(0, 1, 0), Vector3(0, 1, 0),
	Vector3(0, 0, -1), Vector3(0, 0, 1),
	Vector3(0, 1, 0), Vector3(0, 1, 0),
]
const _MAX_TRIS := 20000
# Tread occupies the top of the texture. The two sidewalls split the strip below it.
const _TREAD_V := 184

static func cart_of(node: Node) -> Node:
	var current := node
	while current:
		if current.has_method("ugc_mount"):
			return current
		current = current.get_parent()
	return null


static func ray(cart: Node, from: Vector3, dir: Vector3, max_distance: float = 200.0) -> Dictionary:
	if cart == null or not is_instance_valid(cart):
		return {}
	if dir.length_squared() < 0.0000001:
		return {}
	var state := {
		"distance": max_distance,
		"mesh": null,
		"point": Vector3.ZERO,
		"uv": Vector2.ZERO,
		"face": -1,
	}
	_walk_ray(cart, cart, from, dir.normalized(), state)
	if state.mesh == null:
		return {}
	return {
		"mesh": state.mesh,
		"point": state.point,
		"uv": state.uv,
		"face": state.face,
		"distance": state.distance,
	}


static func paint(cart: Node, from: Vector3, dir: Vector3, color: Color, radius: float, erase: bool, aspect: float = 0.75) -> bool:
	var hit := ray(cart, from, dir)
	if hit.is_empty():
		return false
	return paint_hit(hit, color, radius, erase, aspect)


static func paint_hit(hit: Dictionary, color: Color, radius: float, erase: bool, aspect: float = 0.75) -> bool:
	var mesh_instance := hit.get("mesh") as MeshInstance3D
	if mesh_instance == null or int(hit.get("face", -1)) < 0:
		return false
	if not _ensure(mesh_instance):
		return false
	_stamp(mesh_instance, hit.uv, radius, erase, color, aspect)
	_mark_cart_dirty(mesh_instance)
	return true


static func brush_reach(radius: float, aspect: float) -> Vector2:
	var brush := maxf(radius, 0.5)
	var t := clampf(aspect, 0.0, 1.0)
	var amount := absf(t - BRUSH_SHAPE_CIRCLE) / 0.5
	var scale := 1.0 + amount * (BRUSH_SHAPE_FULL - 1.0)
	if t >= BRUSH_SHAPE_CIRCLE:
		return Vector2(brush * scale, brush)
	return Vector2(brush, brush * scale)


static func snap_brush_shape(value: float) -> float:
	var shaped := clampf(value, 0.0, 1.0)
	for mark in [0.25, 0.5, 0.75]:
		if absf(shaped - mark) <= 0.04:
			return mark
	return shaped


static func brush_falloff(delta: Vector2, reach: Vector2) -> float:
	var nx := delta.x / maxf(reach.x, 0.001)
	var ny := delta.y / maxf(reach.y, 0.001)
	return sqrt(nx * nx + ny * ny)


# An albedo stored as an Image, or as an ImageTexture around one, is the
# picture to copy. Imported texture files stay on the texture path.
static func image_from_source(value) -> Image:
	if value is Image:
		return _plain_image(value as Image)
	if value is ImageTexture:
		var texture := value as ImageTexture
		var image: Image = texture.get_image()
		if image == null or image.is_empty():
			var stored = texture.get("image")
			if stored is Image:
				image = stored as Image
		return _plain_image(image)
	if value is Texture2D:
		return _plain_image((value as Texture2D).get_image())
	return null


static func embedded_albedo(mat: Material) -> Image:
	if mat == null:
		return null
	if mat is BaseMaterial3D:
		var tex = (mat as BaseMaterial3D).albedo_texture
		if tex is Image or tex is ImageTexture:
			return image_from_source(tex)
	if mat is ShaderMaterial:
		var shader := mat as ShaderMaterial
		for param in ["albedo_texture", "texture_albedo", "albedo_image", "image"]:
			var value = shader.get_shader_parameter(param)
			if value is Image or value is ImageTexture:
				return image_from_source(value)
	return null


static func embedded_albedo_on(mesh: MeshInstance3D) -> Image:
	if mesh == null:
		return null
	var found: Image = embedded_albedo(mesh.material_override)
	if found:
		return found
	var surfaces := 0
	if mesh.mesh:
		surfaces = mesh.mesh.get_surface_count()
	for index in surfaces:
		found = embedded_albedo(mesh.get_surface_override_material(index))
		if found:
			return found
		found = embedded_albedo(mesh.mesh.surface_get_material(index))
		if found:
			return found
	return null


# A saved paint atlas uses these settings. It is not a texture the user assigned.
static func is_saved_paint(mat: Material) -> bool:
	if not (mat is StandardMaterial3D):
		return false
	var standard: StandardMaterial3D = mat as StandardMaterial3D
	if standard.cull_mode != BaseMaterial3D.CULL_DISABLED:
		return false
	if absf(standard.roughness - 0.82) > 0.001:
		return false
	if standard.texture_filter != BaseMaterial3D.TEXTURE_FILTER_LINEAR:
		return false
	return standard.albedo_texture is ImageTexture


# Shallow copy. The triangle keeps its own material, so editing it does not
# change a UGC box that still uses the original resource.
static func unique_display(source: Material) -> Material:
	if source == null:
		return null
	var copied: Material = source.duplicate() as Material
	if copied is BaseMaterial3D:
		var base: BaseMaterial3D = copied as BaseMaterial3D
		base.cull_mode = BaseMaterial3D.CULL_DISABLED
		# Vertex color multiplies the albedo. A black channel hides the texture.
		base.vertex_color_use_as_albedo = false
		# Full metal at the default rough finish has no diffuse, so the albedo
		# reads as black. A shiny metal (lower roughness) keeps its setting.
		if base.albedo_texture != null and base.metallic >= 0.99 and base.roughness >= 0.99:
			base.metallic = 0.0
	return copied


# The surface texture is what the mesh draws. A saved paint material in
# material_override does not hide it. The result is unique to this mesh.
static func authored_material(mesh: MeshInstance3D, generated: Material) -> Material:
	if mesh == null:
		return null
	var override: Material = mesh.material_override
	if is_saved_paint(override):
		override = null
	if _is_user_material(override, generated):
		return override
	return surface_material(mesh, generated)


static func surface_material(mesh: MeshInstance3D, generated: Material) -> Material:
	if mesh == null:
		return null
	var count := 0
	if mesh.mesh != null:
		count = mesh.mesh.get_surface_count()
	for index in count:
		var surface_mat: Material = mesh.get_surface_override_material(index)
		if _is_user_material(surface_mat, generated):
			return surface_mat
	if mesh.mesh == null:
		return null
	for index in count:
		var mesh_mat: Material = mesh.mesh.surface_get_material(index)
		if _is_user_material(mesh_mat, generated):
			return mesh_mat
	return null


static func _is_user_material(mat: Material, generated: Material) -> bool:
	return mat != null and mat != generated


static func albedo_image(mat: Material) -> Image:
	if mat == null:
		return null
	if mat is BaseMaterial3D:
		return image_from_source((mat as BaseMaterial3D).albedo_texture)
	if mat is ShaderMaterial:
		var shader: ShaderMaterial = mat as ShaderMaterial
		for param in ["albedo_texture", "texture_albedo", "albedo_image", "image"]:
			var image: Image = image_from_source(shader.get_shader_parameter(param))
			if image != null:
				return image
	return null


# The picture copy should store: the albedo texture tinted by albedo_color,
# or a flat image of that color when the material has no texture.
# Silicon shaders have no albedo slot, so the copy bakes the look they draw.
static func material_image(mat: Material) -> Image:
	if mat == null:
		return null
	if mat is BaseMaterial3D:
		var base: BaseMaterial3D = mat as BaseMaterial3D
		var image: Image = image_from_source(base.albedo_texture)
		if image == null:
			return _filled_image(base.albedo_color)
		return _tint_image(image, base.albedo_color)
	var picture: Image = albedo_image(mat)
	if picture != null:
		return picture
	return _SiliconSwatch.from_material(mat)


static func has_clear_alpha(image: Image) -> bool:
	if image == null or image.is_empty():
		return false
	var samples := 0
	var clear := 0
	var step_x := maxi(int(image.get_width() / 8), 1)
	var step_y := maxi(int(image.get_height() / 8), 1)
	var y := 0
	while y < image.get_height():
		var x := 0
		while x < image.get_width():
			samples += 1
			if image.get_pixel(x, y).a < 0.92:
				clear += 1
			x += step_x
		y += step_y
	return samples > 0 and clear * 2 >= samples


static func _apply_alpha(mat: BaseMaterial3D, image: Image) -> void:
	if mat == null:
		return
	if has_clear_alpha(image):
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	else:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED


static func _filled_image(color: Color) -> Image:
	var image := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	image.fill(color)
	return image


static func _tint_image(image: Image, color: Color) -> Image:
	if image == null:
		return null
	if color.r >= 0.999 and color.g >= 0.999 and color.b >= 0.999 and color.a >= 0.999:
		return image
	var tinted: Image = image.duplicate() as Image
	if tinted == null:
		return image
	if tinted.get_width() > 256 or tinted.get_height() > 256:
		tinted.resize(256, 256, Image.INTERPOLATE_LANCZOS)
	for y in tinted.get_height():
		for x in tinted.get_width():
			var pixel: Color = tinted.get_pixel(x, y)
			tinted.set_pixel(x, y, Color(pixel.r * color.r, pixel.g * color.g, pixel.b * color.b, pixel.a * color.a))
	return tinted


static func _plain_image(source: Image) -> Image:
	if source == null or source.is_empty():
		return null
	var image: Image = source.duplicate() as Image
	if image == null or image.is_empty():
		return null
	if image.is_compressed():
		if image.decompress() != OK:
			return null
	if image.has_mipmaps():
		image.clear_mipmaps()
	if image.get_format() != Image.FORMAT_RGBA8:
		image.convert(Image.FORMAT_RGBA8)
	return image


static func copy_object(mesh_instance: MeshInstance3D) -> Image:
	if mesh_instance == null:
		return null
	if mesh_instance is EditablePrimitive:
		var edited := (mesh_instance as EditablePrimitive).copy_image()
		return edited.duplicate() if edited else null
	if mesh_instance is UGCBox:
		var boxed := (mesh_instance as UGCBox).copy_image()
		return boxed.duplicate() if boxed else null
	if mesh_instance.get_meta("cart_paint_ready", false):
		var image: Image = mesh_instance.get_meta("paint_image")
		return image.duplicate() if image else null
	return null


static func apply_image(mesh_instance: MeshInstance3D, source: Image) -> bool:
	if mesh_instance == null or source == null or source.is_empty():
		return false
	if mesh_instance is EditablePrimitive or mesh_instance is UGCBox:
		return false
	if not _ensure(mesh_instance):
		return false
	var image: Image = mesh_instance.get_meta("paint_image")
	var eraser: Image = mesh_instance.get_meta("paint_eraser")
	if image == null or eraser == null:
		return false
	var fitted := _fit_image(source)
	if str(mesh_instance.get_meta("cart_paint_wrap", "atlas")) == "cylinder":
		var full := fitted.duplicate()
		full.resize(TEX, TEX, Image.INTERPOLATE_BILINEAR)
		var whole := Rect2i(Vector2i.ZERO, Vector2i(TEX, TEX))
		image.blit_rect(full, whole, Vector2i.ZERO)
		eraser.blit_rect(full, whole, Vector2i.ZERO)
	else:
		for cell in CELL_ORIGIN.size():
			var patch := fitted.duplicate()
			patch.resize(CELL_SIZE[cell].x, CELL_SIZE[cell].y, Image.INTERPOLATE_BILINEAR)
			var target := Rect2i(Vector2i.ZERO, CELL_SIZE[cell])
			image.blit_rect(patch, target, CELL_ORIGIN[cell])
			eraser.blit_rect(patch, target, CELL_ORIGIN[cell])
	var texture: ImageTexture = mesh_instance.get_meta("paint_texture")
	if texture:
		texture.update(image)
	var shown: Material = mesh_instance.material_override
	if shown is BaseMaterial3D:
		_apply_alpha(shown as BaseMaterial3D, image)
	_mark_cart_dirty(mesh_instance)
	return true


static func apply_to_tree(node: Node, source: Image) -> int:
	if node == null or source == null or source.is_empty():
		return 0
	var count := _apply_node(node, source)
	for child in node.get_children():
		# Wheels hang under the body mesh, and each one keeps its own paste.
		if skip_paste_child(node, child):
			continue
		count += apply_to_tree(child, source)
	return count


static func skip_paste_child(parent: Node, child: Node) -> bool:
	if _paste_skip(child):
		return true
	return _is_wheel_node(child) and not _is_wheel_node(parent)


static func mesh_snapshot(mesh_instance: MeshInstance3D) -> Dictionary:
	if mesh_instance == null or not mesh_instance.get_meta("cart_paint_ready", false):
		return {"ready": false}
	var image: Image = mesh_instance.get_meta("paint_image")
	var eraser: Image = mesh_instance.get_meta("paint_eraser")
	return {
		"ready": true,
		"paint": image.save_png_to_buffer() if image else PackedByteArray(),
		"eraser": eraser.save_png_to_buffer() if eraser else PackedByteArray(),
	}


static func apply_mesh_snapshot(mesh_instance: MeshInstance3D, data: Dictionary) -> void:
	if mesh_instance == null:
		return
	if not data.get("ready", false):
		_revert_mesh(mesh_instance)
		return
	var image := _image_from_png(data.get("paint", PackedByteArray()))
	if image == null:
		return
	var eraser := _image_from_png(data.get("eraser", PackedByteArray()))
	if eraser == null:
		eraser = image.duplicate()
	_apply_images(mesh_instance, image, eraser)


static func copy_face(cart: Node, from: Vector3, dir: Vector3) -> Image:
	var hit := ray(cart, from, dir)
	if hit.is_empty():
		return null
	var mesh_instance := hit.mesh as MeshInstance3D
	var face := int(hit.face)
	var rect := _cell_rect(face)
	if rect.size.x <= 0 or rect.size.y <= 0:
		return null
	if mesh_instance.get_meta("cart_paint_ready", false):
		var image: Image = mesh_instance.get_meta("paint_image")
		if image == null:
			return null
		return image.get_region(rect)
	var solid := Image.create(rect.size.x, rect.size.y, false, Image.FORMAT_RGBA8)
	solid.fill(_albedo_color(mesh_instance))
	return solid


static func fill_mesh(mesh_instance: MeshInstance3D, from: Vector3, dir: Vector3, source: Image) -> bool:
	if mesh_instance == null or source == null or source.is_empty():
		return false
	if dir.length_squared() < 0.0000001:
		return false
	var state := {
		"distance": 800.0,
		"mesh": null,
		"point": Vector3.ZERO,
		"uv": Vector2.ZERO,
		"face": -1,
	}
	_ray_mesh(mesh_instance, from, dir.normalized(), state)
	if state.mesh == null:
		return false
	return _apply_clip(mesh_instance, state.uv, source)


static func paste(cart: Node, from: Vector3, dir: Vector3, source: Image) -> bool:
	if source == null or source.is_empty():
		return false
	var hit := ray(cart, from, dir)
	if hit.is_empty():
		return false
	var mesh_instance := hit.mesh as MeshInstance3D
	if not _ensure(mesh_instance):
		return false
	_blit_cell(mesh_instance, source, int(hit.face))
	return true


static func snapshot(cart: Node) -> Dictionary:
	bake(cart)
	var paint: Dictionary = {}
	var eraser: Dictionary = {}
	if cart and "surface_paint" in cart:
		paint = (cart.surface_paint as Dictionary).duplicate(true)
	if cart and "surface_eraser" in cart:
		eraser = (cart.surface_eraser as Dictionary).duplicate(true)
	return {"paint": paint, "eraser": eraser}


static func apply_snapshot(cart: Node, data: Dictionary) -> void:
	if cart == null or not ("surface_paint" in cart):
		return
	var paint: Dictionary = data.get("paint", {})
	var eraser: Dictionary = data.get("eraser", {})
	cart.surface_paint = paint.duplicate(true)
	cart.surface_eraser = eraser.duplicate(true)
	_revert_unlisted(cart, cart)
	restore(cart)


static func restore(cart: Node) -> void:
	if cart == null or not ("surface_paint" in cart):
		return
	var paint: Dictionary = cart.surface_paint
	for key in paint.keys():
		var node := cart.get_node_or_null(str(key))
		if not node is MeshInstance3D:
			continue
		var mesh_instance := node as MeshInstance3D
		var image := _image_from_png(paint[key])
		if image == null:
			continue
		var eraser := image.duplicate()
		if cart.surface_eraser.has(key):
			var loaded := _image_from_png(cart.surface_eraser[key])
			if loaded:
				eraser = loaded
		_apply_images(mesh_instance, image, eraser)


static func bake(cart: Node) -> void:
	if cart == null or not ("surface_paint" in cart):
		return
	_bake_walk(cart, cart)


static func _walk_ray(cart: Node, node: Node, from: Vector3, dir: Vector3, state: Dictionary) -> void:
	if node != cart and _skip_node(node):
		return
	if node is MeshInstance3D and (node as MeshInstance3D).visible:
		_ray_mesh(node as MeshInstance3D, from, dir, state)
	for child in node.get_children():
		_walk_ray(cart, child, from, dir, state)


static func _ray_mesh(mesh_instance: MeshInstance3D, from: Vector3, dir: Vector3, state: Dictionary) -> void:
	if mesh_instance.mesh == null or not _ensure_cache(mesh_instance):
		return
	var inverse := mesh_instance.global_transform.affine_inverse()
	var local_from: Vector3 = inverse * from
	var local_dir: Vector3 = inverse.basis * dir
	if local_dir.length_squared() < 0.0000001:
		return
	local_dir = local_dir.normalized()
	var bounds: AABB = mesh_instance.get_meta("cart_paint_aabb")
	var body_scale := mesh_instance.global_basis.get_scale().abs()
	var min_scale := minf(body_scale.x, minf(body_scale.y, body_scale.z))
	var local_limit := float(state.distance) / maxf(min_scale, 0.0001) + bounds.size.length()
	if not _ray_hits_aabb(local_from, local_dir, bounds, local_limit):
		return
	var tris: PackedVector3Array = mesh_instance.get_meta("cart_paint_tris")
	var face_ids: PackedInt32Array = mesh_instance.get_meta("cart_paint_faces")
	var count := tris.size() / 3
	var best := float(state.distance)
	var best_point := Vector3.ZERO
	var best_local := Vector3.ZERO
	var best_face := -1
	var best_tri := -1
	for tri_index in count:
		var a := tris[tri_index * 3]
		var b := tris[tri_index * 3 + 1]
		var c := tris[tri_index * 3 + 2]
		var hit = Geometry3D.ray_intersects_triangle(local_from, local_dir, a, b, c)
		if hit == null:
			continue
		var world_hit: Vector3 = mesh_instance.global_transform * hit
		var travel := world_hit - from
		if travel.dot(dir) < 0.0:
			continue
		var distance := travel.length()
		if distance < best:
			best = distance
			best_point = world_hit
			best_local = hit
			best_face = face_ids[tri_index]
			best_tri = tri_index
	if best_face < 0:
		return
	state.distance = best
	state.mesh = mesh_instance
	state.point = best_point
	state.face = best_face
	state.uv = _interpolate_uv(mesh_instance, best_tri, best_local, tris)


static func _ensure_cache(mesh_instance: MeshInstance3D) -> bool:
	if mesh_instance.has_meta("cart_paint_tris") and mesh_instance.has_meta("cart_paint_uvs"):
		return true
	_clear_cache(mesh_instance)
	var source := mesh_instance.mesh
	if source == null:
		return false
	var tris := PackedVector3Array()
	var norms := PackedVector3Array()
	var faces := PackedInt32Array()
	var bounds := AABB()
	var have_bounds := false
	for surface_index in source.get_surface_count():
		var arrays: Array = source.surface_get_arrays(surface_index)
		var raw_vertices = arrays[Mesh.ARRAY_VERTEX]
		if not raw_vertices is PackedVector3Array:
			continue
		var vertices: PackedVector3Array = raw_vertices
		if vertices.is_empty():
			continue
		var raw_indices = arrays[Mesh.ARRAY_INDEX]
		var indexed := raw_indices is PackedInt32Array and not (raw_indices as PackedInt32Array).is_empty()
		var indices := PackedInt32Array()
		if indexed:
			indices = raw_indices
		var tri_count := indices.size() / 3 if indexed else vertices.size() / 3
		if tri_count <= 0 or tri_count > _MAX_TRIS:
			continue
		var raw_normals = arrays[Mesh.ARRAY_NORMAL]
		var shaded := raw_normals is PackedVector3Array and (raw_normals as PackedVector3Array).size() == vertices.size()
		var shade := PackedVector3Array()
		if shaded:
			shade = raw_normals
		for tri_index in tri_count:
			var i0 := tri_index * 3
			var i1 := i0 + 1
			var i2 := i0 + 2
			if indexed:
				i0 = indices[tri_index * 3]
				i1 = indices[tri_index * 3 + 1]
				i2 = indices[tri_index * 3 + 2]
			if i0 < 0 or i1 < 0 or i2 < 0 or i0 >= vertices.size() or i1 >= vertices.size() or i2 >= vertices.size():
				continue
			var corner_a := vertices[i0]
			var corner_b := vertices[i1]
			var corner_c := vertices[i2]
			var geo := (corner_b - corner_a).cross(corner_c - corner_a)
			var n0 := geo
			var n1 := geo
			var n2 := geo
			if shaded:
				n0 = shade[i0]
				n1 = shade[i1]
				n2 = shade[i2]
				if geo.dot(n0 + n1 + n2) < 0.0:
					geo = -geo
			if geo.length_squared() < 0.0000000001:
				continue
			if not shaded:
				var outward := geo.normalized()
				n0 = outward
				n1 = outward
				n2 = outward
			tris.append(corner_a)
			tris.append(corner_b)
			tris.append(corner_c)
			norms.append(n0)
			norms.append(n1)
			norms.append(n2)
			faces.append(_face_of_normal(geo))
			if not have_bounds:
				bounds = AABB(corner_a, Vector3.ZERO)
				have_bounds = true
			bounds = bounds.expand(corner_a)
			bounds = bounds.expand(corner_b)
			bounds = bounds.expand(corner_c)
	if tris.is_empty():
		return false
	var wrap := "cylinder" if _round_mesh(bounds) else "atlas"
	var uvs := _build_uvs(tris, faces, bounds, wrap)
	mesh_instance.set_meta("cart_paint_tris", tris)
	mesh_instance.set_meta("cart_paint_norms", norms)
	mesh_instance.set_meta("cart_paint_faces", faces)
	mesh_instance.set_meta("cart_paint_aabb", bounds)
	mesh_instance.set_meta("cart_paint_uvs", uvs)
	mesh_instance.set_meta("cart_paint_wrap", wrap)
	return true


static func _ensure(mesh_instance: MeshInstance3D) -> bool:
	if mesh_instance.get_meta("cart_paint_ready", false):
		return true
	var color := _albedo_color(mesh_instance)
	mesh_instance.set_meta("paint_albedo", color)
	var image := Image.create(TEX, TEX, false, Image.FORMAT_RGBA8)
	image.fill(color)
	return _prepare_mesh(mesh_instance, image, image.duplicate())


static func _prepare_mesh(mesh_instance: MeshInstance3D, image: Image, eraser: Image) -> bool:
	if not _ensure_cache(mesh_instance):
		return false
	var painted := _build_painted_mesh(mesh_instance)
	if painted == null:
		return false
	var texture := ImageTexture.create_from_image(image)
	var mat := _clone_material(mesh_instance)
	mat.albedo_texture = texture
	_apply_alpha(mat, image)
	mesh_instance.set_meta("cart_paint_source", mesh_instance.mesh)
	mesh_instance.set_meta("cart_paint_override", mesh_instance.material_override)
	mesh_instance.set_meta("paint_image", image)
	mesh_instance.set_meta("paint_eraser", eraser)
	mesh_instance.set_meta("paint_texture", texture)
	mesh_instance.set_meta("cart_paint_ready", true)
	mesh_instance.mesh = painted
	mesh_instance.material_override = mat
	return true


static func _apply_images(mesh_instance: MeshInstance3D, image: Image, eraser: Image) -> void:
	if not mesh_instance.get_meta("cart_paint_ready", false):
		if not mesh_instance.has_meta("paint_albedo"):
			mesh_instance.set_meta("paint_albedo", _albedo_color(mesh_instance))
		_prepare_mesh(mesh_instance, image, eraser)
		return
	mesh_instance.set_meta("paint_image", image)
	mesh_instance.set_meta("paint_eraser", eraser)
	var texture: ImageTexture = mesh_instance.get_meta("paint_texture")
	if texture:
		texture.set_image(image)
	var shown: Material = mesh_instance.material_override
	if shown is BaseMaterial3D:
		_apply_alpha(shown as BaseMaterial3D, image)


static func _build_painted_mesh(mesh_instance: MeshInstance3D) -> ArrayMesh:
	var tris: PackedVector3Array = mesh_instance.get_meta("cart_paint_tris")
	var norms: PackedVector3Array = mesh_instance.get_meta("cart_paint_norms")
	var uvs: PackedVector2Array = mesh_instance.get_meta("cart_paint_uvs")
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = tris
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	var painted := ArrayMesh.new()
	painted.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return painted


static func _revert_unlisted(cart: Node, node: Node) -> void:
	if node != cart and _skip_node(node):
		return
	if node is MeshInstance3D:
		var mesh_instance := node as MeshInstance3D
		if mesh_instance.get_meta("cart_paint_ready", false):
			var key := str(cart.get_path_to(mesh_instance))
			if not (cart.surface_paint as Dictionary).has(key):
				_revert_mesh(mesh_instance)
	for child in node.get_children():
		_revert_unlisted(cart, child)


static func _revert_mesh(mesh_instance: MeshInstance3D) -> void:
	if not mesh_instance.get_meta("cart_paint_ready", false):
		return
	var source = mesh_instance.get_meta("cart_paint_source")
	if source is Mesh:
		mesh_instance.mesh = source
	var previous = mesh_instance.get_meta("cart_paint_override")
	mesh_instance.material_override = previous if previous is Material else null
	mesh_instance.remove_meta("cart_paint_ready")
	mesh_instance.remove_meta("cart_paint_source")
	mesh_instance.remove_meta("cart_paint_override")
	mesh_instance.remove_meta("paint_image")
	mesh_instance.remove_meta("paint_eraser")
	mesh_instance.remove_meta("paint_texture")
	_clear_cache(mesh_instance)


static func _bake_walk(cart: Node, node: Node) -> void:
	if node != cart and _skip_node(node):
		return
	if node is MeshInstance3D and (node as MeshInstance3D).get_meta("cart_paint_ready", false):
		var mesh_instance := node as MeshInstance3D
		var key := str(cart.get_path_to(mesh_instance))
		var image: Image = mesh_instance.get_meta("paint_image")
		var eraser: Image = mesh_instance.get_meta("paint_eraser")
		if image:
			cart.surface_paint[key] = image.save_png_to_buffer()
		if eraser:
			cart.surface_eraser[key] = eraser.save_png_to_buffer()
	for child in node.get_children():
		_bake_walk(cart, child)


static func _stamp(mesh_instance: MeshInstance3D, uv: Vector2, radius: float, erase: bool, color: Color, aspect: float = 0.75) -> void:
	var image: Image = mesh_instance.get_meta("paint_image")
	var eraser: Image = mesh_instance.get_meta("paint_eraser")
	if image == null or eraser == null:
		return
	var clip := _clip_for(mesh_instance, uv)
	if clip.size.x <= 0 or clip.size.y <= 0:
		return
	var center := Vector2(clampf(uv.x, 0.0, 1.0) * TEX, clampf(uv.y, 0.0, 1.0) * TEX)
	var reach := brush_reach(radius, aspect)
	var min_x := maxi(int(floor(center.x - reach.x)), clip.position.x)
	var max_x := mini(int(ceil(center.x + reach.x)), clip.position.x + clip.size.x - 1)
	var min_y := maxi(int(floor(center.y - reach.y)), clip.position.y)
	var max_y := mini(int(ceil(center.y + reach.y)), clip.position.y + clip.size.y - 1)
	for y in range(min_y, max_y + 1):
		for x in range(min_x, max_x + 1):
			var falloff := brush_falloff(Vector2(x + 0.5 - center.x, y + 0.5 - center.y), reach)
			if falloff > 1.0:
				continue
			var src := eraser.get_pixel(x, y) if erase else color
			var dst := image.get_pixel(x, y)
			image.set_pixel(x, y, dst.lerp(src, 1.0 - falloff))
	var texture: ImageTexture = mesh_instance.get_meta("paint_texture")
	if texture:
		texture.update(image)


static func _apply_clip(mesh_instance: MeshInstance3D, uv: Vector2, source: Image) -> bool:
	if not _ensure(mesh_instance):
		return false
	var clip := _clip_for(mesh_instance, uv)
	if clip.size.x <= 0 or clip.size.y <= 0:
		return false
	var image: Image = mesh_instance.get_meta("paint_image")
	var eraser: Image = mesh_instance.get_meta("paint_eraser")
	if image == null or eraser == null:
		return false
	var fitted := _fit_image(source)
	var patch := fitted.duplicate()
	patch.resize(clip.size.x, clip.size.y, Image.INTERPOLATE_BILINEAR)
	var target := Rect2i(Vector2i.ZERO, clip.size)
	image.blend_rect(patch, target, clip.position)
	eraser.blit_rect(image, clip, clip.position)
	var texture: ImageTexture = mesh_instance.get_meta("paint_texture")
	if texture:
		texture.update(image)
	return true


static func _blit_cell(mesh_instance: MeshInstance3D, source: Image, cell: int) -> void:
	if cell < 0 or cell >= CELL_ORIGIN.size():
		return
	var image: Image = mesh_instance.get_meta("paint_image")
	var eraser: Image = mesh_instance.get_meta("paint_eraser")
	if image == null or eraser == null:
		return
	var fitted := source.duplicate()
	if fitted.is_compressed():
		fitted.decompress()
	if fitted.get_format() != Image.FORMAT_RGBA8:
		fitted.convert(Image.FORMAT_RGBA8)
	var patch := fitted.duplicate()
	patch.resize(CELL_SIZE[cell].x, CELL_SIZE[cell].y, Image.INTERPOLATE_BILINEAR)
	var target := Rect2i(Vector2i.ZERO, CELL_SIZE[cell])
	image.blit_rect(patch, target, CELL_ORIGIN[cell])
	eraser.blit_rect(patch, target, CELL_ORIGIN[cell])
	var texture: ImageTexture = mesh_instance.get_meta("paint_texture")
	if texture:
		texture.update(image)


static func _clear_cache(mesh_instance: MeshInstance3D) -> void:
	for key in ["cart_paint_tris", "cart_paint_norms", "cart_paint_faces", "cart_paint_aabb", "cart_paint_uvs", "cart_paint_wrap"]:
		if mesh_instance.has_meta(key):
			mesh_instance.remove_meta(key)


static func _apply_node(node: Node, source: Image) -> int:
	if node is EditablePrimitive:
		(node as EditablePrimitive).apply_texture(source)
		return 1
	if node is UGCBox:
		(node as UGCBox).apply_texture(source)
		return 1
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		if apply_image(node as MeshInstance3D, source):
			return 1
	return 0


static func _paste_skip(node: Node) -> bool:
	if node.name == "UGCMount" or node.name == "Handles":
		return true
	if node is Camera3D or node is CollisionShape3D:
		return true
	return false


static func _is_wheel_node(node: Node) -> bool:
	var lname := str(node.name).to_lower()
	return lname.begins_with("wheel") or lname.contains("tire")


static func _fit_image(source: Image) -> Image:
	var fitted := source.duplicate()
	if fitted.is_compressed():
		fitted.decompress()
	if fitted.get_format() != Image.FORMAT_RGBA8:
		fitted.convert(Image.FORMAT_RGBA8)
	return fitted


static func _round_mesh(bounds: AABB) -> bool:
	var size := bounds.size
	var major := maxf(size.x, maxf(size.y, size.z))
	var minor := minf(size.x, minf(size.y, size.z))
	var mid := size.x + size.y + size.z - major - minor
	if major < 0.0001:
		return false
	# A tire is round in two axes and shorter along the axle.
	return mid >= major * 0.8 and minor <= major * 0.75


static func _axle_index(bounds: AABB) -> int:
	var size := bounds.size
	if size.x <= size.y and size.x <= size.z:
		return 0
	if size.y <= size.z:
		return 1
	return 2


static func _build_uvs(tris: PackedVector3Array, faces: PackedInt32Array, bounds: AABB, wrap: String) -> PackedVector2Array:
	var uvs := PackedVector2Array()
	uvs.resize(tris.size())
	var axle := _axle_index(bounds)
	var tri_count := tris.size() / 3
	for tri in tri_count:
		var a := tris[tri * 3]
		var b := tris[tri * 3 + 1]
		var c := tris[tri * 3 + 2]
		if wrap == "cylinder":
			_write_cylinder_triangle(uvs, tri, a, b, c, bounds, axle)
		else:
			var face := faces[tri]
			uvs[tri * 3] = _atlas_uv(bounds, face, a)
			uvs[tri * 3 + 1] = _atlas_uv(bounds, face, b)
			uvs[tri * 3 + 2] = _atlas_uv(bounds, face, c)
	return uvs


static func _write_cylinder_triangle(uvs: PackedVector2Array, tri: int, a: Vector3, b: Vector3, c: Vector3, bounds: AABB, axle: int) -> void:
	var geo := (b - a).cross(c - a)
	var normal := geo.normalized() if geo.length_squared() > 0.0000001 else Vector3.UP
	var along := absf(normal[axle])
	var across := maxf(absf(normal[(axle + 1) % 3]), absf(normal[(axle + 2) % 3]))
	if along > 0.65 and along >= across:
		var cap := 1 if normal[axle] >= 0.0 else 2
		uvs[tri * 3] = _cap_uv(bounds, axle, a, cap)
		uvs[tri * 3 + 1] = _cap_uv(bounds, axle, b, cap)
		uvs[tri * 3 + 2] = _cap_uv(bounds, axle, c, cap)
		return
	var points: Array[Vector3] = [a, b, c]
	var angles := PackedFloat32Array()
	for point in points:
		angles.append(_axle_angle(bounds, axle, point))
	var lo := angles[0]
	var hi := angles[0]
	for angle in angles:
		lo = minf(lo, angle)
		hi = maxf(hi, angle)
	if hi - lo > PI:
		for index in 3:
			if angles[index] < 0.0:
				angles[index] += TAU
	for index in 3:
		var u := clampf(angles[index] / TAU + 0.5, 0.0, 1.0)
		var rel := points[index] - bounds.get_center()
		var half := maxf(bounds.size[axle] * 0.5, 0.0001)
		var t := clampf(rel[axle] / half, -1.0, 1.0)
		var v := (t + 1.0) * 0.5 * float(_TREAD_V - 1) / float(TEX)
		uvs[tri * 3 + index] = Vector2(u, v)


static func _axle_angle(bounds: AABB, axle: int, point: Vector3) -> float:
	var rel := point - bounds.get_center()
	return atan2(rel[(axle + 1) % 3], rel[(axle + 2) % 3])


static func _cap_uv(bounds: AABB, axle: int, point: Vector3, cap: int) -> Vector2:
	var rel := point - bounds.get_center()
	var ux := (axle + 1) % 3
	var uy := (axle + 2) % 3
	var u := clampf(rel[ux] / maxf(bounds.size[ux] * 0.5, 0.0001), -1.0, 1.0)
	var v := clampf(rel[uy] / maxf(bounds.size[uy] * 0.5, 0.0001), -1.0, 1.0)
	var origin_x := 0 if cap == 1 else TEX / 2
	var cap_w := TEX / 2
	var cap_h := TEX - _TREAD_V
	return Vector2(
		(float(origin_x) + (u + 1.0) * 0.5 * float(cap_w)) / float(TEX),
		(float(_TREAD_V) + (v + 1.0) * 0.5 * float(cap_h)) / float(TEX)
	)


static func _clip_for(mesh_instance: MeshInstance3D, uv: Vector2) -> Rect2i:
	if str(mesh_instance.get_meta("cart_paint_wrap", "atlas")) == "cylinder":
		return _cylinder_clip(uv)
	var cell := _cell_index_at_uv(uv)
	if cell < 0:
		return Rect2i()
	return _cell_rect(cell)


static func _cylinder_clip(uv: Vector2) -> Rect2i:
	var px := int(clampf(floor(uv.x * float(TEX)), 0.0, float(TEX - 1)))
	var py := int(clampf(floor(uv.y * float(TEX)), 0.0, float(TEX - 1)))
	if py < _TREAD_V:
		return Rect2i(0, 0, TEX, _TREAD_V)
	if px < TEX / 2:
		return Rect2i(0, _TREAD_V, TEX / 2, TEX - _TREAD_V)
	return Rect2i(TEX / 2, _TREAD_V, TEX / 2, TEX - _TREAD_V)


static func _interpolate_uv(mesh_instance: MeshInstance3D, tri_index: int, point: Vector3, tris: PackedVector3Array) -> Vector2:
	var uvs: PackedVector2Array = mesh_instance.get_meta("cart_paint_uvs")
	if uvs.is_empty() or tri_index < 0:
		return Vector2.ZERO
	var a := tris[tri_index * 3]
	var b := tris[tri_index * 3 + 1]
	var c := tris[tri_index * 3 + 2]
	var coords := _barycentric(point, a, b, c)
	return uvs[tri_index * 3] * coords.x + uvs[tri_index * 3 + 1] * coords.y + uvs[tri_index * 3 + 2] * coords.z


static func _barycentric(point: Vector3, a: Vector3, b: Vector3, c: Vector3) -> Vector3:
	var v0 := b - a
	var v1 := c - a
	var v2 := point - a
	var d00 := v0.dot(v0)
	var d01 := v0.dot(v1)
	var d11 := v1.dot(v1)
	var d20 := v2.dot(v0)
	var d21 := v2.dot(v1)
	var denom := d00 * d11 - d01 * d01
	if absf(denom) < 0.0000001:
		return Vector3(1, 0, 0)
	var coord_v := (d11 * d20 - d01 * d21) / denom
	var coord_w := (d00 * d21 - d01 * d20) / denom
	return Vector3(1.0 - coord_v - coord_w, coord_v, coord_w)


static func _face_of_normal(normal: Vector3) -> int:
	var ax := absf(normal.x)
	var ay := absf(normal.y)
	var az := absf(normal.z)
	if ax >= ay and ax >= az:
		return 0 if normal.x >= 0.0 else 1
	if ay >= az:
		return 2 if normal.y >= 0.0 else 3
	return 4 if normal.z >= 0.0 else 5


static func _atlas_uv(bounds: AABB, face: int, point: Vector3) -> Vector2:
	var center := bounds.get_center()
	var half := bounds.size * 0.5
	var rel := point - center
	var tangent := _TANGENTS[face]
	var bitangent := _BITANGENTS[face]
	var half_t := maxf(half.dot(tangent.abs()), 0.0001)
	var half_b := maxf(half.dot(bitangent.abs()), 0.0001)
	var u := clampf(rel.dot(tangent) / half_t, -1.0, 1.0)
	var v := clampf(rel.dot(bitangent) / half_b, -1.0, 1.0)
	var origin := CELL_ORIGIN[face]
	var area := CELL_SIZE[face]
	return Vector2(
		(origin.x + (u + 1.0) * 0.5 * float(area.x)) / float(TEX),
		(origin.y + (v + 1.0) * 0.5 * float(area.y)) / float(TEX)
	)


static func _cell_rect(cell: int) -> Rect2i:
	if cell < 0 or cell >= CELL_ORIGIN.size():
		return Rect2i()
	return Rect2i(CELL_ORIGIN[cell], CELL_SIZE[cell])


static func _cell_index_at_uv(uv: Vector2) -> int:
	var px := int(clampf(floor(uv.x * float(TEX)), 0.0, float(TEX - 1)))
	var py := int(clampf(floor(uv.y * float(TEX)), 0.0, float(TEX - 1)))
	for index in CELL_ORIGIN.size():
		var origin := CELL_ORIGIN[index]
		var area := CELL_SIZE[index]
		if px >= origin.x and px < origin.x + area.x and py >= origin.y and py < origin.y + area.y:
			return index
	return -1


static func _albedo_color(mesh_instance: MeshInstance3D) -> Color:
	if mesh_instance.has_meta("paint_albedo"):
		return mesh_instance.get_meta("paint_albedo")
	var mat: Material = mesh_instance.get_active_material(0)
	if mat == null:
		mat = mesh_instance.material_override
	if mat is BaseMaterial3D:
		return (mat as BaseMaterial3D).albedo_color
	return Color.WHITE


static func _clone_material(mesh_instance: MeshInstance3D) -> StandardMaterial3D:
	var active: Material = mesh_instance.get_active_material(0)
	if active == null:
		active = mesh_instance.material_override
	var mat := StandardMaterial3D.new()
	if active is StandardMaterial3D:
		mat = (active as StandardMaterial3D).duplicate() as StandardMaterial3D
	mat.albedo_color = Color.WHITE
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	return mat


static func _image_from_png(data) -> Image:
	if not data is PackedByteArray:
		return null
	var bytes: PackedByteArray = data
	if bytes.is_empty():
		return null
	var image := Image.new()
	if image.load_png_from_buffer(bytes) != OK:
		return null
	if image.get_format() != Image.FORMAT_RGBA8:
		image.convert(Image.FORMAT_RGBA8)
	return image


static func retarget(mesh_instance: MeshInstance3D) -> void:
	if mesh_instance == null:
		return
	if not mesh_instance.get_meta("cart_paint_ready", false):
		_clear_cache(mesh_instance)
		return
	var image: Image = mesh_instance.get_meta("paint_image")
	var eraser: Image = mesh_instance.get_meta("paint_eraser")
	var albedo = mesh_instance.get_meta("paint_albedo", _albedo_color(mesh_instance))
	mesh_instance.remove_meta("cart_paint_ready")
	_clear_cache(mesh_instance)
	if image == null:
		return
	if eraser == null:
		eraser = image.duplicate()
	mesh_instance.set_meta("paint_albedo", albedo)
	_prepare_mesh(mesh_instance, image, eraser)


static func _mark_cart_dirty(mesh_instance: MeshInstance3D) -> void:
	var cart := cart_of(mesh_instance)
	if cart:
		cart.set_meta("cart_paint_dirty", true)


static func _skip_node(node: Node) -> bool:
	if node.name == "UGCMount" or node.name == "Handles":
		return true
	if node is UGCBox or node is EditablePrimitive or node is Camera3D or node is CollisionShape3D:
		return true
	return false


static func _ray_hits_aabb(origin: Vector3, dir: Vector3, bounds: AABB, max_distance: float) -> bool:
	var t_min := 0.0
	var t_max := max_distance
	var box_min := bounds.position
	var box_max := bounds.end
	for axis in 3:
		var origin_axis := origin[axis]
		var dir_axis := dir[axis]
		var low := box_min[axis]
		var high := box_max[axis]
		if absf(dir_axis) < 0.0000001:
			if origin_axis < low or origin_axis > high:
				return false
			continue
		var inv := 1.0 / dir_axis
		var t1 := (low - origin_axis) * inv
		var t2 := (high - origin_axis) * inv
		if t1 > t2:
			var swap := t1
			t1 = t2
			t2 = swap
		if t1 > t_min:
			t_min = t1
		if t2 < t_max:
			t_max = t2
		if t_min > t_max:
			return false
	return true

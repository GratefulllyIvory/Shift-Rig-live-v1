class_name UGCBox
extends MeshInstance3D

const _CartPaint = preload("res://ugc/cart_paint.gd")
const TEX := 256
const INNER := 0.33
const HANDLE_LIFT := 0.012
const _EDGE := 0.0001
const _FLOOR_MARGIN := 0.0
const CELL_ORIGIN: Array[Vector2i] = [
	Vector2i(0, 0), Vector2i(85, 0), Vector2i(170, 0),
	Vector2i(0, 128), Vector2i(85, 128), Vector2i(170, 128),
]
const CELL_SIZE: Array[Vector2i] = [
	Vector2i(85, 128), Vector2i(85, 128), Vector2i(86, 128),
	Vector2i(85, 128), Vector2i(85, 128), Vector2i(86, 128),
]
const FACE_TINTS: Array[Color] = [
	Color(0.78, 0.76, 0.70),
	Color(0.66, 0.70, 0.76),
	Color(0.74, 0.78, 0.72),
	Color(0.70, 0.68, 0.64),
	Color(0.76, 0.73, 0.78),
	Color(0.68, 0.74, 0.76),
]
# Face frames. tangent × bitangent = outward normal.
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
# Godot treats clockwise triangles as front faces. This list is clockwise
# when looking along the outward normal, so the outside of the box draws.
var _tris := PackedInt32Array([
	0, 8, 1, 1, 8, 9, 1, 9, 2,
	2, 9, 3, 3, 9, 10, 3, 10, 4,
	4, 10, 5, 5, 10, 11, 5, 11, 6,
	6, 11, 7, 7, 11, 8, 7, 8, 0,
	8, 10, 9, 8, 11, 10,
])
const _UVS: Array[Vector2] = [
	Vector2(-1, -1), Vector2(0, -1), Vector2(1, -1),
	Vector2(1, 0), Vector2(1, 1), Vector2(0, 1),
	Vector2(-1, 1), Vector2(-1, 0),
	Vector2(-INNER, -INNER), Vector2(INNER, -INNER),
	Vector2(INNER, INNER), Vector2(-INNER, INNER),
]

var _mdt := MeshDataTool.new()
var _array_mesh := ArrayMesh.new()
var _material := StandardMaterial3D.new()
var _image: Image
var _eraser_image: Image
var _source_albedo: Image
var _authored: Material
var _source: Material
var _painted := false
var _promoted := false
var _texture: ImageTexture
var _body: StaticBody3D
var _shape: CollisionShape3D
var _built := false
var _paint_dirty := false
var _sync_png := PackedByteArray()
var _half := Vector3.ONE * 0.5
var _handles: Array[Dictionary] = []
var _handles_root: Node3D
var _sphere: SphereMesh
var _marker_materials: Array[StandardMaterial3D] = []

func _ready() -> void:
	setup(Vector3.ONE)
	_ignore_owning_cart()


func _enter_tree() -> void:
	call_deferred("_ignore_owning_cart")


func setup(size: Vector3 = Vector3.ONE) -> void:
	if _built:
		return
	_built = true
	name = "UGCBox"
	add_to_group("ugc_box")
	_half = size * 0.5
	_build_mesh()
	_capture_authored()
	var seeded: Image = null
	if _authored == null:
		seeded = _CartPaint.embedded_albedo_on(self)
	_image = Image.create(TEX, TEX, false, Image.FORMAT_RGBA8)
	if seeded == null:
		_paint_base()
	_eraser_image = _image.duplicate()
	_texture = ImageTexture.create_from_image(_image)
	_material.albedo_texture = _texture
	_material.roughness = 0.82
	_material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	if seeded != null and _authored == null:
		_source_albedo = seeded
		for cell in CELL_ORIGIN.size():
			_blit_cell(seeded, cell)
	mesh = _array_mesh
	_apply_display_material()
	_body = StaticBody3D.new()
	_body.name = "Collision"
	# Layer 2 stays visible to build-tool rays. Mask 0 keeps a corner that
	# is pulled down from shoving the cart or the floor.
	_body.collision_layer = 2
	_body.collision_mask = 0
	_shape = CollisionShape3D.new()
	_body.add_child(_shape)
	add_child(_body)
	if not _body.tree_exiting.is_connected(_release_cart_exception):
		_body.tree_exiting.connect(_release_cart_exception)
	_build_handles()
	commit(true)


func handle_count() -> int:
	return _handles.size()


func handle_kind(index: int) -> String:
	return String(_handles[index].kind)


func handle_position(index: int) -> Vector3:
	return _handles[index].position


func handle_direction(index: int) -> Vector3:
	return _handles[index].direction


func handle_vertex_count(index: int) -> int:
	return (_handles[index].verts as Array).size()


func first_face_in_cell(cell: int) -> int:
	for face in _mdt.get_face_count():
		if _cell_of_face(face) == cell:
			return face
	return -1


func set_handles_visible(on: bool) -> void:
	if _handles_root:
		_handles_root.visible = on


func pick_handle(origin: Vector3, direction: Vector3) -> int:
	if not _handles_root or not _handles_root.visible:
		return -1
	var dir := direction
	if dir.length_squared() < 0.0000001:
		return -1
	dir = dir.normalized()
	var world_scale := global_basis.get_scale().length() / sqrt(3.0)
	var radius := 0.03 * maxf(world_scale, 0.001)
	var best := -1
	var best_t := INF
	for index in _handles.size():
		var center: Vector3 = global_transform * (_handles[index].position as Vector3)
		var offset := origin - center
		var along := offset.dot(dir)
		var discriminant := along * along - (offset.dot(offset) - radius * radius)
		if discriminant < 0.0:
			continue
		var travel := -along - sqrt(discriminant)
		if travel < 0.0:
			travel = -along + sqrt(discriminant)
		if travel >= 0.0 and travel < best_t:
			best_t = travel
			best = index
	return best


func move_handle(index: int, distance: float) -> void:
	if index < 0 or index >= _handles.size():
		return
	var handle := _handles[index]
	var dir: Vector3 = handle.direction
	var pos: Vector3 = handle.position
	var projected := pos.dot(dir)
	var floor_bounds := _floor_distance_bounds(dir, handle.verts)
	var min_distance := maxf(0.02 - projected, floor_bounds.x)
	var max_distance := floor_bounds.y
	if min_distance > max_distance:
		return
	distance = clampf(distance, min_distance, max_distance)
	if absf(distance) < 0.0000001:
		return
	var delta := dir * distance
	pos += delta
	handle.position = pos
	var marker := handle.marker as MeshInstance3D
	if marker:
		marker.position = pos + dir * HANDLE_LIFT
	for vertex in handle.verts:
		_mdt.set_vertex(int(vertex), _mdt.get_vertex(int(vertex)) + delta)


func _ignore_owning_cart() -> void:
	if not is_inside_tree() or _body == null or not is_instance_valid(_body):
		return
	if not _body.is_inside_tree():
		return
	var body_rid := _body.get_rid()
	if not body_rid.is_valid():
		return
	var cart := _owning_cart()
	if cart == null or not is_instance_valid(cart) or not cart.is_inside_tree():
		return
	var cart_rid := cart.get_rid()
	if not cart_rid.is_valid():
		return
	PhysicsServer3D.body_add_collision_exception(body_rid, cart_rid)
	PhysicsServer3D.body_add_collision_exception(cart_rid, body_rid)


func _release_cart_exception() -> void:
	if _body == null or not is_instance_valid(_body):
		return
	var cart := _owning_cart()
	if cart == null or not is_instance_valid(cart):
		return
	var body_rid := _body.get_rid()
	var cart_rid := cart.get_rid()
	if not body_rid.is_valid() or not cart_rid.is_valid():
		return
	PhysicsServer3D.body_remove_collision_exception(body_rid, cart_rid)
	PhysicsServer3D.body_remove_collision_exception(cart_rid, body_rid)


func _owning_cart() -> CollisionObject3D:
	var node: Node = self
	while node:
		if node is CharacterBody3D:
			return node
		node = node.get_parent()
	return null


func _chassis_plane() -> Dictionary:
	if Engine.is_editor_hint():
		return {}
	var cart := _owning_cart()
	if cart == null or not cart.has_method("deck_surface"):
		return {}
	var surface: Variant = cart.call("deck_surface")
	if surface is Dictionary:
		return surface
	return {}


func _floor_distance_bounds(direction: Vector3, verts: Array) -> Vector2:
	var plane := _chassis_plane()
	if plane.is_empty():
		return Vector2(-INF, INF)
	var normal: Vector3 = plane.normal
	var origin: Vector3 = plane.point
	var slope := (global_basis * direction).dot(normal)
	var min_distance := -INF
	var max_distance := INF
	if absf(slope) < 0.0000001:
		for vertex in verts:
			var world: Vector3 = global_transform * _mdt.get_vertex(int(vertex))
			if (world - origin).dot(normal) < _FLOOR_MARGIN - 0.0005:
				return Vector2(0.0, 0.0)
		return Vector2(min_distance, max_distance)
	for vertex in verts:
		var world: Vector3 = global_transform * _mdt.get_vertex(int(vertex))
		var signed := (world - origin).dot(normal)
		var limit := (_FLOOR_MARGIN - signed) / slope
		if slope > 0.0:
			min_distance = maxf(min_distance, limit)
		else:
			max_distance = minf(max_distance, limit)
	return Vector2(min_distance, max_distance)


func nearest_face(local_point: Vector3) -> int:
	var best := -1
	var best_distance := INF
	for face in _mdt.get_face_count():
		var a := _mdt.get_vertex(_mdt.get_face_vertex(face, 0))
		var b := _mdt.get_vertex(_mdt.get_face_vertex(face, 1))
		var c := _mdt.get_vertex(_mdt.get_face_vertex(face, 2))
		var distance := _point_triangle_distance_squared(local_point, a, b, c)
		if distance < best_distance:
			best_distance = distance
			best = face
	if best_distance > 0.05:
		return -1
	return best


func face_normal(face: int) -> Vector3:
	return _face_normal(face)


func uv_on_face(face: int, local_point: Vector3) -> Vector2:
	var a := _mdt.get_vertex(_mdt.get_face_vertex(face, 0))
	var b := _mdt.get_vertex(_mdt.get_face_vertex(face, 1))
	var c := _mdt.get_vertex(_mdt.get_face_vertex(face, 2))
	var normal := (b - a).cross(c - a)
	if normal.length_squared() > 0.0000001:
		normal = normal.normalized()
		local_point = local_point - normal * (local_point - a).dot(normal)
	var coords := _barycentric(local_point, a, b, c)
	var uv_a := _mdt.get_vertex_uv(_mdt.get_face_vertex(face, 0))
	var uv_b := _mdt.get_vertex_uv(_mdt.get_face_vertex(face, 1))
	var uv_c := _mdt.get_vertex_uv(_mdt.get_face_vertex(face, 2))
	return uv_a * coords.x + uv_b * coords.y + uv_c * coords.z


func paint_at_uv(uv: Vector2, color: Color, radius: float, aspect: float = 0.75) -> void:
	_use_paint_material()
	_stamp(uv, radius, false, color, aspect)
	_paint_dirty = true


func erase_at_uv(uv: Vector2, radius: float, aspect: float = 0.75) -> void:
	_use_paint_material()
	_stamp(uv, radius, true, Color.WHITE, aspect)
	_paint_dirty = true


func apply_texture_to_face(source: Image, face: int) -> void:
	if source == null or source.is_empty() or face < 0:
		return
	var cell := _cell_of_face(face)
	if cell < 0:
		return
	_use_paint_material()
	_source_albedo = null
	_paint_cell(source, cell)
	_paint_dirty = true


func apply_texture(source: Image) -> void:
	if source == null or source.is_empty():
		return
	_use_paint_material()
	_source_albedo = null
	for cell in CELL_ORIGIN.size():
		_blit_cell(source, cell, false)
	if _texture != null and _image != null:
		_texture.update(_image)
	_paint_dirty = true


func paint_dirty() -> bool:
	return _paint_dirty or (_painted and _sync_png.is_empty())


func live_paint_png() -> PackedByteArray:
	if not _painted or _image == null:
		return PackedByteArray()
	if _paint_dirty or _sync_png.is_empty():
		_sync_png = _image.save_png_to_buffer()
		_paint_dirty = false
	return _sync_png


func apply_sync_paint(bytes: PackedByteArray) -> void:
	if bytes.is_empty() or _image == null:
		return
	var loaded := Image.new()
	if loaded.load_png_from_buffer(bytes) != OK:
		return
	if loaded.get_format() != Image.FORMAT_RGBA8:
		loaded.convert(Image.FORMAT_RGBA8)
	_image = loaded
	_eraser_image = _image.duplicate()
	if _texture == null:
		_texture = ImageTexture.create_from_image(_image)
	else:
		_texture.set_image(_image)
	if _material and _CartPaint.has_clear_alpha(_image):
		_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_painted = true
	_apply_display_material()


func control_snapshot() -> Dictionary:
	var verts := PackedVector3Array()
	for index in _mdt.get_vertex_count():
		verts.append(_mdt.get_vertex(index))
	var handles := PackedVector3Array()
	for handle in _handles:
		handles.append(handle.position as Vector3)
	var paint := PackedByteArray()
	var eraser := PackedByteArray()
	if _image:
		paint = _image.save_png_to_buffer()
	if _eraser_image:
		eraser = _eraser_image.save_png_to_buffer()
	return {
		"transform": global_transform,
		"verts": verts,
		"handles": handles,
		"paint_png": paint,
		"eraser_png": eraser,
	}


func apply_snapshot(data: Dictionary) -> void:
	if data.is_empty():
		return
	if data.has("transform"):
		global_transform = data.transform
	var verts: PackedVector3Array = data.get("verts", PackedVector3Array())
	if verts.size() == _mdt.get_vertex_count():
		for index in verts.size():
			_mdt.set_vertex(index, verts[index])
	var handles: PackedVector3Array = data.get("handles", PackedVector3Array())
	if handles.size() == _handles.size():
		for index in handles.size():
			var handle: Dictionary = _handles[index]
			var point: Vector3 = handles[index]
			handle.position = point
			var marker := handle.marker as Node3D
			if marker:
				var direction: Vector3 = handle.direction
				marker.position = point + direction * HANDLE_LIFT
	if _image and data.has("paint_png"):
		var bytes: PackedByteArray = data.paint_png
		if not bytes.is_empty():
			var image := Image.new()
			if image.load_png_from_buffer(bytes) == OK:
				if image.get_format() != Image.FORMAT_RGBA8:
					image.convert(Image.FORMAT_RGBA8)
				_image = image
				var eraser := image.duplicate()
				var eraser_bytes: PackedByteArray = data.get("eraser_png", PackedByteArray())
				if not eraser_bytes.is_empty():
					var loaded := Image.new()
					if loaded.load_png_from_buffer(eraser_bytes) == OK:
						if loaded.get_format() != Image.FORMAT_RGBA8:
							loaded.convert(Image.FORMAT_RGBA8)
						eraser = loaded
				_eraser_image = eraser
				if _texture:
					_texture.set_image(_image)
	commit(true)


func get_paint_image() -> Image:
	return _image


func copy_image() -> Image:
	if _painted and _image != null:
		return _image
	var mat: Material = _authored
	if mat == null or mat == _material:
		mat = get_active_material(0)
	if mat != null and mat != _material:
		var picture: Image = _CartPaint.material_image(mat)
		if picture:
			return picture
	if _source_albedo:
		return _source_albedo
	return _image


func commit(rebuild_collision: bool = true) -> void:
	_recalc_normals()
	_array_mesh.clear_surfaces()
	_mdt.commit_to_surface(_array_mesh)
	_apply_display_material()
	if rebuild_collision:
		update_collision()


func _capture_authored() -> void:
	var surface: Material = _CartPaint.surface_material(self, _material)
	var override: Material = material_override
	if override == _authored or override == _material or _CartPaint.is_saved_paint(override):
		override = null
	if surface == _authored or surface == _material:
		surface = null
	var found: Material = null
	# The surface slot was copied onto this shape. A new surface material
	# replaces that copy. The copy stays unique, so a shared rock file on
	# another mesh is left alone.
	if _promoted and surface != null and surface != _source:
		found = surface
	elif override != null:
		found = override
		if found != _source:
			_promoted = false
	elif _painted:
		return
	elif surface != null:
		found = surface
		_promoted = true
	else:
		return
	if found == _source and _authored != null:
		return
	_source = found
	_authored = _CartPaint.unique_display(found)
	_painted = false
	_source_albedo = null


func _apply_display_material() -> void:
	var display: Material = _material
	if not _painted and _authored != null:
		display = _authored
	if display == null:
		return
	if material_override != display:
		material_override = display
	if mesh == _array_mesh and mesh.get_surface_count() > 0 and mesh.surface_get_material(0) != display:
		mesh.surface_set_material(0, display)
	if _painted or mesh == null or mesh.get_surface_count() < 1:
		return
	if get_surface_override_material(0) != display:
		set_surface_override_material(0, display)


func _use_paint_material() -> void:
	if _authored != null and not _painted:
		var seeded: Image = _CartPaint.albedo_image(_authored)
		if seeded != null and _image != null:
			for cell in CELL_ORIGIN.size():
				_blit_cell(seeded, cell)
		elif _image != null and _authored is BaseMaterial3D:
			_fill_paint((_authored as BaseMaterial3D).albedo_color)
	_painted = true
	_source_albedo = null
	_apply_display_material()


func _fill_paint(tint: Color) -> void:
	if _image == null or _eraser_image == null:
		return
	for index in CELL_ORIGIN.size():
		var rect := Rect2i(CELL_ORIGIN[index], CELL_SIZE[index])
		_image.fill_rect(rect, tint)
		_eraser_image.fill_rect(rect, tint)
	if _texture:
		_texture.update(_image)


func update_collision() -> void:
	var faces := PackedVector3Array()
	for face in _mdt.get_face_count():
		for corner in 3:
			faces.append(_mdt.get_vertex(_mdt.get_face_vertex(face, corner)))
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	_shape.shape = shape


func set_highlighted(on: bool) -> void:
	_material.emission_enabled = on
	_material.emission = Color(0.55, 0.38, 0.14)
	_material.emission_energy_multiplier = 0.4 if on else 0.0


func vertex_positions() -> PackedVector3Array:
	var points := PackedVector3Array()
	for index in _mdt.get_vertex_count():
		points.append(_mdt.get_vertex(index))
	return points


func raw_face_cross(face: int) -> Vector3:
	var a := _mdt.get_vertex(_mdt.get_face_vertex(face, 0))
	var b := _mdt.get_vertex(_mdt.get_face_vertex(face, 1))
	var c := _mdt.get_vertex(_mdt.get_face_vertex(face, 2))
	return (b - a).cross(c - a)


func _build_mesh() -> void:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for face in _NORMALS.size():
		var points: Array[Vector3] = []
		var uvs: Array[Vector2] = []
		for uv in _UVS:
			points.append(_face_point(face, uv))
			uvs.append(_atlas_uv(face, uv))
		var normal := _NORMALS[face]
		var cursor := 0
		while cursor < _tris.size():
			for _corner in 3:
				var slot := _tris[cursor]
				surface.set_normal(normal)
				surface.set_color(Color.WHITE)
				surface.set_uv(uvs[slot])
				surface.add_vertex(points[slot])
				cursor += 1
	_array_mesh = surface.commit()
	_mdt.create_from_surface(_array_mesh, 0)
	for index in _mdt.get_vertex_count():
		_mdt.set_vertex_color(index, Color.WHITE)


func _face_point(face: int, uv: Vector2) -> Vector3:
	var normal := _NORMALS[face]
	var tangent := _TANGENTS[face]
	var bitangent := _BITANGENTS[face]
	return normal * _half.dot(normal.abs()) + tangent * (uv.x * _half.dot(tangent.abs())) + bitangent * (uv.y * _half.dot(bitangent.abs()))


func _atlas_uv(face: int, uv: Vector2) -> Vector2:
	var origin := CELL_ORIGIN[face]
	var area := CELL_SIZE[face]
	return Vector2(
		(origin.x + (uv.x + 1.0) * 0.5 * area.x) / float(TEX),
		(origin.y + (uv.y + 1.0) * 0.5 * area.y) / float(TEX)
	)


func _build_handles() -> void:
	_handles_root = Node3D.new()
	_handles_root.name = "Handles"
	_handles_root.visible = false
	add_child(_handles_root)
	_sphere = SphereMesh.new()
	_sphere.radius = 0.016
	_sphere.height = 0.032
	_sphere.radial_segments = 8
	_sphere.rings = 4
	_marker_materials = [
		_marker_material(Color(0.96, 0.82, 0.22)),
		_marker_material(Color(0.95, 0.46, 0.16)),
		_marker_material(Color(0.28, 0.72, 0.95)),
	]
	var groups := {}
	var order: Array[Vector3i] = []
	for index in _mdt.get_vertex_count():
		var point := _mdt.get_vertex(index)
		var key := _quantize(point)
		if not groups.has(key):
			groups[key] = {"position": point, "verts": [index]}
			order.append(key)
		else:
			(groups[key].verts as Array).append(index)
	for key in order:
		var group: Dictionary = groups[key]
		var point: Vector3 = group.position
		var kind := _kind_of(point)
		var direction := point.normalized() if kind != "inner" else _boundary_axis(point)
		if direction.length_squared() < 0.0000001:
			direction = Vector3.UP
		direction = direction.normalized()
		var marker := MeshInstance3D.new()
		marker.mesh = _sphere
		marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		marker.material_override = _marker_materials[_kind_index(kind)]
		marker.position = point + direction * HANDLE_LIFT
		_handles_root.add_child(marker)
		_handles.append({
			"position": point,
			"direction": direction,
			"kind": kind,
			"verts": group.verts,
			"marker": marker,
		})


func _marker_material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return material


func _kind_index(kind: String) -> int:
	if kind == "corner":
		return 0
	if kind == "edge":
		return 1
	return 2


func _kind_of(point: Vector3) -> String:
	var bounds := _boundary_count(point)
	if bounds >= 3:
		return "corner"
	if bounds == 2:
		return "edge"
	return "inner"


func _boundary_count(point: Vector3) -> int:
	var count := 0
	if absf(absf(point.x) - _half.x) <= _EDGE:
		count += 1
	if absf(absf(point.y) - _half.y) <= _EDGE:
		count += 1
	if absf(absf(point.z) - _half.z) <= _EDGE:
		count += 1
	return count


func _boundary_axis(point: Vector3) -> Vector3:
	var direction := Vector3.ZERO
	if absf(absf(point.x) - _half.x) <= _EDGE:
		direction.x = signf(point.x)
	if absf(absf(point.y) - _half.y) <= _EDGE:
		direction.y = signf(point.y)
	if absf(absf(point.z) - _half.z) <= _EDGE:
		direction.z = signf(point.z)
	return direction


func _quantize(point: Vector3) -> Vector3i:
	return Vector3i(int(round(point.x * 10000.0)), int(round(point.y * 10000.0)), int(round(point.z * 10000.0)))


func _paint_base() -> void:
	for index in CELL_ORIGIN.size():
		_image.fill_rect(Rect2i(CELL_ORIGIN[index], CELL_SIZE[index]), FACE_TINTS[index])
		var inner := Rect2i(CELL_ORIGIN[index] + Vector2i(2, 2), CELL_SIZE[index] - Vector2i(4, 4))
		if inner.size.x > 0 and inner.size.y > 0:
			_image.fill_rect(inner, FACE_TINTS[index].lightened(0.08))


func _stamp(uv: Vector2, radius: float, erase: bool, color: Color, aspect: float = 0.75) -> void:
	if _image == null:
		return
	_source_albedo = null
	var cell := _cell_index_at_uv(uv)
	if cell < 0:
		return
	var origin := CELL_ORIGIN[cell]
	var area := CELL_SIZE[cell]
	var center := Vector2(clampf(uv.x, 0.0, 1.0) * TEX, clampf(uv.y, 0.0, 1.0) * TEX)
	var reach := _CartPaint.brush_reach(radius, aspect)
	var min_x := maxi(int(floor(center.x - reach.x)), origin.x)
	var max_x := mini(int(ceil(center.x + reach.x)), origin.x + area.x - 1)
	var min_y := maxi(int(floor(center.y - reach.y)), origin.y)
	var max_y := mini(int(ceil(center.y + reach.y)), origin.y + area.y - 1)
	for y in range(min_y, max_y + 1):
		for x in range(min_x, max_x + 1):
			var falloff := _CartPaint.brush_falloff(Vector2(x + 0.5 - center.x, y + 0.5 - center.y), reach)
			if falloff > 1.0:
				continue
			var src := _eraser_image.get_pixel(x, y) if erase else color
			var dst := _image.get_pixel(x, y)
			_image.set_pixel(x, y, dst.lerp(src, 1.0 - falloff))
	_texture.update(_image)


func _blit_cell(source: Image, cell: int, upload: bool = true) -> void:
	var patch := _fitted_patch(source, cell)
	if patch == null:
		return
	var target := Rect2i(Vector2i.ZERO, CELL_SIZE[cell])
	_image.blit_rect(patch, target, CELL_ORIGIN[cell])
	_eraser_image.blit_rect(patch, target, CELL_ORIGIN[cell])
	if upload and _texture != null:
		_texture.update(_image)


func _paint_cell(source: Image, cell: int) -> void:
	var patch := _fitted_patch(source, cell)
	if patch == null:
		return
	var rect := Rect2i(CELL_ORIGIN[cell], CELL_SIZE[cell])
	var target := Rect2i(Vector2i.ZERO, rect.size)
	_image.blend_rect(patch, target, rect.position)
	_eraser_image.blit_rect(_image, rect, rect.position)
	_texture.update(_image)


func _fitted_patch(source: Image, cell: int) -> Image:
	if source == null or source.is_empty() or cell < 0 or cell >= CELL_ORIGIN.size():
		return null
	if _image == null or _eraser_image == null or _texture == null:
		return null
	var fitted := source.duplicate()
	if fitted.is_compressed() and fitted.decompress() != OK:
		return null
	if fitted.get_format() != Image.FORMAT_RGBA8:
		fitted.convert(Image.FORMAT_RGBA8)
	if CELL_SIZE[cell].x <= 0 or CELL_SIZE[cell].y <= 0:
		return null
	fitted.resize(CELL_SIZE[cell].x, CELL_SIZE[cell].y, Image.INTERPOLATE_BILINEAR)
	return fitted


func _cell_of_face(face: int) -> int:
	if face < 0 or face >= _mdt.get_face_count():
		return -1
	var uv := Vector2.ZERO
	for corner in 3:
		uv += _mdt.get_vertex_uv(_mdt.get_face_vertex(face, corner))
	return _cell_index_at_uv(uv / 3.0)


func _cell_index_at_uv(uv: Vector2) -> int:
	var px := int(clampf(floor(uv.x * float(TEX)), 0.0, float(TEX - 1)))
	var py := int(clampf(floor(uv.y * float(TEX)), 0.0, float(TEX - 1)))
	for index in CELL_ORIGIN.size():
		var origin := CELL_ORIGIN[index]
		var area := CELL_SIZE[index]
		if px >= origin.x and px < origin.x + area.x and py >= origin.y and py < origin.y + area.y:
			return index
	return -1


func _face_normal(face: int) -> Vector3:
	var a := _mdt.get_vertex(_mdt.get_face_vertex(face, 0))
	var b := _mdt.get_vertex(_mdt.get_face_vertex(face, 1))
	var c := _mdt.get_vertex(_mdt.get_face_vertex(face, 2))
	var normal := (b - a).cross(c - a)
	if normal.length_squared() < 0.0000001:
		return Vector3.UP
	normal = normal.normalized()
	# Clockwise front faces point this cross inward. Flip it so lighting
	# faces out from the mesh center.
	var face_center := (a + b + c) / 3.0
	if normal.dot(face_center - _mesh_center()) < 0.0:
		normal = -normal
	return normal


func _mesh_center() -> Vector3:
	var total := Vector3.ZERO
	var count := _mdt.get_vertex_count()
	if count == 0:
		return Vector3.ZERO
	for index in count:
		total += _mdt.get_vertex(index)
	return total / float(count)


func _recalc_normals() -> void:
	for face in _mdt.get_face_count():
		var normal := _face_normal(face)
		for corner in 3:
			_mdt.set_vertex_normal(_mdt.get_face_vertex(face, corner), normal)


func _barycentric(point: Vector3, a: Vector3, b: Vector3, c: Vector3) -> Vector3:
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
	var v := (d11 * d20 - d01 * d21) / denom
	var w := (d00 * d21 - d01 * d20) / denom
	return Vector3(1.0 - v - w, v, w)


func _point_triangle_distance_squared(point: Vector3, a: Vector3, b: Vector3, c: Vector3) -> float:
	var normal := (b - a).cross(c - a)
	if normal.length_squared() < 0.0000001:
		return point.distance_squared_to(a)
	normal = normal.normalized()
	var projected := point - normal * (point - a).dot(normal)
	var coords := _barycentric(projected, a, b, c)
	if coords.x >= -0.001 and coords.y >= -0.001 and coords.z >= -0.001:
		return point.distance_squared_to(projected)
	var ab := _segment_distance_squared(point, a, b)
	var bc := _segment_distance_squared(point, b, c)
	var ca := _segment_distance_squared(point, c, a)
	return minf(ab, minf(bc, ca))


func _segment_distance_squared(point: Vector3, a: Vector3, b: Vector3) -> float:
	var edge := b - a
	var length_squared := edge.length_squared()
	if length_squared < 0.0000001:
		return point.distance_squared_to(a)
	var t := clampf((point - a).dot(edge) / length_squared, 0.0, 1.0)
	return point.distance_squared_to(a + edge * t)

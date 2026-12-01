@tool
class_name EditablePrimitive
extends MeshInstance3D

const _CartPaint = preload("res://ugc/cart_paint.gd")

const TEX := 256
const _FLOOR_MARGIN := 0.0
const HANDLE_LIFT := 0.012

@export var span := 0.66
@export_storage var paint_png: PackedByteArray = PackedByteArray()
@export_storage var eraser_png: PackedByteArray = PackedByteArray()

var _image: Image
var _eraser_image: Image
var _source_albedo: Image
var _authored: Material
var _source: Material
var _painted := false
var _promoted := false
var _texture: ImageTexture
var _material: StandardMaterial3D
var _mesh_res: ArrayMesh
var _body: StaticBody3D
var _shape_node: CollisionShape3D
var _handles_root: Node3D
var _handle_mesh: SphereMesh
var _built := false
var _suspend := false
var _show_handles := false
var _paint_dirty := false

var _verts := PackedVector3Array()
var _normals := PackedVector3Array()
var _uvs := PackedVector2Array()
var _indices := PackedInt32Array()
var _tri_cell := PackedInt32Array()
var _handle_kinds := PackedStringArray()
var _handle_pos := PackedVector3Array()
var _handle_dir := PackedVector3Array()
var _handle_ids := PackedInt32Array()


func _ready() -> void:
	setup(span)
	_ignore_owning_cart()


func _notification(what: int) -> void:
	if what == NOTIFICATION_EDITOR_PRE_SAVE:
		_hide_generated_from_save()
	elif what == NOTIFICATION_EDITOR_POST_SAVE:
		_show_generated_after_save()


# The generated mesh and the saved-paint material are rebuilt from corners and
# paint_png. Writing them into the map stores one image per rock in the text scene.
func _hide_generated_from_save() -> void:
	var surfaces := 0
	if mesh != null:
		surfaces = mesh.get_surface_count()
	for index in surfaces:
		var found: Material = get_surface_override_material(index)
		if _is_generated_paint(found):
			set_surface_override_material(index, null)
	if _is_generated_paint(material_override):
		material_override = null
	if mesh == _mesh_res:
		mesh = null


func _is_generated_paint(found: Material) -> bool:
	if found == null:
		return false
	if found == _material:
		return true
	return _CartPaint.is_saved_paint(found)


func _show_generated_after_save() -> void:
	if _mesh_res != null and mesh == null:
		mesh = _mesh_res
	if _built:
		_apply_display_material()


func _enter_tree() -> void:
	# The collision body enters the tree after this node, so its physics
	# rid does not exist yet. Applying the exception here makes Jolt see a null body.
	call_deferred("_ignore_owning_cart")


func setup(next_span: float = 0.66) -> void:
	if _built:
		return
	_built = true
	span = next_span
	var stock := ["", "MeshInstance3D", "EditablePrimitive", "EditableBox", "EditableTetra", "EditableSphere", "FreeformEditable", "FreeformBox", "FreeformTetra", "FreeformSphere"]
	if name.begins_with("@") or stock.has(name):
		name = _type_name()
	add_to_group("editable_primitive")
	_suspend = true
	if _needs_seed():
		_seed()
	_suspend = false
	_ensure_image()
	_rebuild()


func _type_name() -> String:
	return "Editable"


func _needs_seed() -> bool:
	return true


func _seed() -> void:
	pass


func _face_count() -> int:
	return 1


func _center_local() -> Vector3:
	return Vector3.ZERO


func _compose() -> void:
	pass


func _apply_free(_kind: String, _id: int, _delta: Vector3) -> void:
	pass


func _apply_axis(_kind: String, _id: int, _distance: float) -> void:
	pass


func _write_controls(_data: Dictionary) -> void:
	pass


func _read_controls(_data: Dictionary) -> void:
	pass


func face_count() -> int:
	return _face_count()


func handle_count() -> int:
	return _handle_kinds.size()


func handle_kind(index: int) -> String:
	return _handle_kinds[index]


func handle_position(index: int) -> Vector3:
	return _handle_pos[index]


func handle_direction(index: int) -> Vector3:
	return _handle_dir[index]


func set_handles_visible(on: bool) -> void:
	_show_handles = on
	if _handles_root:
		_handles_root.visible = on


func set_highlighted(on: bool) -> void:
	if _material == null:
		return
	_material.emission_enabled = on
	_material.emission = Color(0.55, 0.38, 0.14)
	_material.emission_energy_multiplier = 0.35 if on else 0.0


func vertex_positions() -> PackedVector3Array:
	return _verts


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


func cell_at_uv(uv: Vector2) -> int:
	return _cell_index_at_uv(uv)


func nearest_face(local_point: Vector3) -> int:
	var best := -1
	var best_distance := INF
	var triangles := _tri_cell.size()
	for face in triangles:
		var a := _verts[_indices[face * 3]]
		var b := _verts[_indices[face * 3 + 1]]
		var c := _verts[_indices[face * 3 + 2]]
		var distance := _point_triangle_distance_squared(local_point, a, b, c)
		if distance < best_distance:
			best_distance = distance
			best = face
	if best_distance > 0.08:
		return -1
	return best


func uv_on_face(face: int, local_point: Vector3) -> Vector2:
	var a := _verts[_indices[face * 3]]
	var b := _verts[_indices[face * 3 + 1]]
	var c := _verts[_indices[face * 3 + 2]]
	var normal := (b - a).cross(c - a)
	if normal.length_squared() > 0.0000001:
		normal = normal.normalized()
		local_point = local_point - normal * (local_point - a).dot(normal)
	var coords := _barycentric(local_point, a, b, c)
	var uv_a := _uvs[_indices[face * 3]]
	var uv_b := _uvs[_indices[face * 3 + 1]]
	var uv_c := _uvs[_indices[face * 3 + 2]]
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
	if source == null or source.is_empty() or face < 0 or face >= _tri_cell.size():
		return
	_use_paint_material()
	_source_albedo = null
	_paint_cell(source, _tri_cell[face])
	_paint_dirty = true
	_store_paint_png()


func apply_texture(source: Image) -> void:
	if source == null or source.is_empty():
		return
	_use_paint_material()
	_source_albedo = null
	for cell in _face_count():
		_blit_cell(source, cell, false)
	if _texture != null and _image != null:
		_texture.update(_image)
	if _material != null:
		if _CartPaint.has_clear_alpha(source):
			_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			_material.cull_mode = BaseMaterial3D.CULL_DISABLED
		else:
			_material.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
	_paint_dirty = true
	_store_paint_png()


func copy_face_image(local_point: Vector3) -> Image:
	if _image == null:
		return null
	var face := nearest_face(local_point)
	if face < 0:
		return _image.duplicate()
	return _image.get_region(_cell_rect(_tri_cell[face]))


func bake_paint() -> void:
	if _image:
		paint_png = _image.save_png_to_buffer()
	if _eraser_image:
		eraser_png = _eraser_image.save_png_to_buffer()
	_paint_dirty = false


func paint_dirty() -> bool:
	return _paint_dirty or (_painted and paint_png.is_empty())


# Play mode leaves paint_png stale. Pack the live image once per change.
func live_paint_png() -> PackedByteArray:
	if not _painted or _image == null:
		return PackedByteArray()
	if _paint_dirty or paint_png.is_empty():
		paint_png = _image.save_png_to_buffer()
		_paint_dirty = false
	return paint_png


# Play pastes only need the GPU texture. PNG is for the editor save and for
# undo snapshots, which call bake_paint themselves.
func _store_paint_png() -> void:
	if Engine.is_editor_hint():
		bake_paint()


func commit(_rebuild_collision: bool = true) -> void:
	_rebuild()


func control_snapshot() -> Dictionary:
	bake_paint()
	var data := {
		"transform": global_transform,
		"paint_png": paint_png.duplicate(),
		"eraser_png": eraser_png.duplicate(),
	}
	_write_controls(data)
	return data


func apply_snapshot(data: Dictionary) -> void:
	if data.is_empty():
		return
	_suspend = true
	_read_controls(data)
	if data.has("paint_png"):
		paint_png = data.paint_png
		eraser_png = data.eraser_png
		_image = null
		_eraser_image = null
	_suspend = false
	if data.has("transform"):
		global_transform = data.transform
	_ensure_image()
	_rebuild()


func pick_handle(origin: Vector3, direction: Vector3) -> int:
	if not _show_handles:
		return -1
	var dir := direction
	if dir.length_squared() < 0.0000001:
		return -1
	dir = dir.normalized()
	var world_scale := global_basis.get_scale().length() / sqrt(3.0)
	var best := -1
	var best_t := INF
	for index in _handle_pos.size():
		var radius := 0.045 if _handle_kinds[index] == "center" else 0.03
		radius *= maxf(world_scale, 0.001)
		var center: Vector3 = global_transform * _handle_pos[index]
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


func move_free(handle: int, local_delta: Vector3) -> void:
	if handle < 0 or handle >= _handle_kinds.size():
		return
	if _handle_kinds[handle] == "center":
		return
	if local_delta.length_squared() < 0.0000000001:
		return
	_search_clear(handle, local_delta, 0.0, true)


func move_axis(handle: int, distance: float) -> void:
	if handle < 0 or handle >= _handle_kinds.size():
		return
	var direction := _handle_dir[handle]
	if direction.length_squared() < 0.0000001:
		return
	direction = direction.normalized()
	distance = _limit_distance(_handle_pos[handle], direction, distance)
	if absf(distance) < 0.0000001:
		return
	_search_clear(handle, Vector3.ZERO, distance, false)


func clamp_translation(delta: Vector3) -> Vector3:
	var plane := _chassis_plane()
	if plane.is_empty() or _verts.is_empty():
		return delta
	var normal: Vector3 = plane.normal
	var origin: Vector3 = plane.point
	var lowest := INF
	for point in _verts:
		var world: Vector3 = global_transform * point
		lowest = minf(lowest, (world - origin).dot(normal))
	var room := lowest + delta.dot(normal) - _FLOOR_MARGIN
	if room >= 0.0:
		return delta
	return delta - normal * room


static func drag_handle(camera: Camera3D, item: EditablePrimitive, handle: int, relative: Vector2) -> void:
	if camera == null or item == null or handle < 0 or handle >= item.handle_count():
		return
	var local_pos := item.handle_position(handle)
	var world_pos: Vector3 = item.global_transform * local_pos
	var kind := item.handle_kind(handle)
	if kind == "center" or item.handle_direction(handle).length_squared() < 0.0000001:
		var delta := plane_delta(camera, world_pos, relative)
		if kind == "center":
			item.global_position += item.clamp_translation(delta)
			return
		item.move_free(handle, local_delta_from_world(item, delta))
		return
	var direction := item.handle_direction(handle)
	var world_axis: Vector3 = item.global_basis * direction
	if world_axis.length_squared() < 0.0000001:
		return
	var meters := _axis_meters(camera, world_pos, world_axis.normalized(), relative)
	item.move_axis(handle, local_axis_distance(item, direction, meters))


static func local_delta_from_world(item: Node3D, world_delta: Vector3) -> Vector3:
	if item == null:
		return world_delta
	return item.global_transform.affine_inverse().basis * world_delta


static func local_axis_distance(item: Node3D, local_direction: Vector3, world_distance: float) -> float:
	if item == null:
		return world_distance
	var span := (item.global_basis * local_direction).length()
	if span < 0.0000001:
		return 0.0
	return world_distance / span


static func ray_on_view_plane(camera: Camera3D, screen: Vector2, origin: Vector3) -> Vector3:
	if camera == null:
		return origin
	var ray_origin := camera.project_ray_origin(screen)
	var ray_dir := camera.project_ray_normal(screen)
	# The camera looks down local -Z, so the view plane uses that axis.
	var normal := -camera.global_basis.z
	if normal.length_squared() < 0.0000001 or ray_dir.length_squared() < 0.0000001:
		return origin
	normal = normal.normalized()
	var denom := ray_dir.dot(normal)
	if absf(denom) < 0.0000001:
		return origin
	var travel := (origin - ray_origin).dot(normal) / denom
	if travel < 0.0:
		return origin
	return ray_origin + ray_dir * travel


static func ray_axis_distance(camera: Camera3D, screen: Vector2, origin: Vector3, axis: Vector3) -> float:
	if camera == null or axis.length_squared() < 0.0000001:
		return 0.0
	var ray_origin := camera.project_ray_origin(screen)
	var ray_dir := camera.project_ray_normal(screen)
	axis = axis.normalized()
	var offset := ray_origin - origin
	var ray_ray := ray_dir.dot(ray_dir)
	var ray_axis := ray_dir.dot(axis)
	var axis_axis := axis.dot(axis)
	var ray_offset := ray_dir.dot(offset)
	var axis_offset := axis.dot(offset)
	var denom := ray_ray * axis_axis - ray_axis * ray_axis
	if absf(denom) < 0.0000001:
		return 0.0
	return (ray_ray * axis_offset - ray_axis * ray_offset) / denom


static func plane_delta(camera: Camera3D, origin: Vector3, relative: Vector2) -> Vector3:
	# camera.global_basis.x is screen right and .y is screen up. The mouse
	# Y grows downward, so the pixel shifts of those two axes solve the drag.
	var right := _pixel_shift(camera, origin, camera.global_basis.x)
	var up := _pixel_shift(camera, origin, camera.global_basis.y)
	var det := right.x * up.y - up.x * right.y
	if absf(det) < 0.001:
		return Vector3.ZERO
	var along_right := (relative.x * up.y - up.x * relative.y) / det
	var along_up := (right.x * relative.y - relative.x * right.y) / det
	return camera.global_basis.x * along_right + camera.global_basis.y * along_up


static func ray_hits_bounds(mesh_instance: MeshInstance3D, from: Vector3, dir: Vector3, max_distance: float = 100000.0) -> bool:
	if mesh_instance == null or mesh_instance.mesh == null:
		return false
	if is_zero_approx(mesh_instance.global_transform.basis.determinant()):
		return false
	var bounds: AABB = mesh_instance.global_transform * mesh_instance.mesh.get_aabb()
	var hit: Variant = bounds.grow(0.08).intersects_ray(from, dir)
	if not hit is Vector3:
		return false
	var point: Vector3 = hit
	return from.distance_to(point) <= max_distance + 0.25


static func closest_hit(root: Node, from: Vector3, dir: Vector3, max_distance: float) -> Dictionary:
	var state := {"distance": max_distance, "mesh": null, "point": Vector3.ZERO}
	_walk_hits(root, from, dir, state)
	if state.mesh == null:
		return {}
	return state


static func image_from_mesh(mesh_instance: MeshInstance3D) -> Image:
	if mesh_instance == null:
		return null
	if mesh_instance is EditablePrimitive:
		var painted := (mesh_instance as EditablePrimitive).copy_image()
		if painted:
			return painted.duplicate()
	var material := mesh_instance.get_active_material(0)
	if material == null:
		material = mesh_instance.material_override
	var picture: Image = _CartPaint.material_image(material)
	if picture:
		return picture
	return null


func _rebuild() -> void:
	if not _built or _suspend:
		return
	_ensure_image()
	_verts = PackedVector3Array()
	_normals = PackedVector3Array()
	_uvs = PackedVector2Array()
	_indices = PackedInt32Array()
	_tri_cell = PackedInt32Array()
	_handle_kinds = PackedStringArray()
	_handle_pos = PackedVector3Array()
	_handle_dir = PackedVector3Array()
	_handle_ids = PackedInt32Array()
	_compose()
	_drop_duplicate_triangles()
	_seal_gaps()
	_add_handle("center", _center_local(), Vector3.ZERO, -1)
	_build_mesh_resource()
	_sync_handles()
	_update_collision()


func _add_handle(kind: String, pos: Vector3, direction: Vector3, id: int) -> void:
	_handle_kinds.append(kind)
	_handle_pos.append(pos)
	if direction.length_squared() > 0.0000001 and kind != "center":
		_handle_dir.append(direction.normalized())
	else:
		_handle_dir.append(Vector3.ZERO)
	_handle_ids.append(id)


func _fill_polygon(boundary: Array, boundary_uv: Array, inner: Array, inner_uv: Array, cell: int, outward: Vector3) -> void:
	# Fill the border first. Inner points only split a triangle that is already
	# there, so a fold cannot open a hole between this face and its neighbor.
	if boundary.size() < 3 or boundary_uv.size() != boundary.size():
		return
	if outward.length_squared() < 0.0000001:
		return
	var ring: Array = boundary.duplicate()
	var ring_uv: Array = boundary_uv.duplicate()
	if _loop_normal(ring).dot(outward) < 0.0:
		ring.reverse()
		ring_uv.reverse()
	var uv_of := {}
	var remembered := 0
	while remembered < ring.size():
		uv_of[_pos_key(ring[remembered])] = ring_uv[remembered]
		remembered += 1
	var extra := 0
	while extra < inner.size() and extra < inner_uv.size():
		uv_of[_pos_key(inner[extra])] = inner_uv[extra]
		extra += 1
	# A crossed border is filled across its outline so the twist does not leave a hole.
	# A simple border is ear-clipped, which keeps an inward dent.
	var triangles: Array = []
	if _ring_crosses(ring, outward) and _ring_flat(ring, outward):
		triangles = _fill_hull_gaps(ring, _fan_triangles(ring), outward)
	elif _ring_crosses(ring, outward):
		triangles = _fan_triangles(ring)
	else:
		triangles = _ear_triangles(ring, outward)
	var inserted := 0
	while inserted < inner.size():
		triangles = _split_triangle(triangles, inner[inserted], outward)
		inserted += 1
	for tri in triangles:
		var corners: Array = tri
		var a: Vector3 = corners[0]
		var b: Vector3 = corners[1]
		var c: Vector3 = corners[2]
		var fallback := _cell_uv(cell, Vector2.ZERO)
		_push_triangle(a, b, c, _uv_lookup(uv_of, a, fallback), _uv_lookup(uv_of, b, fallback), _uv_lookup(uv_of, c, fallback), cell, outward)


func _ear_triangles(ring: Array, outward: Vector3) -> Array:
	var indexes: Array = []
	var fill := 0
	while fill < ring.size():
		indexes.append(fill)
		fill += 1
	var tris: Array = []
	var guard := 0
	var clipped := true
	while indexes.size() > 3 and clipped and guard < ring.size() * 2:
		clipped = false
		guard += 1
		var count: int = indexes.size()
		var ear_index := 0
		while ear_index < count:
			var prev: int = indexes[(ear_index + count - 1) % count]
			var current: int = indexes[ear_index]
			var nxt: int = indexes[(ear_index + 1) % count]
			if _is_ear(ring, indexes, prev, current, nxt, outward):
				tris.append([ring[prev], ring[current], ring[nxt]])
				indexes.remove_at(ear_index)
				clipped = true
				break
			ear_index += 1
	if indexes.size() == 3:
		tris.append([ring[indexes[0]], ring[indexes[1]], ring[indexes[2]]])
		return tris
	return _fan_triangles(ring)


func _is_ear(ring: Array, indexes: Array, i0: int, i1: int, i2: int, outward: Vector3) -> bool:
	var a: Vector3 = ring[i0]
	var b: Vector3 = ring[i1]
	var c: Vector3 = ring[i2]
	if (b - a).cross(c - a).dot(outward) <= 0.0000001:
		return false
	var other := 0
	while other < indexes.size():
		var id: int = indexes[other]
		if id != i0 and id != i1 and id != i2 and _strict_inside(ring[id], a, b, c, outward):
			return false
		other += 1
	return true


func _fan_triangles(ring: Array) -> Array:
	var tris: Array = []
	var mid := Vector3.ZERO
	for point in ring:
		mid += point
	mid /= float(ring.size())
	var count := ring.size()
	var index := 0
	while index < count:
		tris.append([mid, ring[index], ring[(index + 1) % count]])
		index += 1
	return tris


func _fill_hull_gaps(ring: Array, triangles: Array, outward: Vector3) -> Array:
	var hull: Array = _convex_hull(ring, outward)
	if hull.size() < 3:
		return triangles
	var mid := Vector3.ZERO
	var sum_index := 0
	while sum_index < ring.size():
		mid += ring[sum_index]
		sum_index += 1
	mid /= float(ring.size())
	if not _inside_hull(mid, hull, outward):
		mid = Vector3.ZERO
		sum_index = 0
		while sum_index < hull.size():
			mid += hull[sum_index]
			sum_index += 1
		mid /= float(hull.size())
	var merged: Array = triangles.duplicate()
	var index := 0
	var count := hull.size()
	while index < count:
		var left: Vector3 = hull[index]
		var right: Vector3 = hull[(index + 1) % count]
		if (right - mid).cross(left - mid).length_squared() <= 0.0000000001:
			index += 1
			continue
		var probe := (mid + left + right) / 3.0
		if not _covered(probe, triangles, outward):
			merged.append([mid, left, right])
		index += 1
	return merged


func _covered(point: Vector3, triangles: Array, outward: Vector3) -> bool:
	var index := 0
	while index < triangles.size():
		var tri: Array = triangles[index]
		var weights := _weights(point, tri[0], tri[1], tri[2], outward)
		if weights != Vector3.ZERO and weights.x >= -0.001 and weights.y >= -0.001 and weights.z >= -0.001:
			return true
		index += 1
	return false


func _inside_hull(point: Vector3, hull: Array, outward: Vector3) -> bool:
	var frame := _plane_frame(outward)
	var tangent: Vector3 = frame[0]
	var bitangent: Vector3 = frame[1]
	var flat := Vector2(point.dot(tangent), point.dot(bitangent))
	var index := 0
	var count := hull.size()
	while index < count:
		var pa := _proj(hull[index], tangent, bitangent)
		var pb := _proj(hull[(index + 1) % count], tangent, bitangent)
		if _orient2(pa, pb, flat) < -0.0000001:
			return false
		index += 1
	return true


func _convex_hull(ring: Array, outward: Vector3) -> Array:
	var count := ring.size()
	if count < 3:
		return ring.duplicate()
	var frame := _plane_frame(outward)
	var tangent: Vector3 = frame[0]
	var bitangent: Vector3 = frame[1]
	var order: Array = []
	var fill := 0
	while fill < count:
		order.append(fill)
		fill += 1
	var sort_index := 1
	while sort_index < count:
		var key: int = order[sort_index]
		var slot := sort_index - 1
		while slot >= 0 and _hull_before(ring[key], ring[order[slot]], tangent, bitangent):
			order[slot + 1] = order[slot]
			slot -= 1
		order[slot + 1] = key
		sort_index += 1
	var lower: Array = []
	var upper: Array = []
	var index := 0
	while index < count:
		var current: Vector3 = ring[order[index]]
		if lower.is_empty() or current.distance_squared_to(lower[lower.size() - 1]) > 0.00000001:
			while lower.size() >= 2 and _orient2(_proj(lower[lower.size() - 2], tangent, bitangent), _proj(lower[lower.size() - 1], tangent, bitangent), _proj(current, tangent, bitangent)) <= 0.0000001:
				lower.pop_back()
			lower.append(current)
		index += 1
	index = count - 1
	while index >= 0:
		var current_upper: Vector3 = ring[order[index]]
		if upper.is_empty() or current_upper.distance_squared_to(upper[upper.size() - 1]) > 0.00000001:
			while upper.size() >= 2 and _orient2(_proj(upper[upper.size() - 2], tangent, bitangent), _proj(upper[upper.size() - 1], tangent, bitangent), _proj(current_upper, tangent, bitangent)) <= 0.0000001:
				upper.pop_back()
			upper.append(current_upper)
		index -= 1
	if not lower.is_empty():
		lower.pop_back()
	if not upper.is_empty():
		upper.pop_back()
	var hull: Array = []
	var copy_index := 0
	while copy_index < lower.size():
		hull.append(lower[copy_index])
		copy_index += 1
	copy_index = 0
	while copy_index < upper.size():
		hull.append(upper[copy_index])
		copy_index += 1
	return hull


func _plane_frame(outward: Vector3) -> Array:
	var normal := outward.normalized()
	var tangent := normal.cross(Vector3.UP)
	if tangent.length_squared() < 0.0001:
		tangent = normal.cross(Vector3.RIGHT)
	tangent = tangent.normalized()
	return [tangent, normal.cross(tangent)]


func _hull_before(a: Vector3, b: Vector3, tangent: Vector3, bitangent: Vector3) -> bool:
	var ax := a.dot(tangent)
	var bx := b.dot(tangent)
	if absf(ax - bx) > 0.0000001:
		return ax < bx
	return a.dot(bitangent) < b.dot(bitangent)


func _proj(point: Vector3, tangent: Vector3, bitangent: Vector3) -> Vector2:
	return Vector2(point.dot(tangent), point.dot(bitangent))


func _split_triangle(triangles: Array, point: Vector3, outward: Vector3) -> Array:
	if triangles.is_empty():
		return triangles
	var best := 0
	var best_score := 1000000.0
	var index := 0
	while index < triangles.size():
		var tri: Array = triangles[index]
		var score := _outside_score(point, tri[0], tri[1], tri[2], outward)
		if score < best_score:
			best_score = score
			best = index
		index += 1
	var chosen: Array = triangles[best]
	var a: Vector3 = chosen[0]
	var b: Vector3 = chosen[1]
	var c: Vector3 = chosen[2]
	if _near_point(point, a) or _near_point(point, b) or _near_point(point, c):
		return triangles
	var weights := _weights(point, a, b, c, outward)
	# A point on an edge has to split every triangle that uses that edge.
	# Leaving the long edge in place opens a paper crack along the median.
	if weights != Vector3.ZERO and weights.x <= 0.00001 and weights.y >= -0.00001 and weights.z >= -0.00001:
		return _split_edge(triangles, b, c, point)
	if weights != Vector3.ZERO and weights.y <= 0.00001 and weights.x >= -0.00001 and weights.z >= -0.00001:
		return _split_edge(triangles, c, a, point)
	if weights != Vector3.ZERO and weights.z <= 0.00001 and weights.x >= -0.00001 and weights.y >= -0.00001:
		return _split_edge(triangles, a, b, point)
	var next: Array = []
	var copy_index := 0
	while copy_index < triangles.size():
		if copy_index != best:
			next.append(triangles[copy_index])
		copy_index += 1
	next.append([a, b, point])
	next.append([b, c, point])
	next.append([c, a, point])
	return next


func _split_edge(triangles: Array, p: Vector3, q: Vector3, point: Vector3) -> Array:
	var next: Array = []
	var index := 0
	while index < triangles.size():
		var tri: Array = triangles[index]
		var a: Vector3 = tri[0]
		var b: Vector3 = tri[1]
		var c: Vector3 = tri[2]
		if _joins(a, b, p, q):
			next.append([a, point, c])
			next.append([point, b, c])
		elif _joins(b, c, p, q):
			next.append([a, b, point])
			next.append([a, point, c])
		elif _joins(c, a, p, q):
			next.append([c, point, b])
			next.append([point, a, b])
		else:
			next.append(tri)
		index += 1
	return next


func _joins(a: Vector3, b: Vector3, p: Vector3, q: Vector3) -> bool:
	return (_near_point(a, p) and _near_point(b, q)) or (_near_point(a, q) and _near_point(b, p))


func _near_point(a: Vector3, b: Vector3) -> bool:
	return a.distance_squared_to(b) < 0.00000001


func _strict_inside(point: Vector3, a: Vector3, b: Vector3, c: Vector3, outward: Vector3) -> bool:
	var weights := _weights(point, a, b, c, outward)
	return weights.x > 0.001 and weights.y > 0.001 and weights.z > 0.001


func _outside_score(point: Vector3, a: Vector3, b: Vector3, c: Vector3, outward: Vector3) -> float:
	var weights := _weights(point, a, b, c, outward)
	if weights == Vector3.ZERO:
		return 1000000.0
	return maxf(0.0, -weights.x) + maxf(0.0, -weights.y) + maxf(0.0, -weights.z)


func _weights(point: Vector3, a: Vector3, b: Vector3, c: Vector3, outward: Vector3) -> Vector3:
	var area := (b - a).cross(c - a).dot(outward)
	if absf(area) < 0.0000000001:
		return Vector3.ZERO
	var w0 := (b - point).cross(c - point).dot(outward) / area
	var w1 := (c - point).cross(a - point).dot(outward) / area
	var w2 := 1.0 - w0 - w1
	return Vector3(w0, w1, w2)


func _loop_normal(loop: Array) -> Vector3:
	var normal := Vector3.ZERO
	var count := loop.size()
	var index := 0
	while index < count:
		var current: Vector3 = loop[index]
		var nxt: Vector3 = loop[(index + 1) % count]
		normal.x += (current.y - nxt.y) * (current.z + nxt.z)
		normal.y += (current.z - nxt.z) * (current.x + nxt.x)
		normal.z += (current.x - nxt.x) * (current.y + nxt.y)
		index += 1
	return normal


func _ring_flat(ring: Array, outward: Vector3) -> bool:
	if outward.length_squared() < 0.0000001 or ring.is_empty():
		return false
	var normal := outward.normalized()
	var mid := Vector3.ZERO
	var index := 0
	while index < ring.size():
		mid += ring[index]
		index += 1
	mid /= float(ring.size())
	var farthest := 0.0
	index = 0
	while index < ring.size():
		farthest = maxf(farthest, absf((ring[index] - mid).dot(normal)))
		index += 1
	return farthest <= 0.004


func _ring_crosses(ring: Array, outward: Vector3) -> bool:
	var count := ring.size()
	if count < 4 or outward.length_squared() < 0.0000001:
		return false
	var normal := outward.normalized()
	var tangent := normal.cross(Vector3.UP)
	if tangent.length_squared() < 0.0001:
		tangent = normal.cross(Vector3.RIGHT)
	tangent = tangent.normalized()
	var bitangent := normal.cross(tangent)
	var flat: Array = []
	var index := 0
	while index < count:
		var point: Vector3 = ring[index]
		flat.append(Vector2(point.dot(tangent), point.dot(bitangent)))
		index += 1
	var i := 0
	while i < count:
		var j := i + 1
		while j < count:
			var apart := j - i
			if apart > 1 and apart < count - 1 and _segments_cross(flat[i], flat[(i + 1) % count], flat[j], flat[(j + 1) % count]):
				return true
			j += 1
		i += 1
	# A bowtie can meet at a shared point instead of crossing through an edge.
	var vertex := 0
	while vertex < count:
		var other := vertex + 1
		while other < count:
			var span := other - vertex
			if span > 1 and span < count - 1 and _near_point(ring[vertex], ring[other]):
				return true
			other += 1
		vertex += 1
	return false


func _segments_cross(a: Vector2, b: Vector2, c: Vector2, d: Vector2) -> bool:
	var o1 := _orient2(a, b, c)
	var o2 := _orient2(a, b, d)
	var o3 := _orient2(c, d, a)
	var o4 := _orient2(c, d, b)
	var eps := 0.00000001
	if absf(o1) <= eps or absf(o2) <= eps or absf(o3) <= eps or absf(o4) <= eps:
		return false
	return (o1 > 0.0) != (o2 > 0.0) and (o3 > 0.0) != (o4 > 0.0)


func _orient2(a: Vector2, b: Vector2, c: Vector2) -> float:
	return (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)


func _uv_lookup(uv_of: Dictionary, point: Vector3, fallback: Vector2) -> Vector2:
	var key := _pos_key(point)
	if uv_of.has(key):
		return uv_of[key]
	return fallback


func _pos_key(point: Vector3) -> Vector3i:
	return Vector3i(int(round(point.x * 10000.0)), int(round(point.y * 10000.0)), int(round(point.z * 10000.0)))


func _drop_duplicate_triangles() -> void:
	var tri_count := _indices.size() / 3
	if tri_count == 0:
		return
	var seen := {}
	var keep := PackedInt32Array()
	var keep_cells := PackedInt32Array()
	var face_index := 0
	while face_index < tri_count:
		var i0 := _indices[face_index * 3]
		var i1 := _indices[face_index * 3 + 1]
		var i2 := _indices[face_index * 3 + 2]
		var keys: Array = [_pos_key(_verts[i0]), _pos_key(_verts[i1]), _pos_key(_verts[i2])]
		var id := _triangle_id(keys[0], keys[1], keys[2])
		if not seen.has(id):
			seen[id] = true
			keep.append(i0)
			keep.append(i1)
			keep.append(i2)
			keep_cells.append(_tri_cell[face_index])
		face_index += 1
	_indices = keep
	_tri_cell = keep_cells


func _triangle_id(a: Vector3i, b: Vector3i, c: Vector3i) -> String:
	var first := a
	var second := b
	var third := c
	if _key_before(second, first):
		var swap_ab := first
		first = second
		second = swap_ab
	if _key_before(third, second):
		var swap_bc := second
		second = third
		third = swap_bc
	if _key_before(second, first):
		var swap_again := first
		first = second
		second = swap_again
	return "%s:%s:%s|%s:%s:%s|%s:%s:%s" % [first.x, first.y, first.z, second.x, second.y, second.z, third.x, third.y, third.z]


func _seal_gaps() -> void:
	# Cap each closed crack. A fan that drops a sliver is tried again.
	# Stop when a pass adds nothing, so an unclosable crack cannot loop.
	var pass_index := 0
	while pass_index < 4:
		var before := _indices.size()
		_seal_once()
		if _indices.size() == before:
			return
		pass_index += 1


func _seal_once() -> void:
	var tri_count := _indices.size() / 3
	if tri_count == 0:
		return
	var uses := {}
	var position := {}
	var froms: Array = []
	var tos: Array = []
	var cells: Array = []
	var face_index := 0
	var edge_slot := 0
	while face_index < tri_count:
		var i0 := _indices[face_index * 3]
		var i1 := _indices[face_index * 3 + 1]
		var i2 := _indices[face_index * 3 + 2]
		var keys: Array = [_pos_key(_verts[i0]), _pos_key(_verts[i1]), _pos_key(_verts[i2])]
		position[keys[0]] = _verts[i0]
		position[keys[1]] = _verts[i1]
		position[keys[2]] = _verts[i2]
		edge_slot = 0
		while edge_slot < 3:
			var key := _edge_id(keys[edge_slot], keys[(edge_slot + 1) % 3])
			uses[key] = int(uses.get(key, 0)) + 1
			edge_slot += 1
		face_index += 1
	var from_key := Vector3i.ZERO
	var to_key := Vector3i.ZERO
	face_index = 0
	while face_index < tri_count:
		var j0 := _indices[face_index * 3]
		var j1 := _indices[face_index * 3 + 1]
		var j2 := _indices[face_index * 3 + 2]
		var edge_keys: Array = [_pos_key(_verts[j0]), _pos_key(_verts[j1]), _pos_key(_verts[j2])]
		edge_slot = 0
		while edge_slot < 3:
			from_key = edge_keys[edge_slot]
			to_key = edge_keys[(edge_slot + 1) % 3]
			if int(uses.get(_edge_id(from_key, to_key), 0)) == 1:
				froms.append(from_key)
				tos.append(to_key)
				cells.append(_tri_cell[face_index])
			edge_slot += 1
		face_index += 1
	var used: Array = []
	var mark := 0
	while mark < froms.size():
		used.append(false)
		mark += 1
	var edge_index := 0
	while edge_index < froms.size():
		if used[edge_index]:
			edge_index += 1
			continue
		var loop: Array = []
		var cursor := edge_index
		var guard := froms.size() + 1
		var cell := int(cells[edge_index])
		var start_key: Vector3i = froms[edge_index]
		var closed := false
		while guard > 0 and cursor >= 0 and not used[cursor]:
			guard -= 1
			used[cursor] = true
			from_key = froms[cursor]
			to_key = tos[cursor]
			loop.append(position[from_key])
			cell = int(cells[cursor])
			if to_key == start_key:
				closed = true
				break
			cursor = _unused_edge(froms, tos, used, to_key)
		if closed and loop.size() >= 3:
			_cap_loop(loop, cell)
		edge_index += 1


func _unused_edge(froms: Array, tos: Array, used: Array, from_key: Vector3i) -> int:
	var index := 0
	while index < froms.size():
		if not used[index] and froms[index] == from_key:
			return index
		index += 1
	return -1


func _cap_loop(loop: Array, cell: int) -> void:
	var normal := _loop_normal(loop)
	if normal.length_squared() < 0.0000001:
		return
	var mid := Vector3.ZERO
	for point in loop:
		mid += point
	mid /= float(loop.size())
	if normal.dot(mid - _center_local()) < 0.0:
		normal = -normal
		loop.reverse()
	var count := loop.size()
	var index := 0
	var uv := _cell_uv(cell, Vector2.ZERO)
	while index < count:
		_push_triangle(mid, loop[index], loop[(index + 1) % count], uv, uv, uv, cell, normal)
		index += 1


func _edge_id(a: Vector3i, b: Vector3i) -> String:
	var left := a
	var right := b
	if _key_before(b, a):
		left = b
		right = a
	return "%s:%s:%s|%s:%s:%s" % [left.x, left.y, left.z, right.x, right.y, right.z]


func _key_before(a: Vector3i, b: Vector3i) -> bool:
	if a.x != b.x:
		return a.x < b.x
	if a.y != b.y:
		return a.y < b.y
	return a.z < b.z


func _push_triangle(a: Vector3, b: Vector3, c: Vector3, uv_a: Vector2, uv_b: Vector2, uv_c: Vector2, cell: int, outward_hint: Vector3 = Vector3.ZERO) -> void:
	var geo := (b - a).cross(c - a)
	if geo.length_squared() < 0.0000000001:
		return
	var hint := outward_hint
	if hint.length_squared() < 0.0000001:
		hint = (a + b + c) / 3.0 - _center_local()
	if geo.dot(hint) > 0.0:
		var swap_b := c
		var swap_c := b
		var swap_uv_b := uv_c
		var swap_uv_c := uv_b
		b = swap_b
		c = swap_c
		uv_b = swap_uv_b
		uv_c = swap_uv_c
		geo = (b - a).cross(c - a)
	var outward := -geo.normalized()
	var first := _verts.size()
	_add_vert(a, outward, uv_a)
	_add_vert(b, outward, uv_b)
	_add_vert(c, outward, uv_c)
	_indices.append(first)
	_indices.append(first + 1)
	_indices.append(first + 2)
	_tri_cell.append(cell)


func _add_vert(point: Vector3, normal: Vector3, uv: Vector2) -> void:
	_verts.append(point)
	_normals.append(normal)
	_uvs.append(uv)


func _cell_uv(cell: int, uv: Vector2) -> Vector2:
	var rect := _cell_rect(cell)
	return Vector2(
		(rect.position.x + (uv.x + 1.0) * 0.5 * rect.size.x) / float(TEX),
		(rect.position.y + (uv.y + 1.0) * 0.5 * rect.size.y) / float(TEX)
	)


func _orient_outward(points: Array) -> Array:
	if points.size() < 3:
		return points
	var acc := Vector3.ZERO
	for point in points:
		acc += point
	var mid: Vector3 = acc / float(points.size())
	var geo: Vector3 = (points[1] - points[0]).cross(points[2] - points[0])
	if geo.dot(mid - _center_local()) > 0.0:
		points.reverse()
	return points


func _build_mesh_resource() -> void:
	if _mesh_res == null:
		_mesh_res = ArrayMesh.new()
		mesh = _mesh_res
	_mesh_res.clear_surfaces()
	if _verts.size() < 3 or _indices.is_empty():
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	var colors := PackedColorArray()
	colors.resize(_verts.size())
	colors.fill(Color.WHITE)
	arrays[Mesh.ARRAY_VERTEX] = _verts
	arrays[Mesh.ARRAY_NORMAL] = _normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = _uvs
	arrays[Mesh.ARRAY_INDEX] = _indices
	# A normal map with no tangents collapses the lighting and the texture goes black.
	_mesh_res.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _with_tangents(arrays))
	_apply_display_material()


func _with_tangents(arrays: Array) -> Array:
	var tool := SurfaceTool.new()
	tool.create_from_arrays(arrays, Mesh.PRIMITIVE_TRIANGLES)
	tool.generate_tangents()
	var built: Array = tool.commit_to_arrays()
	if built.size() <= Mesh.ARRAY_TANGENT:
		return arrays
	var tangents: Variant = built[Mesh.ARRAY_TANGENT]
	if tangents is PackedFloat32Array:
		var packed: PackedFloat32Array = tangents
		if not packed.is_empty():
			return built
	return arrays


func _sync_handles() -> void:
	if _handles_root == null or not is_instance_valid(_handles_root):
		_handles_root = Node3D.new()
		_handles_root.name = "Handles"
		add_child(_handles_root)
	for child in _handles_root.get_children():
		_handles_root.remove_child(child)
		child.free()
	_handles_root.owner = null
	_handles_root.visible = _show_handles
	if _handle_mesh == null:
		_handle_mesh = SphereMesh.new()
		_handle_mesh.radius = 0.016
		_handle_mesh.height = 0.032
		_handle_mesh.radial_segments = 8
		_handle_mesh.rings = 4
	for index in _handle_pos.size():
		var marker := MeshInstance3D.new()
		marker.mesh = _handle_mesh
		marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		marker.material_override = _handle_material(_handle_kinds[index])
		var lift := _handle_pos[index] - _center_local()
		if _handle_kinds[index] == "center" or lift.length_squared() < 0.0000001:
			marker.position = _handle_pos[index]
			marker.scale = Vector3.ONE * 1.35
		else:
			marker.position = _handle_pos[index] + lift.normalized() * HANDLE_LIFT
		_handles_root.add_child(marker)
		marker.owner = null


func _handle_material(kind: String) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.no_depth_test = true
	if kind == "corner":
		material.albedo_color = Color(0.96, 0.82, 0.22)
	elif kind == "edge":
		material.albedo_color = Color(0.95, 0.46, 0.16)
	elif kind == "center":
		material.albedo_color = Color(0.96, 0.96, 0.96)
	else:
		material.albedo_color = Color(0.28, 0.72, 0.95)
	return material


func _update_collision() -> void:
	_ensure_body()
	var faces := PackedVector3Array()
	var triangles := _tri_cell.size()
	for face in triangles:
		faces.append(_verts[_indices[face * 3]])
		faces.append(_verts[_indices[face * 3 + 1]])
		faces.append(_verts[_indices[face * 3 + 2]])
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	_shape_node.shape = shape


func _ensure_body() -> void:
	if _body and is_instance_valid(_body):
		return
	var existing := get_node_or_null("Collision") as StaticBody3D
	if existing:
		_body = existing
		_shape_node = existing.get_node_or_null("Shape") as CollisionShape3D
		if _shape_node == null:
			_shape_node = CollisionShape3D.new()
			_shape_node.name = "Shape"
			_body.add_child(_shape_node)
		_watch_body()
		return
	_body = StaticBody3D.new()
	_body.name = "Collision"
	_body.collision_layer = 2
	_body.collision_mask = 0
	_shape_node = CollisionShape3D.new()
	_shape_node.name = "Shape"
	_body.add_child(_shape_node)
	add_child(_body)
	_body.owner = null
	_shape_node.owner = null
	_watch_body()


func _watch_body() -> void:
	if _body == null or not is_instance_valid(_body):
		return
	if not _body.tree_exiting.is_connected(_release_cart_exception):
		_body.tree_exiting.connect(_release_cart_exception)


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
	# A freed shape used to leave a dead rid on the cart. Reading that list
	# asks Jolt for a null body and spams body_get_object_instance_id.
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
	# Map editing can tuck a shape under the deck. The game stops at the deck top.
	if Engine.is_editor_hint():
		return {}
	var cart := _owning_cart()
	if cart == null or not cart.has_method("deck_surface"):
		return {}
	var surface: Variant = cart.call("deck_surface")
	if surface is Dictionary:
		return surface
	return {}


func _clamp_local_point(local_point: Vector3) -> Vector3:
	var plane := _chassis_plane()
	if plane.is_empty():
		return local_point
	var normal: Vector3 = plane.normal
	var origin: Vector3 = plane.point
	var world: Vector3 = global_transform * local_point
	var signed := (world - origin).dot(normal)
	if signed >= _FLOOR_MARGIN:
		return local_point
	world += normal * (_FLOOR_MARGIN - signed)
	return global_transform.affine_inverse() * world


func _search_clear(handle: int, free_delta: Vector3, axis_distance: float, use_free: bool) -> void:
	var before := {}
	_write_controls(before)
	_apply_scaled(handle, free_delta, axis_distance, use_free, 1.0)
	if _mesh_above_chassis():
		return
	_restore_controls(before)
	var low := 0.0
	var high := 1.0
	for step_index in 10:
		var mid := (low + high) * 0.5
		_apply_scaled(handle, free_delta, axis_distance, use_free, mid)
		if _mesh_above_chassis():
			low = mid
		else:
			high = mid
		_restore_controls(before)
	if low <= 0.0001:
		return
	_apply_scaled(handle, free_delta, axis_distance, use_free, low)


func _apply_scaled(handle: int, free_delta: Vector3, axis_distance: float, use_free: bool, scale: float) -> void:
	if use_free:
		_apply_free(_handle_kinds[handle], _handle_ids[handle], free_delta * scale)
	else:
		_apply_axis(_handle_kinds[handle], _handle_ids[handle], axis_distance * scale)


func _restore_controls(data: Dictionary) -> void:
	_suspend = true
	_read_controls(data)
	_suspend = false
	_rebuild()


func _mesh_above_chassis() -> bool:
	if _verts.size() < 3:
		return false
	var plane := _chassis_plane()
	if plane.is_empty():
		return true
	var normal: Vector3 = plane.normal
	var origin: Vector3 = plane.point
	var limit := _FLOOR_MARGIN - 0.0005
	for point in _verts:
		var world: Vector3 = global_transform * point
		if (world - origin).dot(normal) < limit:
			return false
	return true


func _limit_distance(local_pos: Vector3, local_dir: Vector3, distance: float) -> float:
	var plane := _chassis_plane()
	if plane.is_empty():
		return distance
	var normal: Vector3 = plane.normal
	var origin: Vector3 = plane.point
	var world: Vector3 = global_transform * local_pos
	var world_dir := (global_basis * local_dir).normalized()
	var slope := world_dir.dot(normal)
	var signed := (world - origin).dot(normal)
	var min_distance := -INF
	var max_distance := INF
	if absf(slope) < 0.0000001:
		if signed < _FLOOR_MARGIN:
			return 0.0
	else:
		var limit := (_FLOOR_MARGIN - signed) / slope
		if slope > 0.0:
			min_distance = limit
		else:
			max_distance = limit
	if min_distance > max_distance:
		return 0.0
	return clampf(distance, min_distance, max_distance)


func _process(_delta: float) -> void:
	if not Engine.is_editor_hint():
		return
	if not _built:
		setup(span)
		return
	_capture_authored()
	_apply_display_material()


func _capture_authored() -> void:
	var surface: Material = _CartPaint.surface_material(self, _material)
	var override: Material = material_override
	if override == _authored or override == _material or _CartPaint.is_saved_paint(override):
		override = null
	if surface == _authored or surface == _material:
		surface = null
	var found: Material = null
	# The surface slot was copied onto this shape. A new surface material
	# replaces that copy. The copy stays unique, so a shared rock file on a
	# UGC box is left alone.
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
	_assign_surface_material(display)
	if _painted or mesh == null or mesh.get_surface_count() < 1:
		return
	if get_surface_override_material(0) != display:
		set_surface_override_material(0, display)


func _assign_surface_material(display: Material) -> void:
	if _mesh_res == null or mesh != _mesh_res or mesh.get_surface_count() < 1:
		return
	if mesh.surface_get_material(0) != display:
		mesh.surface_set_material(0, display)


func _use_paint_material() -> void:
	if _authored != null and not _painted:
		var seeded: Image = _CartPaint.albedo_image(_authored)
		if seeded != null and _image != null:
			for cell in _face_count():
				_blit_cell(seeded, cell)
		elif _image != null and _authored is BaseMaterial3D:
			_fill_paint((_authored as BaseMaterial3D).albedo_color)
	_painted = true
	_source_albedo = null
	_apply_display_material()


func _fill_paint(tint: Color) -> void:
	if _image == null or _eraser_image == null:
		return
	for cell in _face_count():
		var rect := _cell_rect(cell)
		_image.fill_rect(rect, tint)
		_eraser_image.fill_rect(rect, tint)
	if _texture:
		_texture.update(_image)


func _ensure_image() -> void:
	if _image != null and _texture != null:
		_capture_authored()
		_apply_display_material()
		return
	_capture_authored()
	var seeded: Image = null
	if _image == null and _authored == null and paint_png.is_empty():
		seeded = _CartPaint.embedded_albedo_on(self)
	_image = Image.create(TEX, TEX, false, Image.FORMAT_RGBA8)
	var loaded_paint := false
	if seeded == null:
		if paint_png.is_empty():
			_paint_base()
		else:
			var loaded := Image.new()
			if loaded.load_png_from_buffer(paint_png) == OK:
				_image = loaded
				if _image.get_format() != Image.FORMAT_RGBA8:
					_image.convert(Image.FORMAT_RGBA8)
				loaded_paint = true
				_painted = true
			else:
				_paint_base()
	if seeded:
		_eraser_image = _image.duplicate()
	elif eraser_png.is_empty():
		_eraser_image = _image.duplicate()
	else:
		var loaded_eraser := Image.new()
		if loaded_eraser.load_png_from_buffer(eraser_png) == OK:
			_eraser_image = loaded_eraser
			if _eraser_image.get_format() != Image.FORMAT_RGBA8:
				_eraser_image.convert(Image.FORMAT_RGBA8)
		else:
			_eraser_image = _image.duplicate()
	if _texture == null:
		_texture = ImageTexture.create_from_image(_image)
	else:
		_texture.set_image(_image)
	if _material == null:
		_material = StandardMaterial3D.new()
		_material.roughness = 0.82
		_material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
		_material.albedo_texture = _texture
	if _material:
		_material.cull_mode = BaseMaterial3D.CULL_DISABLED
		if loaded_paint and _CartPaint.has_clear_alpha(_image):
			_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if seeded != null and _authored == null:
		_source_albedo = seeded
		for cell in _face_count():
			_blit_cell(seeded, cell)
	_apply_display_material()


func _paint_base() -> void:
	var tints: Array[Color] = [
		Color(0.78, 0.76, 0.70),
		Color(0.66, 0.70, 0.76),
		Color(0.74, 0.78, 0.72),
		Color(0.70, 0.68, 0.64),
		Color(0.76, 0.73, 0.78),
		Color(0.68, 0.74, 0.76),
		Color(0.80, 0.72, 0.64),
		Color(0.64, 0.74, 0.70),
	]
	for cell in _face_count():
		var rect := _cell_rect(cell)
		var tint: Color = tints[cell % tints.size()]
		_image.fill_rect(rect, tint)
		var inner := Rect2i(rect.position + Vector2i(2, 2), rect.size - Vector2i(4, 4))
		if inner.size.x > 0 and inner.size.y > 0:
			_image.fill_rect(inner, tint.lightened(0.08))


func _stamp(uv: Vector2, radius: float, erase: bool, color: Color, aspect: float = 0.75) -> void:
	if _image == null:
		return
	_source_albedo = null
	var cell := _cell_index_at_uv(uv)
	if cell < 0:
		return
	var rect := _cell_rect(cell)
	var center := Vector2(clampf(uv.x, 0.0, 1.0) * TEX, clampf(uv.y, 0.0, 1.0) * TEX)
	var reach := _CartPaint.brush_reach(radius, aspect)
	var min_x := maxi(int(floor(center.x - reach.x)), rect.position.x)
	var max_x := mini(int(ceil(center.x + reach.x)), rect.position.x + rect.size.x - 1)
	var min_y := maxi(int(floor(center.y - reach.y)), rect.position.y)
	var max_y := mini(int(ceil(center.y + reach.y)), rect.position.y + rect.size.y - 1)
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
	var rect := _cell_rect(cell)
	var target := Rect2i(Vector2i.ZERO, rect.size)
	_image.blit_rect(patch, target, rect.position)
	_eraser_image.blit_rect(patch, target, rect.position)
	if upload and _texture != null:
		_texture.update(_image)


func _paint_cell(source: Image, cell: int) -> void:
	var patch := _fitted_patch(source, cell)
	if patch == null:
		return
	var rect := _cell_rect(cell)
	var target := Rect2i(Vector2i.ZERO, rect.size)
	_image.blend_rect(patch, target, rect.position)
	_eraser_image.blit_rect(_image, rect, rect.position)
	_texture.update(_image)


func _fitted_patch(source: Image, cell: int) -> Image:
	if source == null or source.is_empty() or cell < 0 or cell >= _face_count():
		return null
	if _image == null or _eraser_image == null or _texture == null:
		return null
	var fitted := source.duplicate()
	if fitted.is_compressed() and fitted.decompress() != OK:
		return null
	if fitted.get_format() != Image.FORMAT_RGBA8:
		fitted.convert(Image.FORMAT_RGBA8)
	var rect := _cell_rect(cell)
	if rect.size.x <= 0 or rect.size.y <= 0:
		return null
	fitted.resize(rect.size.x, rect.size.y, Image.INTERPOLATE_BILINEAR)
	return fitted


func _grid() -> Vector2i:
	var faces := _face_count()
	if faces <= 4:
		return Vector2i(2, 2)
	if faces <= 6:
		return Vector2i(3, 2)
	return Vector2i(4, 2)


func _cell_rect(cell: int) -> Rect2i:
	var grid := _grid()
	var widths := _splits(TEX, grid.x)
	var heights := _splits(TEX, grid.y)
	var col := cell % grid.x
	var row := int(floor(float(cell) / float(grid.x)))
	row = clampi(row, 0, grid.y - 1)
	var x := 0
	for index in col:
		x += widths[index]
	var y := 0
	for index in row:
		y += heights[index]
	return Rect2i(x, y, widths[col], heights[row])


func _splits(total: int, parts: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	var base := int(floor(float(total) / float(parts)))
	var extra := total - base * parts
	for index in parts:
		var bonus := 1 if index >= parts - extra else 0
		out.append(base + bonus)
	return out


func _cell_index_at_uv(uv: Vector2) -> int:
	var px := clampi(int(floor(uv.x * float(TEX))), 0, TEX - 1)
	var py := clampi(int(floor(uv.y * float(TEX))), 0, TEX - 1)
	for cell in _face_count():
		var rect := _cell_rect(cell)
		if px >= rect.position.x and px < rect.position.x + rect.size.x and py >= rect.position.y and py < rect.position.y + rect.size.y:
			return cell
	return -1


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
	return minf(_segment_distance_squared(point, a, b), minf(_segment_distance_squared(point, b, c), _segment_distance_squared(point, c, a)))


func _segment_distance_squared(point: Vector3, a: Vector3, b: Vector3) -> float:
	var edge := b - a
	var length_squared := edge.length_squared()
	if length_squared < 0.0000001:
		return point.distance_squared_to(a)
	var t := clampf((point - a).dot(edge) / length_squared, 0.0, 1.0)
	return point.distance_squared_to(a + edge * t)


static func _axis_meters(camera: Camera3D, origin: Vector3, direction: Vector3, relative: Vector2) -> float:
	var shift := _pixel_shift(camera, origin, direction)
	if shift.length_squared() < 0.001:
		return 0.0
	return relative.dot(shift) / shift.length_squared()


static func _pixel_shift(camera: Camera3D, origin: Vector3, world_step: Vector3) -> Vector2:
	if camera.is_position_behind(origin):
		return Vector2.ZERO
	return camera.unproject_position(origin + world_step) - camera.unproject_position(origin)


static func _walk_hits(node: Node, from: Vector3, dir: Vector3, state: Dictionary) -> void:
	if node is Terrain3D:
		return
	var node_name := str(node.name)
	if node_name == "Handles" or node_name == "ResizeHandle":
		return
	if node is Node3D and not (node as Node3D).is_visible_in_tree():
		return
	if node is MeshInstance3D and node.get_class() != "Terrain3D":
		var mesh_instance := node as MeshInstance3D
		if ray_hits_bounds(mesh_instance, from, dir, float(state.distance)):
			var hit := _mesh_hit(mesh_instance, from, dir, float(state.distance))
			if not hit.is_empty() and float(hit.distance) < float(state.distance):
				state.distance = hit.distance
				state.mesh = mesh_instance
				state.point = hit.point
	for child in node.get_children():
		_walk_hits(child, from, dir, state)


static func _mesh_hit(mesh_instance: MeshInstance3D, from: Vector3, dir: Vector3, max_distance: float) -> Dictionary:
	var mesh := mesh_instance.mesh
	if mesh == null:
		return {}
	if is_zero_approx(mesh_instance.global_transform.basis.determinant()):
		return {}
	var inverse := mesh_instance.global_transform.affine_inverse()
	var local_from: Vector3 = inverse * from
	var local_dir: Vector3 = inverse.basis * dir
	if local_dir.length_squared() < 0.0000001:
		return {}
	local_dir = local_dir.normalized()
	var closest := max_distance
	var point := Vector3.ZERO
	var found := false
	for surface in mesh.get_surface_count():
		var arrays: Array = mesh.surface_get_arrays(surface)
		if arrays.size() <= Mesh.ARRAY_VERTEX:
			continue
		var raw_vertices = arrays[Mesh.ARRAY_VERTEX]
		if not raw_vertices is PackedVector3Array:
			continue
		var vertices: PackedVector3Array = raw_vertices
		if vertices.is_empty():
			continue
		var raw_indices = arrays[Mesh.ARRAY_INDEX]
		var indices := PackedInt32Array()
		if raw_indices is PackedInt32Array:
			indices = raw_indices
		var triangles := indices.size() / 3 if not indices.is_empty() else vertices.size() / 3
		if triangles > 20000:
			continue
		for triangle in triangles:
			var a: Vector3
			var b: Vector3
			var c: Vector3
			if indices.size():
				var i0 := indices[triangle * 3]
				var i1 := indices[triangle * 3 + 1]
				var i2 := indices[triangle * 3 + 2]
				if i0 < 0 or i1 < 0 or i2 < 0 or i0 >= vertices.size() or i1 >= vertices.size() or i2 >= vertices.size():
					continue
				a = vertices[i0]
				b = vertices[i1]
				c = vertices[i2]
			else:
				a = vertices[triangle * 3]
				b = vertices[triangle * 3 + 1]
				c = vertices[triangle * 3 + 2]
			var hit = Geometry3D.ray_intersects_triangle(local_from, local_dir, a, b, c)
			if hit == null:
				continue
			var world_hit: Vector3 = mesh_instance.global_transform * hit
			var distance := from.distance_to(world_hit)
			if distance < closest:
				closest = distance
				point = world_hit
				found = true
	if not found:
		return {}
	return {"distance": closest, "point": point}


static func _image_from_texture(texture: Texture2D) -> Image:
	var image := texture.get_image()
	if image == null or image.is_empty():
		return null
	image = image.duplicate()
	if image.is_compressed():
		if image.decompress() != OK:
			return null
	if image.get_format() != Image.FORMAT_RGBA8:
		image.convert(Image.FORMAT_RGBA8)
	return image


static func _solid_image(color: Color) -> Image:
	var image := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	image.fill(color)
	return image

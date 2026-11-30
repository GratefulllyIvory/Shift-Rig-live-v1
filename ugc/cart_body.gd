extends Node

# Cage handles for the cart body mesh. Team 0 is the seeker.
# Wheels stay on their own meshes. The deck collision box is left alone.

const _CartPaint = preload("res://ugc/cart_paint.gd")
const SEEKER_TEAM := 0
const NEAREST := 4
const HANDLE_REACH := 4.0
const FLOOR_Y := 0.02
const CORNER_COLOR := Color(0.95, 0.78, 0.2)
const FACE_COLOR := Color(0.25, 0.45, 0.9)
const CROSS := 0.5
const BODY_COLOR := Color(0.94, 0.925, 0.90)

var points := PackedVector3Array()
var _rest := PackedVector3Array()
var _mesh: MeshInstance3D
var _source: ArrayMesh
var _rest_verts: PackedVector3Array
var _blank: StandardMaterial3D
var _bind_index := PackedInt32Array()
var _bind_weight := PackedFloat32Array()
var _handles: Node3D
var _shown := false
var _cart: Node
var _ready_cage := false


func setup(cart: Node) -> bool:
	if _ready_cage:
		return _mesh != null
	if cart == null or int(cart.get("team")) != SEEKER_TEAM:
		return false
	var body := _find_body(cart)
	if body == null or body.mesh == null:
		return false
	_cart = cart
	_mesh = body
	if not _capture_source(body):
		return false
	_rest = _cage_from_vertices(_rest_verts)
	_bind(_rest_verts, _rest)
	points = _rest.duplicate()
	if "body_cage" in cart and (cart.body_cage as PackedVector3Array).size() == points.size():
		points = (cart.body_cage as PackedVector3Array).duplicate()
	_ready_cage = true
	_apply(true)
	_sync_handles()
	return true


func handles_visible() -> bool:
	return _shown and _handles != null and _handles.visible


func set_handles_visible(on: bool) -> void:
	_shown = on
	if _handles:
		_handles.visible = on


func pick_handle(origin: Vector3, direction: Vector3) -> int:
	if not handles_visible() or _mesh == null:
		return -1
	var dir := direction
	if dir.length_squared() < 0.0000001:
		return -1
	dir = dir.normalized()
	var world_scale := _mesh.global_basis.get_scale().length() / sqrt(3.0)
	var radius := 0.28 * maxf(world_scale, 0.001)
	var best := -1
	var best_t := INF
	for index in points.size():
		var center := _handle_world(index)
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


func drag(camera: Camera3D, index: int, relative: Vector2) -> void:
	if camera == null or index < 0 or index >= points.size() or _mesh == null:
		return
	var delta := EditablePrimitive.plane_delta(camera, _handle_world(index), relative)
	var local_delta: Vector3 = _mesh.global_transform.affine_inverse().basis * delta
	move_handle(index, local_delta)


func move_handle(index: int, local_delta: Vector3) -> void:
	if index < 0 or index >= points.size() or local_delta.length_squared() < 0.0000000001:
		return
	var next := points.duplicate()
	next[index] = _limit_point(index, next[index] + local_delta)
	points = next
	_apply(false)


func apply_points(saved: PackedVector3Array, final: bool = true) -> void:
	if saved.size() != _rest.size():
		return
	points = saved.duplicate()
	_apply(final)


func points_copy() -> PackedVector3Array:
	return points.duplicate()


func _apply(final: bool) -> void:
	if _mesh == null or _source == null:
		return
	var deformed := _make_mesh(final)
	if deformed == null:
		return
	_mesh.mesh = deformed
	if _cart and "body_cage" in _cart:
		_cart.body_cage = points.duplicate()
	if final:
		_CartPaint.retarget(_mesh)
	_show_blank()
	_sync_handles()


func _make_mesh(_final: bool) -> ArrayMesh:
	# Keep the imported vertices, indices, and split normals. Rebuilding
	# normals welds the shell and the smoothed shading reads as a texture.
	var arrays: Array = _source.surface_get_arrays(0)
	arrays[Mesh.ARRAY_VERTEX] = _deform_vertices()
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	if mesh.get_surface_count() < 1:
		return null
	mesh.surface_set_material(0, _blank_material())
	return mesh


func _deform_vertices() -> PackedVector3Array:
	var verts := _rest_verts.duplicate()
	for index in verts.size():
		var moved: Vector3 = _rest_verts[index]
		var base := index * NEAREST
		for slot in NEAREST:
			var cage: int = _bind_index[base + slot]
			moved += (points[cage] - _rest[cage]) * _bind_weight[base + slot]
		verts[index] = moved
	return verts


func _limit_point(index: int, point: Vector3) -> Vector3:
	var reach := point - _rest[index]
	if reach.length() > HANDLE_REACH:
		point = _rest[index] + reach.normalized() * HANDLE_REACH
	if _mesh == null:
		return point
	var world: Vector3 = _mesh.global_transform * point
	var rest_world: Vector3 = _mesh.global_transform * _rest[index]
	var floor_y := minf(rest_world.y, FLOOR_Y)
	if world.y < floor_y:
		world.y = floor_y
		point = _mesh.global_transform.affine_inverse() * world
	return point


func _handle_world(index: int) -> Vector3:
	return _mesh.global_transform * _draw_point(index)


func _draw_point(index: int) -> Vector3:
	var center := _mean(points)
	var lift := points[index] - center
	if lift.length_squared() < 0.0001:
		return points[index]
	return points[index] + lift.normalized() * 0.35


func _sync_handles() -> void:
	if _mesh == null:
		return
	if _handles == null or not is_instance_valid(_handles) or _handles.get_child_count() != points.size():
		_rebuild_handles()
		return
	_handles.visible = _shown
	for index in points.size():
		(_handles.get_child(index) as Node3D).position = _draw_point(index)


func _rebuild_handles() -> void:
	if _mesh == null:
		return
	if _handles == null or not is_instance_valid(_handles):
		_handles = Node3D.new()
		_handles.name = "Handles"
		_mesh.add_child(_handles)
	for child in _handles.get_children():
		child.free()
	_handles.visible = _shown
	var corner_mesh := SphereMesh.new()
	corner_mesh.radius = 0.22
	corner_mesh.height = 0.44
	corner_mesh.radial_segments = 8
	corner_mesh.rings = 4
	var face_mesh := SphereMesh.new()
	face_mesh.radius = 0.16
	face_mesh.height = 0.32
	face_mesh.radial_segments = 8
	face_mesh.rings = 4
	for index in points.size():
		var marker := MeshInstance3D.new()
		marker.mesh = corner_mesh if index < 8 else face_mesh
		marker.material_override = _handle_material(CORNER_COLOR if index < 8 else FACE_COLOR)
		marker.position = _draw_point(index)
		_handles.add_child(marker)


func _handle_material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = color
	return material


func _capture_source(body: MeshInstance3D) -> bool:
	var pristine: Mesh = body.mesh
	var saved = body.get_meta("cart_paint_source") if body.has_meta("cart_paint_source") else null
	if saved is Mesh:
		pristine = saved
	if pristine == null or pristine.get_surface_count() < 1:
		return false
	var arrays: Array = pristine.surface_get_arrays(0)
	var raw = arrays[Mesh.ARRAY_VERTEX]
	if not (raw is PackedVector3Array) or (raw as PackedVector3Array).is_empty():
		return false
	_rest_verts = (raw as PackedVector3Array).duplicate()
	_source = ArrayMesh.new()
	_source.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var material := pristine.surface_get_material(0)
	if material:
		_source.surface_set_material(0, material)
	return true


func _bind(verts: PackedVector3Array, cage: PackedVector3Array) -> void:
	var count := verts.size()
	_bind_index.resize(count * NEAREST)
	_bind_weight.resize(count * NEAREST)
	var best_i := PackedInt32Array()
	var best_d := PackedFloat32Array()
	best_i.resize(NEAREST)
	best_d.resize(NEAREST)
	for index in count:
		for slot in NEAREST:
			best_d[slot] = INF
			best_i[slot] = 0
		var vertex: Vector3 = verts[index]
		for cage_index in cage.size():
			var dist := vertex.distance_squared_to(cage[cage_index])
			var worst := -1.0
			var worst_slot := 0
			for slot in NEAREST:
				if best_d[slot] > worst:
					worst = best_d[slot]
					worst_slot = slot
			if dist < worst:
				best_d[worst_slot] = dist
				best_i[worst_slot] = cage_index
		var exact := -1
		for slot in NEAREST:
			if best_d[slot] < 0.0000001:
				exact = slot
				break
		var total := 0.0
		var weights := PackedFloat32Array()
		weights.resize(NEAREST)
		for slot in NEAREST:
			var weight := 0.0
			if exact >= 0:
				weight = 1.0 if slot == exact else 0.0
			else:
				weight = 1.0 / pow(best_d[slot], 1.5)
			weights[slot] = weight
			total += weight
		if total <= 0.0:
			total = 1.0
		var base := index * NEAREST
		for slot in NEAREST:
			_bind_index[base + slot] = best_i[slot]
			_bind_weight[base + slot] = weights[slot] / total


func _show_blank() -> void:
	if _mesh == null or _mesh.get_meta("cart_paint_ready", false):
		return
	var current := _mesh.material_override
	if current is StandardMaterial3D:
		var existing := current as StandardMaterial3D
		if existing.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED and existing.albedo_texture == null and existing.albedo_color.is_equal_approx(BODY_COLOR) and existing.normal_texture == null:
			_mesh.set_meta("paint_albedo", BODY_COLOR)
			return
	_mesh.material_override = _blank_material()
	_mesh.set_meta("paint_albedo", BODY_COLOR)


func _blank_material() -> StandardMaterial3D:
	if _blank == null:
		_blank = StandardMaterial3D.new()
		_blank.albedo_color = BODY_COLOR
		_blank.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_blank.vertex_color_use_as_albedo = false
	return _blank


func _cage_from_vertices(verts: PackedVector3Array) -> PackedVector3Array:
	var bounds := AABB(verts[0], Vector3.ZERO)
	for vertex in verts:
		bounds = bounds.expand(vertex)
	var low := bounds.position
	var high := bounds.position + bounds.size
	var cage := PackedVector3Array()
	cage.resize(38)
	for index in 8:
		cage[index] = Vector3(
			high.x if (index & 1) != 0 else low.x,
			high.y if (index & 2) != 0 else low.y,
			high.z if (index & 4) != 0 else low.z
		)
	# Center, then the four arms of a plus on the face.
	var cross := [
		Vector2(0.0, 0.0),
		Vector2(-CROSS, 0.0), Vector2(CROSS, 0.0),
		Vector2(0.0, -CROSS), Vector2(0.0, CROSS),
	]
	for face in 6:
		var ids := _face_ids(face)
		var c0: Vector3 = cage[ids[0]]
		var c1: Vector3 = cage[ids[1]]
		var c2: Vector3 = cage[ids[2]]
		var c3: Vector3 = cage[ids[3]]
		for slot in 5:
			var uv: Vector2 = cross[slot]
			var along := (uv.x + 1.0) * 0.5
			var up := (uv.y + 1.0) * 0.5
			var bottom := c0.lerp(c1, along)
			var top := c3.lerp(c2, along)
			cage[8 + face * 5 + slot] = bottom.lerp(top, up)
	return cage


func _face_ids(face: int) -> PackedInt32Array:
	# p00, p10, p11, p01. Same corner order as the freeform box.
	match face:
		0:
			return PackedInt32Array([5, 1, 3, 7])
		1:
			return PackedInt32Array([0, 4, 6, 2])
		2:
			return PackedInt32Array([6, 7, 3, 2])
		3:
			return PackedInt32Array([0, 1, 5, 4])
		4:
			return PackedInt32Array([4, 5, 7, 6])
		_:
			return PackedInt32Array([1, 0, 2, 3])


func _find_body(cart: Node) -> MeshInstance3D:
	var best: MeshInstance3D
	var best_count := -1
	var pending: Array[Node] = [cart]
	while not pending.is_empty():
		var node: Node = pending.pop_back()
		if node != cart and _wheel_name(node.name):
			continue
		if node is MeshInstance3D and (node as MeshInstance3D).mesh:
			var mesh := (node as MeshInstance3D).mesh
			if mesh.get_surface_count() > 0:
				var arrays: Array = mesh.surface_get_arrays(0)
				var raw = arrays[Mesh.ARRAY_VERTEX]
				var count := (raw as PackedVector3Array).size() if raw is PackedVector3Array else 0
				if count > best_count:
					best_count = count
					best = node as MeshInstance3D
		for child in node.get_children():
			pending.append(child)
	return best


func _mean(data: PackedVector3Array) -> Vector3:
	if data.is_empty():
		return Vector3.ZERO
	var total := Vector3.ZERO
	for point in data:
		total += point
	return total / float(data.size())


func _wheel_name(node_name: String) -> bool:
	var lowered := node_name.to_lower()
	return lowered.begins_with("wheel") or lowered.contains("tire")

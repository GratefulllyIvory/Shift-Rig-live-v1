@tool
class_name EditableTetra
extends EditablePrimitive

@export_storage var corners: PackedVector3Array = PackedVector3Array():
	set(value):
		corners = value
		if _built and not _suspend:
			_rebuild()

@export_storage var edge_offsets: PackedVector3Array = PackedVector3Array():
	set(value):
		edge_offsets = value
		if _built and not _suspend:
			_rebuild()

@export_storage var face_lifts: PackedFloat32Array = PackedFloat32Array():
	set(value):
		face_lifts = value
		if _built and not _suspend:
			_rebuild()


func _type_name() -> String:
	return "Triangle"


func _needs_seed() -> bool:
	return corners.is_empty()


func _face_count() -> int:
	return 4


func _center_local() -> Vector3:
	if corners.is_empty():
		return Vector3.ZERO
	var total := Vector3.ZERO
	for point in corners:
		total += point
	return total / float(corners.size())


func _seed() -> void:
	# Flat on local -Y, apex at +Y. Base circumradius is the cell half-width,
	# so the triangle fills the cell height and stays inside the footprint.
	var half := span * 0.5
	var rise := half * sqrt(3.0) * 0.5
	var next := PackedVector3Array()
	next.append(Vector3(half, -half, 0.0))
	next.append(Vector3(-half * 0.5, -half, rise))
	next.append(Vector3(-half * 0.5, -half, -rise))
	next.append(Vector3(0.0, half, 0.0))
	corners = next
	var offsets := PackedVector3Array()
	offsets.resize(6)
	offsets.fill(Vector3.ZERO)
	edge_offsets = offsets
	var lifts := PackedFloat32Array()
	lifts.resize(4)
	lifts.fill(0.0)
	face_lifts = lifts


func _compose() -> void:
	for index in corners.size():
		_add_handle("corner", corners[index], _corner_axis(index), index)
	for edge_index in 6:
		_add_handle("edge", _edge_position(edge_index), _edge_axis(edge_index), edge_index)
	for face in 4:
		var loop: Array = _boundary(face)
		var center := _face_point(face, loop)
		var outward := _outward_face(face)
		_add_handle("face", center, outward, face)
		var border: Array = []
		var border_uv: Array = []
		for border_index in loop.size():
			border.append(loop[border_index])
			border_uv.append(_cell_uv(face, _ring_uv(border_index, loop.size())))
		_fill_polygon(border, border_uv, [center], [_cell_uv(face, Vector2.ZERO)], face, outward)


func _apply_free(kind: String, id: int, delta: Vector3) -> void:
	if kind == "corner" and id >= 0 and id < corners.size():
		_apply_axis(kind, id, delta.dot(_corner_axis(id)))
	elif kind == "edge" and id >= 0 and id < edge_offsets.size():
		_apply_axis(kind, id, delta.dot(_edge_axis(id)))


func _apply_axis(kind: String, id: int, distance: float) -> void:
	var axis := Vector3.UP
	var proposed := Vector3.ZERO
	if kind == "corner" and id >= 0 and id < corners.size():
		var moved := corners.duplicate()
		axis = _corner_axis(id)
		proposed = moved[id] + axis * distance
		proposed = _keep_outside(proposed, _opposite_centroid(id), moved[id])
		moved[id] = _clamp_local_point(proposed)
		corners = moved
		return
	if kind == "edge" and id >= 0 and id < edge_offsets.size():
		var pair := _edge_pair(id)
		var mid := (corners[pair.x] + corners[pair.y]) * 0.5
		axis = _edge_axis(id)
		proposed = _edge_position(id) + axis * distance
		proposed = _keep_outside(proposed, _center_local(), mid)
		proposed = _clamp_local_point(proposed)
		var offsets := edge_offsets.duplicate()
		offsets[id] = proposed - mid
		edge_offsets = offsets
		return
	if kind != "face" or id < 0 or id >= face_lifts.size():
		return
	var lifts := face_lifts.duplicate()
	lifts[id] = _lift_outside_center(id, lifts[id] + distance)
	face_lifts = lifts


func _corner_axis(id: int) -> Vector3:
	var radial := corners[id] - _opposite_centroid(id)
	if radial.length_squared() < 0.0000001:
		return Vector3.UP
	return radial.normalized()


func _edge_axis(id: int) -> Vector3:
	var radial := _edge_position(id) - _center_local()
	if radial.length_squared() < 0.0000001:
		return Vector3.UP
	return radial.normalized()


func _write_controls(data: Dictionary) -> void:
	data["corners"] = corners.duplicate()
	data["edge_offsets"] = edge_offsets.duplicate()
	data["face_lifts"] = face_lifts.duplicate()


func _read_controls(data: Dictionary) -> void:
	if data.has("corners"):
		corners = data.corners
	if data.has("edge_offsets"):
		edge_offsets = data.edge_offsets
	if data.has("face_lifts"):
		face_lifts = data.face_lifts


func _opposite_centroid(id: int) -> Vector3:
	var total := Vector3.ZERO
	var count := 0
	for index in corners.size():
		if index == id:
			continue
		total += corners[index]
		count += 1
	if count == 0:
		return Vector3.ZERO
	return total / float(count)


func _keep_outside(proposed: Vector3, anchor: Vector3, fallback: Vector3) -> Vector3:
	var axis := fallback - anchor
	if axis.length_squared() < 0.0000001:
		axis = proposed - anchor
	if axis.length_squared() < 0.0000001:
		axis = Vector3.UP
	axis = axis.normalized()
	var along := (proposed - anchor).dot(axis)
	if along < 0.02:
		proposed += axis * (0.02 - along)
	if proposed.distance_squared_to(anchor) < 0.02 * 0.02:
		proposed = anchor + axis * 0.02
	return proposed


func _lift_outside_center(face: int, lift: float) -> float:
	var loop: Array = _boundary(face)
	if loop.is_empty():
		return lift
	var total := Vector3.ZERO
	for point in loop:
		total += point
	var base: Vector3 = total / float(loop.size())
	var normal := _outward_face(face)
	var along := (base - _center_local()).dot(normal)
	return maxf(lift, 0.02 - along)


func _edge_position(index: int) -> Vector3:
	var pair := _edge_pair(index)
	var mid := (corners[pair.x] + corners[pair.y]) * 0.5
	if index >= 0 and index < edge_offsets.size():
		return mid + edge_offsets[index]
	return mid


func _boundary(face: int) -> Array:
	var ids := _face_ids(face)
	var a := ids[0]
	var b := ids[1]
	var c := ids[2]
	var normal := (corners[b] - corners[a]).cross(corners[c] - corners[a])
	if normal.dot(corners[_opposite(face)] - corners[a]) > 0.0:
		var swap := b
		b = c
		c = swap
	var ordered: Array[int] = [a, b, c]
	var loop: Array = []
	for index in 3:
		var from_id: int = ordered[index]
		var to_id: int = ordered[(index + 1) % 3]
		loop.append(corners[from_id])
		loop.append(_edge_position(_edge_index(from_id, to_id)))
	return _orient_outward(loop)


func _face_point(face: int, loop: Array) -> Vector3:
	var total := Vector3.ZERO
	for point in loop:
		total += point
	return total / float(loop.size()) + _outward_face(face) * face_lifts[face]


func _outward_face(face: int) -> Vector3:
	var ids := _face_ids(face)
	var a: Vector3 = corners[ids[0]]
	var b: Vector3 = corners[ids[1]]
	var c: Vector3 = corners[ids[2]]
	var normal := (b - a).cross(c - a)
	if normal.length_squared() < 0.0000001:
		return Vector3.UP
	normal = normal.normalized()
	if normal.dot(corners[_opposite(face)] - a) > 0.0:
		normal = -normal
	return normal


func _face_ids(face: int) -> PackedInt32Array:
	match face:
		0:
			return PackedInt32Array([0, 1, 2])
		1:
			return PackedInt32Array([0, 2, 3])
		2:
			return PackedInt32Array([0, 3, 1])
		_:
			return PackedInt32Array([1, 3, 2])


func _opposite(face: int) -> int:
	match face:
		0:
			return 3
		1:
			return 1
		2:
			return 2
		_:
			return 0


func _edge_pair(index: int) -> Vector2i:
	match index:
		0:
			return Vector2i(0, 1)
		1:
			return Vector2i(0, 2)
		2:
			return Vector2i(0, 3)
		3:
			return Vector2i(1, 2)
		4:
			return Vector2i(1, 3)
		_:
			return Vector2i(2, 3)


func _edge_index(a: int, b: int) -> int:
	var lo := mini(a, b)
	var hi := maxi(a, b)
	for index in 6:
		var pair := _edge_pair(index)
		if pair.x == lo and pair.y == hi:
			return index
	return 0


func _ring_uv(index: int, count: int) -> Vector2:
	var angle := TAU * float(index) / float(count)
	return Vector2(cos(angle), sin(angle)) * 0.85

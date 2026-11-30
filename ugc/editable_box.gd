@tool
class_name EditableBox
extends EditablePrimitive

const INNER := 0.33

@export_storage var corners: PackedVector3Array = PackedVector3Array():
	set(value):
		corners = value
		if _built and not _suspend:
			_rebuild()

@export_storage var face_lifts: PackedFloat32Array = PackedFloat32Array():
	set(value):
		face_lifts = value
		if _built and not _suspend:
			_rebuild()

func _type_name() -> String:
	return "Box"


func _needs_seed() -> bool:
	return corners.is_empty()


func _face_count() -> int:
	return 6


func _center_local() -> Vector3:
	if corners.is_empty():
		return Vector3.ZERO
	var total := Vector3.ZERO
	for point in corners:
		total += point
	return total / float(corners.size())


func _seed() -> void:
	var half := span * 0.5
	var next := PackedVector3Array()
	next.resize(8)
	for index in 8:
		var x := half if (index & 1) != 0 else -half
		var y := half if (index & 2) != 0 else -half
		var z := half if (index & 4) != 0 else -half
		next[index] = Vector3(x, y, z)
	corners = next
	var lifts := PackedFloat32Array()
	lifts.resize(24)
	lifts.fill(0.0)
	face_lifts = lifts


func _compose() -> void:
	var center := _center_local()
	for index in corners.size():
		_add_handle("corner", corners[index], _out_axis(corners[index], center), index)
	var layout := _layout()
	for face in 6:
		var ids := _face_ids(face)
		var outward := _outward(corners[ids[0]], corners[ids[1]], corners[ids[3]])
		var border: Array = []
		var border_uv: Array = []
		var inner: Array = []
		var inner_uv: Array = []
		for slot in layout.size():
			var uv: Vector2 = layout[slot]
			if slot >= 8:
				var lift := face_lifts[face * 4 + slot - 8]
				var raised := _surface_point(face, uv, lift)
				_add_handle("face", raised, outward, face * 4 + slot - 8)
				inner.append(raised)
				inner_uv.append(_cell_uv(face, uv))
			else:
				border.append(_surface_point(face, uv, 0.0))
				border_uv.append(_cell_uv(face, uv))
		_fill_polygon(border, border_uv, inner, inner_uv, face, outward)


func _apply_free(kind: String, id: int, delta: Vector3) -> void:
	if kind != "corner" or id < 0 or id >= corners.size():
		return
	var axis := _out_axis(corners[id], _center_local())
	_apply_axis(kind, id, delta.dot(axis))


func _apply_axis(kind: String, id: int, distance: float) -> void:
	if kind == "corner" and id >= 0 and id < corners.size():
		var moved := corners.duplicate()
		var center := _center_local()
		var axis := _out_axis(moved[id], center)
		var proposed: Vector3 = moved[id] + axis * distance
		var along := (proposed - center).dot(axis)
		if along < 0.02:
			proposed += axis * (0.02 - along)
		moved[id] = _clamp_local_point(proposed)
		corners = moved
		return
	if kind != "face" or id < 0 or id >= face_lifts.size():
		return
	var lifts := face_lifts.duplicate()
	lifts[id] = maxf(lifts[id] + distance, _min_face_lift(id))
	face_lifts = lifts


func _out_axis(point: Vector3, center: Vector3) -> Vector3:
	var radial := point - center
	if radial.length_squared() < 0.0000001:
		return Vector3.UP
	return radial.normalized()


func _min_face_lift(id: int) -> float:
	var face := int(float(id) / 4.0)
	var slot := 8 + (id % 4)
	var uv: Vector2 = _layout()[slot]
	var ids := _face_ids(face)
	var outward := _outward(corners[ids[0]], corners[ids[1]], corners[ids[3]])
	var base := _surface_point(face, uv, 0.0)
	return 0.02 - (base - _center_local()).dot(outward)


func _write_controls(data: Dictionary) -> void:
	data["corners"] = corners.duplicate()
	data["face_lifts"] = face_lifts.duplicate()


func _read_controls(data: Dictionary) -> void:
	if data.has("corners"):
		corners = data.corners
	if data.has("face_lifts"):
		face_lifts = data.face_lifts


func _surface_point(face: int, uv: Vector2, lift: float) -> Vector3:
	var ids := _face_ids(face)
	var c0: Vector3 = corners[ids[0]]
	var c1: Vector3 = corners[ids[1]]
	var c2: Vector3 = corners[ids[2]]
	var c3: Vector3 = corners[ids[3]]
	var s := (uv.x + 1.0) * 0.5
	var t := (uv.y + 1.0) * 0.5
	var bottom := c0.lerp(c1, s)
	var top := c3.lerp(c2, s)
	return bottom.lerp(top, t) + _outward(c0, c1, c3) * lift


func _outward(c0: Vector3, c1: Vector3, c3: Vector3) -> Vector3:
	var normal := (c1 - c0).cross(c3 - c0)
	if normal.length_squared() < 0.0000001:
		return Vector3.UP
	return normal.normalized()


func _face_ids(face: int) -> PackedInt32Array:
	# p00, p10, p11, p01. tangent × bitangent points out of the rest pose.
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


func _layout() -> Array:
	return [
		Vector2(-1, -1), Vector2(0, -1), Vector2(1, -1), Vector2(1, 0),
		Vector2(1, 1), Vector2(0, 1), Vector2(-1, 1), Vector2(-1, 0),
		Vector2(-INNER, -INNER), Vector2(INNER, -INNER), Vector2(INNER, INNER), Vector2(-INNER, INNER),
	]

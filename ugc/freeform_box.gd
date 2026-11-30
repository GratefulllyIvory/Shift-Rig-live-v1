@tool
class_name FreeformBox
extends FreeformEditable

const INNER := 0.33


func _type_name() -> String:
	return "Free Box"


func _face_count() -> int:
	return 6


func _center_local() -> Vector3:
	return _mean(0, 8)


func _seed() -> void:
	# Corner order matches EditableBox, so a freeform box starts on the same cube.
	var half := span * 0.5
	var next := PackedVector3Array()
	next.resize(32)
	for index in 8:
		var x := half if (index & 1) != 0 else -half
		var y := half if (index & 2) != 0 else -half
		var z := half if (index & 4) != 0 else -half
		next[index] = Vector3(x, y, z)
	var layout := _layout()
	for face in 6:
		for slot in 4:
			var uv: Vector2 = layout[8 + slot]
			next[8 + face * 4 + slot] = _surface_on(next, face, uv)
	points = next


func _compose() -> void:
	if points.size() != 32:
		_suspend = true
		_seed()
		_suspend = false
	for index in 8:
		_add_point("corner", index)
	var layout := _layout()
	for face in 6:
		var outward := _outward_of(points, face)
		var border: Array = []
		var border_uv: Array = []
		var inner: Array = []
		var inner_uv: Array = []
		for slot in layout.size():
			var uv: Vector2 = layout[slot]
			if slot >= 8:
				var id := 8 + face * 4 + slot - 8
				_add_point("face", id)
				inner.append(points[id])
				inner_uv.append(_cell_uv(face, uv))
			else:
				border.append(_surface_on(points, face, uv))
				border_uv.append(_cell_uv(face, uv))
		_fill_polygon(border, border_uv, inner, inner_uv, face, outward)


func _surface_on(data: PackedVector3Array, face: int, uv: Vector2) -> Vector3:
	var ids := _face_ids(face)
	var c0: Vector3 = data[ids[0]]
	var c1: Vector3 = data[ids[1]]
	var c2: Vector3 = data[ids[2]]
	var c3: Vector3 = data[ids[3]]
	var s := (uv.x + 1.0) * 0.5
	var t := (uv.y + 1.0) * 0.5
	var bottom := c0.lerp(c1, s)
	var top := c3.lerp(c2, s)
	return bottom.lerp(top, t)


func _outward_of(data: PackedVector3Array, face: int) -> Vector3:
	var ids := _face_ids(face)
	return _outward(data[ids[0]], data[ids[1]], data[ids[3]])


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

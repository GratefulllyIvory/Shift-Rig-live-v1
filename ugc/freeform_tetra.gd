@tool
class_name FreeformTetra
extends FreeformEditable


func _type_name() -> String:
	return "Free Triangle"


func _face_count() -> int:
	return 4


func _center_local() -> Vector3:
	return _mean(0, 4)


func _seed() -> void:
	# Rest pose matches EditableTetra: flat on local -Y, apex at +Y.
	var half := span * 0.5
	var rise := half * sqrt(3.0) * 0.5
	var next := PackedVector3Array()
	next.resize(14)
	next[0] = Vector3(half, -half, 0.0)
	next[1] = Vector3(-half * 0.5, -half, rise)
	next[2] = Vector3(-half * 0.5, -half, -rise)
	next[3] = Vector3(0.0, half, 0.0)
	for edge_index in 6:
		var pair := _edge_pair(edge_index)
		next[4 + edge_index] = (next[pair.x] + next[pair.y]) * 0.5
	points = next
	next = points.duplicate()
	for face in 4:
		var loop: Array = _boundary(face)
		if loop.is_empty():
			continue
		var total := Vector3.ZERO
		for point in loop:
			total += point
		next[10 + face] = total / float(loop.size())
	points = next


func _compose() -> void:
	if points.size() != 14:
		_suspend = true
		_seed()
		_suspend = false
	for index in 4:
		_add_point("corner", index)
	for edge_index in 6:
		_add_point("edge", 4 + edge_index)
	for face in 4:
		var loop: Array = _boundary(face)
		var center := points[10 + face]
		var outward := _outward_face(face)
		_add_point("face", 10 + face)
		var border: Array = []
		var border_uv: Array = []
		for border_index in loop.size():
			border.append(loop[border_index])
			border_uv.append(_cell_uv(face, _ring_uv(border_index, loop.size())))
		_fill_polygon(border, border_uv, [center], [_cell_uv(face, Vector2.ZERO)], face, outward)


func _boundary(face: int) -> Array:
	var ids := _face_ids(face)
	var a := ids[0]
	var b := ids[1]
	var c := ids[2]
	var normal := (points[b] - points[a]).cross(points[c] - points[a])
	if normal.dot(points[_opposite(face)] - points[a]) > 0.0:
		var swap := b
		b = c
		c = swap
	var ordered: Array[int] = [a, b, c]
	var loop: Array = []
	for index in 3:
		var from_id: int = ordered[index]
		var to_id: int = ordered[(index + 1) % 3]
		loop.append(points[from_id])
		loop.append(points[4 + _edge_index(from_id, to_id)])
	return _orient_outward(loop)


func _outward_face(face: int) -> Vector3:
	var ids := _face_ids(face)
	var a: Vector3 = points[ids[0]]
	var b: Vector3 = points[ids[1]]
	var c: Vector3 = points[ids[2]]
	var normal := (b - a).cross(c - a)
	if normal.length_squared() < 0.0000001:
		return Vector3.UP
	normal = normal.normalized()
	if normal.dot(points[_opposite(face)] - a) > 0.0:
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

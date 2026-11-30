@tool
class_name FreeformSphere
extends FreeformEditable

var _dirs := PackedVector3Array()


func _type_name() -> String:
	return "Free Sphere"


func _face_count() -> int:
	return 8


func _seed() -> void:
	# Thirty points in the same order as EditableSphere, free in space.
	var dirs := _make_dirs()
	var next := PackedVector3Array()
	var radius := span * 0.5
	for dir in dirs:
		next.append(dir * radius)
	points = next


func _compose() -> void:
	_dirs = _make_dirs()
	if points.size() != _dirs.size():
		_suspend = true
		_seed()
		_suspend = false
	for index in points.size():
		_add_point("radius", index)
	var face := 0
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				_add_octa_face(Vector3(sx, 0.0, 0.0), Vector3(0.0, sy, 0.0), Vector3(0.0, 0.0, sz), face)
				face += 1


func _add_octa_face(a: Vector3, b: Vector3, c: Vector3, face: int) -> void:
	var chain: Array[Vector3] = [a, b, c]
	var loop: Array = []
	for index in 3:
		var from_dir: Vector3 = chain[index]
		var to_dir: Vector3 = chain[(index + 1) % 3]
		loop.append(_point_on(from_dir))
		loop.append(_point_on(_between(from_dir, to_dir, 1.0 / 3.0)))
		loop.append(_point_on(_between(from_dir, to_dir, 2.0 / 3.0)))
	var fill := Vector3.ZERO
	for point in loop:
		fill += point
	fill /= float(loop.size())
	var border: Array = []
	var border_uv: Array = []
	for border_index in loop.size():
		border.append(loop[border_index])
		border_uv.append(_cell_uv(face, _ring_uv(border_index, loop.size())))
	var outward := _loop_normal(border)
	if outward.dot(fill - _center_local()) < 0.0:
		outward = -outward
	_fill_polygon(border, border_uv, [fill], [_cell_uv(face, Vector2.ZERO)], face, outward)


func _point_on(dir: Vector3) -> Vector3:
	# Match the rest-pose direction, so a moved point keeps its place in the mesh.
	return points[_dir_index(dir)]


func _dir_index(dir: Vector3) -> int:
	var needle := dir.normalized()
	var best := 0
	var score := -2.0
	for index in _dirs.size():
		var dot := _dirs[index].dot(needle)
		if dot > score:
			score = dot
			best = index
	return best


func _make_dirs() -> PackedVector3Array:
	var axes: Array[Vector3] = [
		Vector3(1, 0, 0), Vector3(-1, 0, 0),
		Vector3(0, 1, 0), Vector3(0, -1, 0),
		Vector3(0, 0, 1), Vector3(0, 0, -1),
	]
	var dirs := PackedVector3Array()
	for axis in axes:
		dirs.append(axis)
	for i in axes.size():
		for j in range(i + 1, axes.size()):
			if absf(axes[i].dot(axes[j])) > 0.01:
				continue
			dirs.append(_between(axes[i], axes[j], 1.0 / 3.0))
			dirs.append(_between(axes[i], axes[j], 2.0 / 3.0))
	return dirs


func _between(a: Vector3, b: Vector3, t: float) -> Vector3:
	return a.lerp(b, t).normalized()


func _ring_uv(index: int, count: int) -> Vector2:
	var angle := TAU * float(index) / float(count)
	return Vector2(cos(angle), sin(angle)) * 0.85

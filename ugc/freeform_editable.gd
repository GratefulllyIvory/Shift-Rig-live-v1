@tool
class_name FreeformEditable
extends EditablePrimitive

# Same handles as the extrude shapes. Each one is a point in space.
# The handle direction stays zero, so a drag moves that point across the view.
@export_storage var points: PackedVector3Array = PackedVector3Array():
	set(value):
		points = value
		if _built and not _suspend:
			_rebuild()


func _type_name() -> String:
	return "Freeform"


func _needs_seed() -> bool:
	return points.is_empty()


func _center_local() -> Vector3:
	return _mean(0, points.size())


func _apply_free(kind: String, id: int, delta: Vector3) -> void:
	if kind == "center" or id < 0 or id >= points.size():
		return
	var moved := points.duplicate()
	moved[id] = _clamp_local_point(moved[id] + delta)
	points = moved


func _write_controls(data: Dictionary) -> void:
	data["points"] = points.duplicate()


func _read_controls(data: Dictionary) -> void:
	if data.has("points"):
		points = data.points


func _add_point(kind: String, id: int) -> void:
	if id < 0 or id >= points.size():
		return
	_add_handle(kind, points[id], Vector3.ZERO, id)


func _mean(start: int, count: int) -> Vector3:
	if count <= 0 or points.is_empty():
		return Vector3.ZERO
	var last := mini(start + count, points.size())
	var total := Vector3.ZERO
	var used := 0
	for index in range(start, last):
		total += points[index]
		used += 1
	if used == 0:
		return Vector3.ZERO
	return total / float(used)

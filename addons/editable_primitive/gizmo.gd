@tool
extends EditorNode3DGizmoPlugin

var _plugin
var _drag_node: EditablePrimitive
var _drag_snapshot: Dictionary = {}


func setup(plugin) -> void:
	_plugin = plugin


func _init() -> void:
	_handle_material("corner_handle", Color(0.96, 0.82, 0.22))
	_handle_material("edge_handle", Color(0.95, 0.46, 0.16))
	_handle_material("face_handle", Color(0.28, 0.72, 0.95))
	_handle_material("center_handle", Color(0.96, 0.96, 0.96))


func _get_gizmo_name() -> String:
	return "Editable shape"


func _has_gizmo(node: Node3D) -> bool:
	return node is EditablePrimitive


func _redraw(gizmo: EditorNode3DGizmo) -> void:
	gizmo.clear()
	var node := gizmo.get_node_3d() as EditablePrimitive
	if node == null or _plugin == null or not _plugin.shape_handles_visible(node):
		return
	for kind in ["corner", "edge", "face", "center"]:
		var points := PackedVector3Array()
		var ids := PackedInt32Array()
		for index in node.handle_count():
			var bucket := node.handle_kind(index)
			if bucket == "radius":
				bucket = "face"
			if bucket != kind:
				continue
			points.append(node.handle_position(index))
			ids.append(index)
		if points.is_empty():
			continue
		# Local points. The gizmo instance uses the full node transform, so the
		# dots grow with scale. Billboard picking would leave them on the unscaled box.
		gizmo.add_handles(points, get_material(kind + "_handle", gizmo), ids, false, false)


func _get_handle_name(gizmo: EditorNode3DGizmo, handle_id: int, _secondary: bool) -> String:
	var node := gizmo.get_node_3d() as EditablePrimitive
	if node == null or handle_id < 0 or handle_id >= node.handle_count():
		return "Point"
	return node.handle_kind(handle_id).capitalize()


func _get_handle_value(gizmo: EditorNode3DGizmo, _handle_id: int, _secondary: bool) -> Variant:
	var node := gizmo.get_node_3d() as EditablePrimitive
	if node == null:
		return {}
	return node.control_snapshot()


func _begin_handle_action(gizmo: EditorNode3DGizmo, _handle_id: int, _secondary: bool) -> void:
	var node := gizmo.get_node_3d() as EditablePrimitive
	_drag_node = node
	if node:
		_drag_snapshot = node.control_snapshot()
	else:
		_drag_snapshot = {}


func _set_handle(gizmo: EditorNode3DGizmo, handle_id: int, _secondary: bool, camera: Camera3D, screen_pos: Vector2) -> void:
	var node := gizmo.get_node_3d() as EditablePrimitive
	if node == null or camera == null or handle_id < 0:
		return
	if _drag_node != node or _drag_snapshot.is_empty():
		_drag_node = node
		_drag_snapshot = node.control_snapshot()
	node.apply_snapshot(_drag_snapshot)
	if handle_id >= node.handle_count():
		return
	var origin: Vector3 = node.global_transform * node.handle_position(handle_id)
	var kind := node.handle_kind(handle_id)
	var direction := node.handle_direction(handle_id)
	if kind == "center" or direction.length_squared() < 0.0000001:
		var hit := EditablePrimitive.ray_on_view_plane(camera, screen_pos, origin)
		var delta := hit - origin
		if kind == "center":
			node.global_position += node.clamp_translation(delta)
		else:
			node.move_free(handle_id, EditablePrimitive.local_delta_from_world(node, delta))
	else:
		var world_distance := EditablePrimitive.ray_axis_distance(camera, screen_pos, origin, node.global_basis * direction)
		node.move_axis(handle_id, EditablePrimitive.local_axis_distance(node, direction, world_distance))
	_touch(node)


func _commit_handle(gizmo: EditorNode3DGizmo, _handle_id: int, _secondary: bool, restore: Variant, cancel: bool) -> void:
	var node := gizmo.get_node_3d() as EditablePrimitive
	_drag_snapshot = {}
	_drag_node = null
	if node == null:
		return
	if cancel:
		if restore is Dictionary:
			node.apply_snapshot(restore)
		_touch(node)
		return
	if _plugin == null or not restore is Dictionary:
		_touch(node)
		return
	var after: Dictionary = node.control_snapshot()
	var undo = _plugin.get_undo_redo()
	undo.create_action("Edit primitive")
	undo.add_do_method(node, "apply_snapshot", after)
	undo.add_undo_method(node, "apply_snapshot", restore)
	undo.commit_action(false)
	_touch(node)


func _handle_material(material_name: String, color: Color) -> void:
	# Billboard materials draw from the node origin and drop scale.
	create_handle_material(material_name, false)
	var material := get_material(material_name)
	if material:
		material.albedo_color = color


func _touch(node: Node3D) -> void:
	if node and node.has_method("update_gizmos"):
		node.update_gizmos()

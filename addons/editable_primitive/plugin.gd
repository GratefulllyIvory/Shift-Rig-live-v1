@tool
extends EditorPlugin

const _CartPaint = preload("res://ugc/cart_paint.gd")
const MODE_SHAPE := 0
const MODE_PAINT := 1
const MODE_COPY := 2
const MODE_ERASE := 3
const MODE_FACE := 4
const MODE_NAMES: PackedStringArray = ["Shape", "Paint", "Copy", "Erase", "Face"]
const _START_SPAN := 0.66
const _BRUSH_MIN := 2.0
const _BRUSH_MAX := 40.0
const _BRUSH_STEP := 2.0

var _panel: PanelContainer
var _scroll: ScrollContainer
var _hint: Label
var _mode := MODE_SHAPE
var _color := Color(0.86, 0.24, 0.18)
var _color_picker: ColorPicker
var _brush := 8.0
var _brush_shape := 0.75
var _brush_row: Container
var _brush_slider: Slider
var _shape_slider: Slider
var _color_row: HBoxContainer
var _brush_readout: Label
var _brush_minus: Button
var _brush_plus: Button
var _source_row: VBoxContainer
var _source_group: ButtonGroup
var _color_source: Button
var _texture_source: Button
var _source_preview: TextureRect
var _pick_texture: Button
var _texture_name: Label
var _file_dialog: EditorFileDialog
var _face_image: Image
var _face_path := ""
var _use_texture := false
var _paint_node: Node
var _dragging := false
var _handle := -1
var _watched: EditablePrimitive
var _before: Dictionary = {}
var _clipboard: Image
var _cart_before: Dictionary = {}
var _cart_node: Node
var _mode_buttons: Array[Button] = []
var _handles_gizmo


func _enter_tree() -> void:
	set_input_event_forwarding_always_enabled()
	_handles_gizmo = preload("res://addons/editable_primitive/gizmo.gd").new()
	_handles_gizmo.setup(self)
	add_node_3d_gizmo_plugin(_handles_gizmo)
	_build_panel()
	var selection := get_editor_interface().get_selection()
	if not selection.selection_changed.is_connected(_on_selection_changed):
		selection.selection_changed.connect(_on_selection_changed)
	_on_selection_changed()


func _exit_tree() -> void:
	if _watched and is_instance_valid(_watched):
		_watched.set_handles_visible(false)
	if _handles_gizmo:
		remove_node_3d_gizmo_plugin(_handles_gizmo)
		_handles_gizmo = null
	var selection := get_editor_interface().get_selection()
	if selection.selection_changed.is_connected(_on_selection_changed):
		selection.selection_changed.disconnect(_on_selection_changed)
	if _panel:
		remove_control_from_docks(_panel)
		_panel.queue_free()
		_panel = null


func _handles(object: Object) -> bool:
	return object is EditablePrimitive


func _input(event: InputEvent) -> void:
	# Runs before the 3D viewport. In Godot 4.6, camera Preview, Cinematic
	# Preview, a stuck drag, and an orthogonal view all drop right-click and
	# Shift+F before freelook can capture the mouse. Clear them on that gesture
	# so this same event still reaches freelook.
	if not _is_freelook_gesture(event):
		return
	var window := get_viewport()
	if window and window.gui_is_dragging():
		window.gui_cancel_drag()
	for index in range(4):
		var sub := get_editor_interface().get_editor_viewport_3d(index)
		if sub == null:
			continue
		var container := sub.get_parent()
		if container == null:
			continue
		var host := container.get_parent() as Control
		if host == null or not host.is_visible_in_tree():
			continue
		if event is InputEventMouseButton and not host.get_global_rect().has_point(host.get_global_mouse_position()):
			continue
		_release_camera_preview(host)
		_release_blocking_view_modes(host)
		_focus_freelook_surface(host)


func _is_freelook_gesture(event: InputEvent) -> bool:
	if event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		return button.pressed and button.button_index == MOUSE_BUTTON_RIGHT and not button.alt_pressed
	if event is InputEventKey:
		var key := event as InputEventKey
		return key.pressed and not key.echo and key.shift_pressed and not key.ctrl_pressed and not key.alt_pressed and not key.meta_pressed and (key.keycode == KEY_F or key.physical_keycode == KEY_F)
	return false


func _release_camera_preview(host: Node) -> void:
	var box := _find_preview_checkbox(host)
	if box and box.button_pressed:
		box.button_pressed = false


func _find_preview_checkbox(node: Node) -> CheckBox:
	if node is CheckBox and (node as CheckBox).text == "Preview":
		return node as CheckBox
	for child in node.get_children():
		var found := _find_preview_checkbox(child)
		if found:
			return found
	return null


func _release_blocking_view_modes(host: Node) -> void:
	var menu := _find_view_menu(host)
	if menu == null:
		return
	var popup := menu.get_popup()
	var orthogonal_id := -1
	var perspective_id := -1
	var cinematic_id := -1
	for item_index in popup.item_count:
		var text := popup.get_item_text(item_index)
		var item_id := popup.get_item_id(item_index)
		if text == "Orthogonal":
			orthogonal_id = item_id
		elif text == "Perspective":
			perspective_id = item_id
		elif text == "Cinematic Preview":
			cinematic_id = item_id
	if cinematic_id >= 0 and popup.is_item_checked(popup.get_item_index(cinematic_id)):
		popup.id_pressed.emit(cinematic_id)
	if orthogonal_id >= 0 and perspective_id >= 0 and popup.is_item_checked(popup.get_item_index(orthogonal_id)):
		popup.id_pressed.emit(perspective_id)


func _focus_freelook_surface(host: Node) -> void:
	var surface := _freelook_surface(host)
	if surface == null or surface.has_focus():
		return
	var owner := surface.get_viewport().gui_get_focus_owner()
	# Terrain brush boxes are LineEdits. Leaving focus there eats Shift+F.
	# Script typing keeps the key.
	if owner and _keeps_typing_focus(owner):
		return
	if owner:
		owner.release_focus()
	surface.grab_focus()


func _keeps_typing_focus(owner: Control) -> bool:
	if owner is CodeEdit or owner is TextEdit:
		return true
	var node: Node = owner
	while node:
		var kind := node.get_class()
		if kind == "ScriptEditor" or kind == "CodeTextEditor" or kind == "ScriptTextEditor":
			return true
		node = node.get_parent()
	return false


func _find_view_menu(node: Node) -> MenuButton:
	if node is MenuButton:
		var menu := node as MenuButton
		var popup := menu.get_popup()
		for item_index in popup.item_count:
			if popup.get_item_text(item_index) == "Perspective":
				return menu
	for child in node.get_children():
		var found := _find_view_menu(child)
		if found:
			return found
	return null


func _freelook_surface(host: Node) -> Control:
	for child in host.get_children():
		if child.get_class() == "Control":
			return child as Control
	return null


func _forward_3d_gui_input(camera: Camera3D, event: InputEvent) -> AfterGUIInput:
	if event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		if button.button_index != MOUSE_BUTTON_LEFT:
			return AFTER_GUI_INPUT_PASS
		if button.pressed:
			return _press(camera, button.position)
		var consumed := _dragging
		_release()
		return AFTER_GUI_INPUT_STOP if consumed else AFTER_GUI_INPUT_PASS
	if event is InputEventMouseMotion and _dragging:
		var motion := event as InputEventMouseMotion
		_drag(camera, motion.position, motion.relative)
		return AFTER_GUI_INPUT_STOP
	return AFTER_GUI_INPUT_PASS


func _press(camera: Camera3D, screen: Vector2) -> AfterGUIInput:
	if _mode == MODE_SHAPE:
		return AFTER_GUI_INPUT_PASS
	if _mode == MODE_FACE:
		if _apply_face(camera, screen):
			return AFTER_GUI_INPUT_STOP
		return AFTER_GUI_INPUT_PASS
	if _mode == MODE_PAINT or _mode == MODE_ERASE:
		if _stroke(camera, screen, true):
			_dragging = true
			return AFTER_GUI_INPUT_STOP
		return AFTER_GUI_INPUT_PASS
	if _copy_or_paste(camera, screen):
		return AFTER_GUI_INPUT_STOP
	return AFTER_GUI_INPUT_PASS


func _drag(camera: Camera3D, screen: Vector2, _relative: Vector2) -> void:
	if _mode == MODE_PAINT or _mode == MODE_ERASE:
		_stroke(camera, screen, false)


func _release() -> void:
	var undo = get_undo_redo()
	if _dragging and _cart_node and is_instance_valid(_cart_node) and _cart_node.has_method("apply_cart_paint_snapshot"):
		var cart_after: Dictionary = _CartPaint.snapshot(_cart_node)
		undo.create_action("Paint cart")
		undo.add_do_method(_cart_node, "apply_cart_paint_snapshot", cart_after)
		undo.add_undo_method(_cart_node, "apply_cart_paint_snapshot", _cart_before)
		undo.commit_action(false)
	elif _dragging and _paint_node and is_instance_valid(_paint_node) and not _before.is_empty():
		var after := _paint_snapshot(_paint_node)
		if not after.is_empty():
			undo.create_action("Edit primitive")
			undo.add_do_method(_paint_node, "apply_snapshot", after)
			undo.add_undo_method(_paint_node, "apply_snapshot", _before)
			undo.commit_action(false)
	_dragging = false
	_handle = -1
	_before = {}
	_cart_before = {}
	_cart_node = null
	_paint_node = null


func _stroke(camera: Camera3D, screen: Vector2, starting: bool) -> bool:
	var hit := _hit(camera, screen)
	if hit.get("mesh") is EditablePrimitive:
		var item := hit.mesh as EditablePrimitive
		if not _can_paint_shape(item):
			return false
		if starting:
			_before = item.control_snapshot()
			_paint_node = item
			_cart_node = null
			_cart_before = {}
			_watch(item)
		var local: Vector3 = item.global_transform.affine_inverse() * hit.point
		var face := item.nearest_face(local)
		if face < 0:
			return true
		var uv := item.uv_on_face(face, local)
		if _mode == MODE_ERASE:
			item.erase_at_uv(uv, _brush, _brush_shape)
		else:
			item.paint_at_uv(uv, _color, _brush, _brush_shape)
		return true
	if hit.get("mesh") is UGCBox:
		var box := hit.mesh as UGCBox
		if not _can_paint_shape(box):
			return false
		if box.get_paint_image() == null:
			return false
		if starting:
			_before = box.control_snapshot()
			_paint_node = box
			_cart_node = null
			_cart_before = {}
		var box_local: Vector3 = box.global_transform.affine_inverse() * hit.point
		var box_face := box.nearest_face(box_local)
		if box_face < 0:
			return true
		var box_uv := box.uv_on_face(box_face, box_local)
		if _mode == MODE_ERASE:
			box.erase_at_uv(box_uv, _brush, _brush_shape)
		else:
			box.paint_at_uv(box_uv, _color, _brush, _brush_shape)
		return true
	var cart_mesh := hit.get("mesh") as MeshInstance3D
	if cart_mesh == null or cart_mesh is UGCBox:
		return false
	var cart_root := _CartPaint.cart_of(cart_mesh)
	if cart_root == null or not cart_root.has_method("apply_cart_paint_snapshot"):
		return false
	var cart_before: Dictionary = {}
	if starting:
		cart_before = _CartPaint.snapshot(cart_root)
	var cart_from := camera.project_ray_origin(screen)
	var cart_dir := camera.project_ray_normal(screen)
	if not _CartPaint.paint(cart_root, cart_from, cart_dir, _color, _brush, _mode == MODE_ERASE, _brush_shape):
		return false
	if starting:
		_cart_node = cart_root
		_cart_before = cart_before
		_before = {}
	return true


func _paint_snapshot(node: Node) -> Dictionary:
	if node is EditablePrimitive:
		return (node as EditablePrimitive).control_snapshot()
	if node is UGCBox:
		return (node as UGCBox).control_snapshot()
	return {}


func _apply_face(camera: Camera3D, screen: Vector2) -> bool:
	var source := _face_source()
	if source == null:
		_set_hint("Pick a texture, or use the color square.")
		return true
	var hit := _hit(camera, screen)
	if hit.is_empty():
		_set_hint("Click a face.")
		return false
	var mesh := hit.mesh as MeshInstance3D
	if mesh == null:
		return false
	if mesh is EditablePrimitive:
		if not _can_paint_shape(mesh):
			_set_hint("Only shapes on the cart can be painted.")
			return true
		_fill_primitive(mesh as EditablePrimitive, hit.point, source)
		return true
	if mesh is UGCBox:
		if not _can_paint_shape(mesh):
			_set_hint("Only shapes on the cart can be painted.")
			return true
		var box := mesh as UGCBox
		if box.get_paint_image() == null:
			_set_hint("Click a shape face.")
			return true
		_fill_box(box, hit.point, source)
		return true
	var cart_root := _CartPaint.cart_of(mesh)
	if cart_root and cart_root.has_method("apply_cart_paint_snapshot"):
		_fill_cart_mesh(cart_root, mesh, camera, screen, source)
		return true
	_set_hint("Click a shape face.")
	return true


func _fill_primitive(item: EditablePrimitive, point: Vector3, source: Image) -> void:
	var local: Vector3 = item.global_transform.affine_inverse() * point
	var face := item.nearest_face(local)
	if face < 0:
		_set_hint("Click a face on the shape.")
		return
	var before := item.control_snapshot()
	item.apply_texture_to_face(source, face)
	var undo = get_undo_redo()
	undo.create_action("Paint face")
	undo.add_do_method(item, "apply_snapshot", item.control_snapshot())
	undo.add_undo_method(item, "apply_snapshot", before)
	undo.commit_action(false)
	_watch(item)
	_set_hint(_face_done_hint())


func _fill_box(box: UGCBox, point: Vector3, source: Image) -> void:
	var local: Vector3 = box.global_transform.affine_inverse() * point
	var face := box.nearest_face(local)
	if face < 0:
		_set_hint("Click a face on the shape.")
		return
	var before := box.control_snapshot()
	box.apply_texture_to_face(source, face)
	var undo = get_undo_redo()
	undo.create_action("Paint face")
	undo.add_do_method(box, "apply_snapshot", box.control_snapshot())
	undo.add_undo_method(box, "apply_snapshot", before)
	undo.commit_action(false)
	_set_hint(_face_done_hint())


func _fill_cart_mesh(cart_root: Node, mesh: MeshInstance3D, camera: Camera3D, screen: Vector2, source: Image) -> void:
	var from := camera.project_ray_origin(screen)
	var dir := camera.project_ray_normal(screen)
	var before: Dictionary = _CartPaint.snapshot(cart_root)
	if not _CartPaint.fill_mesh(mesh, from, dir, source):
		_set_hint("Click a face on that surface.")
		return
	var undo = get_undo_redo()
	undo.create_action("Paint face")
	undo.add_do_method(cart_root, "apply_cart_paint_snapshot", _CartPaint.snapshot(cart_root))
	undo.add_undo_method(cart_root, "apply_cart_paint_snapshot", before)
	undo.commit_action(false)
	_set_hint(_face_done_hint())


func _face_done_hint() -> String:
	if _use_texture and _face_path != "":
		return "Filled that face with %s. Paint draws over it. Erase brings this fill back." % _face_path.get_file()
	return "Filled that face with the color square. Paint draws over it. Erase brings this fill back."


func _face_source() -> Image:
	if _use_texture and _face_image != null and not _face_image.is_empty():
		return _face_image
	var image := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	image.fill(_color)
	return image


func _copy_or_paste(camera: Camera3D, screen: Vector2) -> bool:
	var hit := _hit(camera, screen)
	if hit.is_empty():
		_set_hint("Click an object to copy.")
		return false
	var mesh := hit.mesh as MeshInstance3D
	if mesh == null:
		_set_hint("Click an object to copy.")
		return true
	if _clipboard != null:
		if _CartPaint.cart_of(mesh) == null and not _scene_without_cart():
			_set_hint("Only shapes on the cart can be painted.")
			return true
		_paste_object(mesh)
		return true
	var image := _CartPaint.copy_object(mesh)
	if image == null:
		image = EditablePrimitive.image_from_mesh(mesh)
	if image == null:
		_set_hint("That object has no texture to copy.")
		return true
	_clipboard = image
	_set_hint("Copied %s. Click an object to paste it on." % mesh.name)
	return true


func _paste_object(mesh: MeshInstance3D) -> void:
	var cart_root := _CartPaint.cart_of(mesh)
	var edit := mesh as EditablePrimitive
	var box := mesh as UGCBox
	var before_cart: Dictionary = {}
	var before_edit: Dictionary = {}
	var before_box: Dictionary = {}
	var before_mesh: Dictionary = {}
	if edit:
		before_edit = edit.control_snapshot()
	elif box:
		before_box = box.control_snapshot()
	elif cart_root and cart_root.has_method("apply_cart_paint_snapshot"):
		before_cart = _CartPaint.snapshot(cart_root)
	else:
		before_mesh = _CartPaint.mesh_snapshot(mesh)
	var pasted := _CartPaint.apply_to_tree(mesh, _clipboard)
	if pasted <= 0:
		_set_hint("That object has nothing to texture.")
		return
	var undo = get_undo_redo()
	undo.create_action("Paste texture")
	if edit:
		undo.add_do_method(edit, "apply_snapshot", edit.control_snapshot())
		undo.add_undo_method(edit, "apply_snapshot", before_edit)
	elif box:
		undo.add_do_method(box, "apply_snapshot", box.control_snapshot())
		undo.add_undo_method(box, "apply_snapshot", before_box)
	elif cart_root and cart_root.has_method("apply_cart_paint_snapshot"):
		undo.add_do_method(cart_root, "apply_cart_paint_snapshot", _CartPaint.snapshot(cart_root))
		undo.add_undo_method(cart_root, "apply_cart_paint_snapshot", before_cart)
	else:
		undo.add_do_method(self, "_restore_mesh_snapshot", mesh, _CartPaint.mesh_snapshot(mesh))
		undo.add_undo_method(self, "_restore_mesh_snapshot", mesh, before_mesh)
	undo.commit_action(false)
	_set_hint("Pasted onto %s." % mesh.name)


func _restore_mesh_snapshot(mesh: MeshInstance3D, data: Dictionary) -> void:
	_CartPaint.apply_mesh_snapshot(mesh, data)


# Map scenery stays unpainted. A shape scene with no cart still paints.
func _can_paint_shape(node: Node) -> bool:
	if _CartPaint.cart_of(node) != null:
		return true
	return _scene_without_cart()


func _scene_without_cart() -> bool:
	var root := get_editor_interface().get_edited_scene_root()
	if root == null:
		return false
	if root.has_method("ugc_mount"):
		return false
	for child in root.get_children():
		if child.has_method("ugc_mount"):
			return false
	return true


func _hit(camera: Camera3D, screen: Vector2) -> Dictionary:
	var root := get_editor_interface().get_edited_scene_root()
	if root == null:
		return {}
	var from := camera.project_ray_origin(screen)
	var direction := camera.project_ray_normal(screen)
	return EditablePrimitive.closest_hit(root, from, direction, 800.0)


func _add_kind(kind: int) -> void:
	var root := get_editor_interface().get_edited_scene_root()
	if root == null or not root is Node3D:
		_set_hint("Open a 3D scene to add a shape.")
		return
	var item: EditablePrimitive
	if kind == 1:
		item = EditableTetra.new()
	elif kind == 2:
		item = EditableSphere.new()
	elif kind == 3:
		item = FreeformBox.new()
	elif kind == 4:
		item = FreeformTetra.new()
	elif kind == 5:
		item = FreeformSphere.new()
	else:
		item = EditableBox.new()
	item.setup(_START_SPAN)
	var xform := Transform3D(Basis.IDENTITY, _spawn_position(root as Node3D))
	var undo := get_undo_redo()
	undo.create_action("Add editable shape")
	undo.add_do_method(self, "_commit_add", item, root, xform)
	undo.add_undo_method(self, "_commit_remove", item)
	undo.commit_action()


func _commit_add(item: EditablePrimitive, root: Node, xform: Transform3D) -> void:
	if item.get_parent() == null:
		root.add_child(item)
	item.owner = root
	item.global_transform = xform
	item.setup(_START_SPAN)
	var selection := get_editor_interface().get_selection()
	selection.clear()
	selection.add_node(item)
	_watch(item)


func _commit_remove(item: EditablePrimitive) -> void:
	if item and is_instance_valid(item):
		item.set_handles_visible(false)
		if item.get_parent():
			item.get_parent().remove_child(item)
		item.owner = null
	if _watched == item:
		_watched = null


func _spawn_position(root: Node3D) -> Vector3:
	var viewport := get_editor_interface().get_editor_viewport_3d(0)
	if viewport:
		var camera := viewport.get_camera_3d()
		if camera:
			return camera.global_position - camera.global_basis.z * 2.0
	return root.global_position + Vector3(0.0, 0.2, 0.0)


func _on_selection_changed() -> void:
	var found: EditablePrimitive = null
	for node in get_editor_interface().get_selection().get_selected_nodes():
		if node is EditablePrimitive:
			found = node
			break
	_watch(found)


func shape_handles_visible(node: Node) -> bool:
	if _mode != MODE_SHAPE or node == null:
		return false
	return get_editor_interface().get_selection().get_selected_nodes().has(node)


func _watch(item: EditablePrimitive) -> void:
	var previous := _watched
	if previous and is_instance_valid(previous) and previous != item:
		previous.set_handles_visible(false)
	_watched = item
	if _watched and is_instance_valid(_watched):
		_watched.set_handles_visible(false)
	if previous and is_instance_valid(previous):
		_touch_gizmo(previous)
	if _watched and is_instance_valid(_watched) and _watched != previous:
		_touch_gizmo(_watched)
	_refresh_hint()


func _touch_gizmo(node: Node3D) -> void:
	if node and node.has_method("update_gizmos"):
		node.update_gizmos()


func _set_mode(mode: int) -> void:
	_mode = mode
	for index in _mode_buttons.size():
		_mode_buttons[index].set_pressed_no_signal(index == _mode)
	_watch(_watched)
	_refresh_hint()


func _on_paint_color(color: Color) -> void:
	_color = color
	if _mode == MODE_FACE and not _use_texture:
		_refresh_hint()


func _build_panel() -> void:
	_panel = PanelContainer.new()
	_panel.name = "EditablePrimitives"
	_panel.custom_minimum_size = Vector2(260, 280)
	_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll = ScrollContainer.new()
	_scroll.name = "ToolScroll"
	_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_panel.add_child(_scroll)
	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.add_theme_constant_override("margin_left", 8)
	margin.add_theme_constant_override("margin_right", 8)
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_bottom", 8)
	_scroll.add_child(margin)
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 6)
	margin.add_child(column)
	column.add_child(_label("Extrude"))
	var add_row := HBoxContainer.new()
	column.add_child(add_row)
	for kind in ["Box", "Triangle", "Sphere"]:
		_add_shape_button(add_row, kind, add_row.get_child_count())
	column.add_child(_label("Freeform"))
	var free_row := HBoxContainer.new()
	column.add_child(free_row)
	for kind in ["Box", "Triangle", "Sphere"]:
		_add_shape_button(free_row, kind, 3 + free_row.get_child_count())
	column.add_child(_label("Tool"))
	var tools := HFlowContainer.new()
	tools.add_theme_constant_override("h_separation", 4)
	tools.add_theme_constant_override("v_separation", 4)
	column.add_child(tools)
	var group := ButtonGroup.new()
	for index in MODE_NAMES.size():
		var button := Button.new()
		button.text = MODE_NAMES[index]
		button.toggle_mode = true
		button.button_group = group
		button.focus_mode = Control.FOCUS_NONE
		button.set_pressed_no_signal(index == _mode)
		button.pressed.connect(_set_mode.bind(index))
		_mode_buttons.append(button)
		tools.add_child(button)
	_color_row = HBoxContainer.new()
	_color_row.name = "ColorBrush"
	_color_row.add_theme_constant_override("separation", 6)
	_color_picker = _make_color_picker(_color)
	_color_picker.color_changed.connect(_on_paint_color)
	_color_row.add_child(_color_picker)
	_color_row.add_child(_make_brush_row())
	column.add_child(_color_row)
	column.add_child(_make_source_row())
	_hint = Label.new()
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint.custom_minimum_size = Vector2(180, 0)
	column.add_child(_hint)
	add_control_to_dock(DOCK_SLOT_RIGHT_UL, _panel)
	_refresh_hint()


func _make_source_row() -> VBoxContainer:
	var block := VBoxContainer.new()
	block.name = "FaceSource"
	block.visible = false
	block.add_theme_constant_override("separation", 4)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	_source_group = ButtonGroup.new()
	_color_source = _make_source_button("Color")
	_color_source.set_pressed_no_signal(true)
	_color_source.pressed.connect(_set_face_source.bind(false))
	row.add_child(_color_source)
	_texture_source = _make_source_button("Texture")
	_texture_source.pressed.connect(_set_face_source.bind(true))
	row.add_child(_texture_source)
	block.add_child(row)
	_source_preview = TextureRect.new()
	_source_preview.custom_minimum_size = Vector2(72, 72)
	_source_preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_source_preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_source_preview.visible = false
	block.add_child(_source_preview)
	_pick_texture = Button.new()
	_pick_texture.text = "Select texture"
	_pick_texture.focus_mode = Control.FOCUS_NONE
	_pick_texture.pressed.connect(_open_texture_dialog)
	block.add_child(_pick_texture)
	_texture_name = Label.new()
	_texture_name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_texture_name.text = "Color square"
	block.add_child(_texture_name)
	_file_dialog = EditorFileDialog.new()
	_file_dialog.title = "Select face texture"
	_file_dialog.file_mode = EditorFileDialog.FILE_MODE_OPEN_FILE
	_file_dialog.access = EditorFileDialog.ACCESS_FILESYSTEM
	_file_dialog.filters = PackedStringArray(["*.png, *.jpg, *.jpeg, *.webp ; Image"])
	_file_dialog.current_dir = ProjectSettings.globalize_path("res://")
	_file_dialog.file_selected.connect(_on_texture_file)
	_file_dialog.canceled.connect(_on_texture_canceled)
	add_child(_file_dialog)
	_source_row = block
	return block


func _make_source_button(text: String) -> Button:
	var button := Button.new()
	button.text = text
	button.toggle_mode = true
	button.button_group = _source_group
	button.focus_mode = Control.FOCUS_NONE
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return button


func _set_face_source(use_texture: bool) -> void:
	if use_texture and (_face_image == null or _face_image.is_empty()):
		if _color_source:
			_color_source.set_pressed_no_signal(true)
		if _texture_source:
			_texture_source.set_pressed_no_signal(false)
		_open_texture_dialog()
		return
	_use_texture = use_texture
	_refresh_source_preview()
	_refresh_hint()


func _open_texture_dialog() -> void:
	if _file_dialog:
		_file_dialog.popup_centered_ratio(0.55)


func _on_texture_canceled() -> void:
	if _face_image == null or _face_image.is_empty():
		_use_texture = false
		if _color_source:
			_color_source.set_pressed_no_signal(true)
		if _texture_source:
			_texture_source.set_pressed_no_signal(false)
		_refresh_source_preview()
		_refresh_hint()


func _on_texture_file(path: String) -> void:
	var image := Image.new()
	var err := image.load(path)
	if err != OK:
		_set_hint("That file did not load.")
		_on_texture_canceled()
		return
	if image.is_compressed() and image.decompress() != OK:
		_set_hint("That file did not load.")
		_on_texture_canceled()
		return
	if image.get_format() != Image.FORMAT_RGBA8:
		image.convert(Image.FORMAT_RGBA8)
	_face_image = image
	_face_path = path
	_use_texture = true
	if _texture_source:
		_texture_source.set_pressed_no_signal(true)
	if _color_source:
		_color_source.set_pressed_no_signal(false)
	_refresh_source_preview()
	_refresh_hint()


func _refresh_source_preview() -> void:
	var showing := _use_texture and _face_image != null and not _face_image.is_empty()
	if _source_preview:
		_source_preview.visible = showing
		if showing:
			_source_preview.texture = ImageTexture.create_from_image(_face_image)
	if _texture_name:
		if showing:
			_texture_name.text = _face_path.get_file()
		else:
			_texture_name.text = "Color square"


func _make_brush_row() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.name = "BrushSize"
	row.visible = false
	row.add_theme_constant_override("separation", 4)
	row.custom_minimum_size = Vector2(72, 176)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_child(_make_size_column())
	row.add_child(_make_shape_column())
	_brush_row = row
	return row


func _make_size_column() -> VBoxContainer:
	var block := VBoxContainer.new()
	block.add_theme_constant_override("separation", 2)
	block.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_brush_plus = Button.new()
	_brush_plus.name = "BrushPlus"
	_brush_plus.text = "+"
	_brush_plus.focus_mode = Control.FOCUS_NONE
	_brush_plus.custom_minimum_size = Vector2(28, 28)
	_brush_plus.pressed.connect(_nudge_brush.bind(1.0))
	block.add_child(_brush_plus)
	_brush_slider = VSlider.new()
	_brush_slider.name = "BrushSlider"
	_brush_slider.min_value = _BRUSH_MIN
	_brush_slider.max_value = _BRUSH_MAX
	_brush_slider.step = _BRUSH_STEP
	_brush_slider.value = _brush
	_brush_slider.focus_mode = Control.FOCUS_NONE
	_brush_slider.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_brush_slider.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_brush_slider.custom_minimum_size = Vector2(28, 80)
	_brush_slider.value_changed.connect(_on_brush_slider)
	block.add_child(_brush_slider)
	_brush_readout = Label.new()
	_brush_readout.name = "BrushValue"
	_brush_readout.text = str(int(_brush))
	_brush_readout.custom_minimum_size = Vector2(36, 18)
	_brush_readout.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	block.add_child(_brush_readout)
	_brush_minus = Button.new()
	_brush_minus.name = "BrushMinus"
	_brush_minus.text = "-"
	_brush_minus.focus_mode = Control.FOCUS_NONE
	_brush_minus.custom_minimum_size = Vector2(28, 28)
	_brush_minus.pressed.connect(_nudge_brush.bind(-1.0))
	block.add_child(_brush_minus)
	return block


func _make_shape_column() -> VBoxContainer:
	var block := VBoxContainer.new()
	block.name = "BrushShape"
	block.add_theme_constant_override("separation", 2)
	block.size_flags_vertical = Control.SIZE_EXPAND_FILL
	block.add_child(_brush_spacer(28))
	_shape_slider = _make_shape_slider()
	block.add_child(_shape_slider)
	block.add_child(_brush_spacer(18))
	block.add_child(_brush_spacer(28))
	return block


func _make_shape_slider() -> VSlider:
	var slider := VSlider.new()
	slider.name = "BrushShapeSlider"
	slider.min_value = 0.0
	slider.max_value = 1.0
	slider.step = 0.001
	slider.value = _brush_shape
	slider.tick_count = 5
	slider.ticks_on_borders = false
	slider.ticks_position = Slider.TICK_POSITION_CENTER
	var tick := Image.create(14, 3, false, Image.FORMAT_RGBA8)
	tick.fill(Color(0.95, 0.94, 0.88))
	slider.add_theme_icon_override("tick", ImageTexture.create_from_image(tick))
	slider.focus_mode = Control.FOCUS_NONE
	slider.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	slider.size_flags_vertical = Control.SIZE_EXPAND_FILL
	slider.custom_minimum_size = Vector2(28, 80)
	slider.value_changed.connect(_on_shape_slider)
	slider.drag_ended.connect(_on_shape_drag_ended)
	return slider


func _brush_spacer(height: int) -> Control:
	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, height)
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return spacer


func _nudge_brush(steps: float) -> void:
	_set_brush_size(_brush + steps * _BRUSH_STEP)


func _on_brush_slider(value: float) -> void:
	_set_brush_size(value)


func _set_brush_size(value: float) -> void:
	_brush = clampf(value, _BRUSH_MIN, _BRUSH_MAX)
	if _brush_slider and not is_equal_approx(_brush_slider.value, _brush):
		_brush_slider.set_value_no_signal(_brush)
	if _brush_readout:
		_brush_readout.text = str(int(_brush))
	if _brush_minus:
		_brush_minus.disabled = _brush <= _BRUSH_MIN + 0.001
	if _brush_plus:
		_brush_plus.disabled = _brush >= _BRUSH_MAX - 0.001
	_refresh_hint()


func _on_shape_slider(value: float) -> void:
	_set_brush_shape(value)


func _on_shape_drag_ended(_changed: bool) -> void:
	if _shape_slider:
		_set_brush_shape(_shape_slider.value)


func _set_brush_shape(value: float) -> void:
	_brush_shape = _CartPaint.snap_brush_shape(value)
	if _shape_slider and not is_equal_approx(_shape_slider.value, _brush_shape):
		_shape_slider.set_value_no_signal(_brush_shape)


func _make_color_picker(color: Color) -> ColorPicker:
	var picker := ColorPicker.new()
	picker.color = color
	picker.edit_alpha = false
	picker.edit_intensity = false
	picker.color_modes_visible = false
	picker.presets_visible = false
	picker.sampler_visible = false
	picker.hex_visible = false
	picker.sliders_visible = false
	picker.picker_shape = ColorPicker.SHAPE_HSV_RECTANGLE
	picker.custom_minimum_size = Vector2(176, 176)
	return picker


func _add_shape_button(row: HBoxContainer, text: String, kind: int) -> void:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(_add_kind.bind(kind))
	row.add_child(button)


func _label(text: String) -> Label:
	var label := Label.new()
	label.text = text
	return label


func _refresh_hint() -> void:
	if _brush_row:
		_brush_row.visible = _mode == MODE_PAINT or _mode == MODE_ERASE
	if _source_row:
		_source_row.visible = _mode == MODE_FACE
	if _scroll and _color_row and (_mode == MODE_PAINT or _mode == MODE_ERASE or _mode == MODE_FACE):
		_scroll.ensure_control_visible.call_deferred(_color_row)
	match _mode:
		MODE_SHAPE:
			if _watched is FreeformEditable:
				_set_hint("Colored points move across the view: yellow corners, orange edges, blue faces. White moves the whole shape.")
			else:
				_set_hint("Select a shape. Colored points push straight in or out: yellow corners, orange edges, blue faces. White moves the whole shape.")
		MODE_PAINT:
			_set_hint("Paint stays on the surface you touch, including a face fill and the tires. Brush %d. The upper notch on the bar beside it is a circle. Below that the brush gets taller, and above it the brush gets wider." % int(_brush))
		MODE_COPY:
			_set_hint("Click an object to copy its texture. Paste covers that object and its children. Each wheel pastes on its own.")
		MODE_ERASE:
			_set_hint("Erase back toward the face fill or the last paste. Brush %d. The upper notch on the bar beside it is a circle. Below that the brush gets taller, and above it the brush gets wider." % int(_brush))
		MODE_FACE:
			if _use_texture and _face_path != "":
				_set_hint("Click a face. %s fills that whole face. Paint draws over it with the same brush. The upper notch on that bar is a circle." % _face_path.get_file())
			else:
				_set_hint("Click a face. The color square fills that whole face. Paint draws over it with the same brush. The upper notch on that bar is a circle.")


func _set_hint(text: String) -> void:
	if _hint:
		_hint.text = text

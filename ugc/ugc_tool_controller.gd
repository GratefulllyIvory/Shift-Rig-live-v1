class_name UGCToolController
extends Node

const _CartPaint = preload("res://ugc/cart_paint.gd")
const _CartBody = preload("res://ugc/cart_body.gd")
const UiSkin = preload("res://Scripts/ui_skin.gd")
const MODE_PLACE := 0
const MODE_SHAPE := 1
const MODE_COPY := 2
const MODE_PAINT := 3
const MODE_ERASE := 4
const MODE_DELETE := 5
const MODE_RESIZE := 6
const MODE_MOVE := 7
const MODE_BODY := 8
const MODE_NAMES: PackedStringArray = ["Place", "Shape", "Copy", "Paint", "Erase", "Delete", "Resize", "Move", "Body"]
const _BOX_SIZE := Vector3(0.66, 0.66, 0.66)
const _TOUCH_GAP := 0.004
const PLACE_BOX := 0
const PLACE_TRI := 1
const PLACE_SPHERE := 2
const PLACE_NAMES: PackedStringArray = ["Box", "Tri", "Sphere"]
const _BRUSH_MIN := 2.0
const _BRUSH_MAX := 40.0
const _BRUSH_STEP := 2.0
# World meters past the outer rubber. The circle is the same in every
# horizontal direction.
const _MOVE_PAST_EDGE := 0.10

@export var start_in_build_mode := false
@export var keep_build_mode := false
@export var spawn_copy_samples := true
# Bot hiders place through this controller without a second dock or build keys.
@export var show_dock := true
@export var aim_on_ready := false
@export var aim_from := Vector3(0, 2.4, 7)
@export var aim_target := Vector3(0, 0.4, 0)

var _build_mode := false
var _mode := MODE_PLACE
var _clipboard: Image
var _clipboard_name := ""
var _selected: UGCBox
var _selected_edit: EditablePrimitive
var _pressing := false
var _drag_box: UGCBox
var _drag_edit: EditablePrimitive
var _drag_body
var _drag_node: Node3D
var _move_lock_y := 0.0
var _body
var _drag_handle := -1
var _drag_frames := 0
var _brush_radius := 8.0
var _brush_shape := 0.75
var _paint_color := Color(0.86, 0.24, 0.18)
var _place_kind := PLACE_BOX
var _cart_node: Node
var _ui_layer: CanvasLayer
var _dock: PanelContainer
var _tools_body: VBoxContainer
var _build_button: Button
var _paint_i := 0
var _undo_button: Button
var _placed: Array[Node3D] = []
var _undo: Array[Dictionary] = []
var _gesture: Dictionary = {}
var _mode_buttons: Array[Button] = []
var _place_buttons: Array[Button] = []
var _color_row: HBoxContainer
var _color_picker: ColorPicker
var _hint: Label
var _brush_row: Container
var _brush_slider: Slider
var _shape_slider: Slider
var _brush_readout: Label
var _brush_minus: Button
var _brush_plus: Button
var _resize_handle: MeshInstance3D

func is_build_mode() -> bool:
	return _build_mode


func _ready() -> void:
	if show_dock:
		_build_ui()
	# Samples are parented to the scene root. That root is still entering the
	# tree during this _ready, so the add has to wait until setup finishes.
	if spawn_copy_samples:
		_add_copy_samples.call_deferred()
	if aim_on_ready:
		var camera := get_viewport().get_camera_3d()
		if camera:
			camera.global_position = aim_from
			camera.look_at(aim_target, Vector3.UP)
	set_build_mode(start_in_build_mode)
	_set_mode(MODE_PLACE)
	_prepare_seeker.call_deferred()


func image_from_mesh(mesh_instance: MeshInstance3D) -> Image:
	if mesh_instance == null:
		return null
	if mesh_instance is UGCBox:
		var boxed := (mesh_instance as UGCBox).copy_image()
		if boxed:
			return boxed.duplicate()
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


func _unhandled_input(event: InputEvent) -> void:
	if not show_dock:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var key := event as InputEventKey
		if key.keycode == KEY_B:
			if keep_build_mode:
				set_build_mode(true)
			else:
				set_build_mode(not _build_mode)
			get_viewport().set_input_as_handled()
			return
		if _build_mode and key.keycode >= KEY_1 and key.keycode < KEY_1 + MODE_NAMES.size():
			_set_mode(key.keycode - KEY_1)
			get_viewport().set_input_as_handled()
			return
		if _build_mode and (key.keycode == KEY_DELETE or key.keycode == KEY_BACKSPACE):
			_delete_selected()
			get_viewport().set_input_as_handled()
			return
		if _build_mode and key.keycode == KEY_Z and key.ctrl_pressed:
			undo_last_box()
			get_viewport().set_input_as_handled()
			return
	if not _build_mode:
		return
	if event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		if button.button_index == MOUSE_BUTTON_LEFT:
			if button.pressed:
				_pressing = true
				_begin_pointer(button.position)
			else:
				_pressing = false
				_end_pointer()
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and _pressing:
		_drag_pointer((event as InputEventMouseMotion).relative)


func set_build_mode(on: bool) -> void:
	if keep_build_mode:
		on = true
	_build_mode = on
	if _build_button:
		_build_button.set_pressed_no_signal(on)
	if _tools_body:
		_tools_body.visible = on
	_fit_dock()
	for button in _mode_buttons:
		button.disabled = not on
	for button in _place_buttons:
		button.disabled = not on
	if _undo_button:
		_undo_button.disabled = not on
	if not on:
		_pressing = false
		_end_pointer()
	_refresh_handles()
	_apply_seeker_button()
	_refresh_hint()


func _set_mode(mode: int) -> void:
	if mode == MODE_BODY and not _is_seeker():
		mode = MODE_PLACE
	_mode = clampi(mode, 0, MODE_NAMES.size() - 1)
	for index in _mode_buttons.size():
		_mode_buttons[index].set_pressed_no_signal(index == _mode)
	_refresh_handles()
	_refresh_hint()


func _prepare_seeker() -> void:
	_ensure_body()
	_apply_seeker_button()
	_refresh_handles()


func _ensure_body() -> void:
	var cart := _cart()
	if cart == null or not _is_seeker():
		if _body and is_instance_valid(_body):
			_body.set_handles_visible(false)
		return
	if _body == null or not is_instance_valid(_body):
		var existing := cart.get_node_or_null("CartBody")
		_body = existing if existing else _CartBody.new()
		if existing == null:
			_body.name = "CartBody"
			cart.add_child(_body)
	if not _body.setup(cart):
		_body.queue_free()
		_body = null


func _is_seeker() -> bool:
	var cart := _cart()
	return cart != null and int(cart.get("team")) == _CartBody.SEEKER_TEAM


func _apply_seeker_button() -> void:
	if _mode_buttons.size() <= MODE_BODY:
		return
	var button := _mode_buttons[MODE_BODY]
	var seeker := _is_seeker()
	button.visible = seeker
	button.disabled = not _build_mode or not seeker


func _begin_body(screen_position: Vector2) -> void:
	_ensure_body()
	if _body == null or not is_instance_valid(_body) or not _body.handles_visible():
		_set_hint("Body handles are the seeker's tool.")
		return
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	var picked: int = _body.pick_handle(camera.project_ray_origin(screen_position), camera.project_ray_normal(screen_position))
	if picked < 0:
		_set_hint("Drag a yellow corner or a point on the blue cross. The wheels stay put.")
		return
	_drag_body = _body
	_drag_handle = picked
	_drag_frames = 0


func _remember_body() -> void:
	if _gesture.has("body_points"):
		return
	_remember_cart()
	if _body == null or not is_instance_valid(_body):
		return
	_gesture["body_node"] = _body
	_gesture["body_points"] = _body.points_copy()


func _begin_pointer(screen_position: Vector2) -> void:
	_begin_gesture()
	var hit := _place_hit(screen_position) if _mode == MODE_PLACE else _physics_hit(screen_position)
	match _mode:
		MODE_PLACE:
			_place_on_deck(hit)
		MODE_SHAPE:
			_begin_shape(screen_position, hit)
		MODE_COPY:
			_copy_or_paste(screen_position, hit)
		MODE_PAINT, MODE_ERASE:
			_paint_hit(screen_position, hit, _mode == MODE_ERASE)
		MODE_DELETE:
			_delete_hit(hit)
		MODE_RESIZE:
			_begin_resize(hit)
		MODE_MOVE:
			_begin_move(hit)
		MODE_BODY:
			_begin_body(screen_position)


func _place_on_deck(hit: Dictionary) -> void:
	var cart := _cart()
	if cart == null or hit.is_empty():
		_set_hint("Click the flat top of the cart.")
		return
	var support: Node3D = _ugc_from_hit(hit)
	if support == null:
		support = _edit_from_hit(hit)
	var on_cart := _hit_is_cart(hit, cart)
	if support == null and not on_cart:
		_set_hint("Click the flat top of the cart or a shape.")
		return
	if support == null:
		var check: Dictionary = cart.call("deck_placement", hit.position, hit.normal, _BOX_SIZE)
		if check.is_empty():
			_set_hint("Shapes sit on the cart's flat top.")
			return
	var placed := place_editable_at(cart, hit.position, hit.normal, support, _place_kind)
	if placed == null:
		_set_hint("That spot is full.")


func place_box_at(cart: Node, world_point: Vector3, world_normal: Vector3, support: Node3D) -> UGCBox:
	var mount: Node3D = cart.call("ugc_mount")
	var placed := _resolve_slot(cart as Node3D, mount, world_point, world_normal, support)
	if placed.is_empty():
		return null
	var box := UGCBox.new()
	box.setup(_BOX_SIZE)
	mount.add_child(box)
	_seat_on_mount(box, mount, placed.position)
	_placed.append(box)
	_push_action({"placed": box})
	_select(box)
	var stacked := support != null and is_instance_valid(support) and _mount_vector(mount, world_normal).y > 0.75
	if stacked:
		_set_hint("Placed on top.")
	else:
		_set_hint("Placed beside the others.")
	return box


func place_editable_at(cart: Node, world_point: Vector3, world_normal: Vector3, support: Node3D, kind: int) -> EditablePrimitive:
	var mount: Node3D = cart.call("ugc_mount")
	var placed := _resolve_slot(cart as Node3D, mount, world_point, world_normal, support)
	if placed.is_empty():
		return null
	var item: EditablePrimitive = _new_editable(kind)
	item.setup(_BOX_SIZE.x)
	mount.add_child(item)
	_seat_on_mount(item, mount, placed.position)
	_placed.append(item)
	_push_action({"placed": item})
	_select(item)
	var stacked := support != null and is_instance_valid(support) and _mount_vector(mount, world_normal).y > 0.75
	if kind == PLACE_TRI:
		_set_hint("Placed a triangle.")
	elif kind == PLACE_SPHERE:
		_set_hint("Placed a sphere.")
	elif stacked:
		_set_hint("Placed a box on top.")
	else:
		_set_hint("Placed an editable box.")
	return item


func deck_span(cart: Node) -> Vector2i:
	var mount: Node3D = cart.call("ugc_mount")
	if mount == null:
		return Vector2i.ZERO
	var deck := _deck_mount(cart as Node3D, mount)
	if deck.is_empty():
		return Vector2i.ZERO
	return Vector2i(int(deck.columns), int(deck.rows))


# Same deck grid a click uses. Layer 0 sits on the cart. A higher layer needs
# a shape in the cell under it, the way a stacked click does.
func place_on_deck(cart: Node, column: int, row: int, layer: int, kind: int) -> EditablePrimitive:
	var mount: Node3D = cart.call("ugc_mount")
	if mount == null:
		return null
	var body := cart as Node3D
	var deck := _deck_mount(body, mount)
	if deck.is_empty():
		return null
	var cell := Vector3i(column, layer, row)
	var half := _BOX_SIZE * 0.5
	if not _cell_open(mount, deck, cell, half):
		return null
	var item: EditablePrimitive = _new_editable(kind)
	item.setup(_BOX_SIZE.x)
	mount.add_child(item)
	var world_pos: Vector3 = mount.global_transform * _cell_center(deck, cell)
	_seat_on_mount(item, mount, world_pos)
	_placed.append(item)
	if show_dock:
		_push_action({"placed": item})
		_select(item)
		if kind == PLACE_TRI:
			_set_hint("Placed a triangle.")
		elif kind == PLACE_SPHERE:
			_set_hint("Placed a sphere.")
		elif layer > 0:
			_set_hint("Placed a box on top.")
		else:
			_set_hint("Placed an editable box.")
	return item


# CartPaint walks the cart and skips the mount. The shapes get the same image
# through the paste each primitive already uses.
func paint_cover(cart: Node, source: Image) -> int:
	if cart == null or source == null or source.is_empty():
		return 0
	var count := _CartPaint.apply_to_tree(cart, source)
	var mount := cart.get_node_or_null("UGCMount")
	if mount == null:
		return count
	for child in mount.get_children():
		if child is EditablePrimitive:
			(child as EditablePrimitive).apply_texture(source)
			count += 1
		elif child is UGCBox:
			(child as UGCBox).apply_texture(source)
			count += 1
	return count


# The mount follows the pitched deck and the chassis bank. A child with an
# identity basis keeps its bottom flat on that surface while the cart is tilted.
func _seat_on_mount(item: Node3D, mount: Node3D, world_pos: Vector3) -> void:
	var local_pos: Vector3 = mount.global_transform.affine_inverse() * world_pos
	item.transform = Transform3D(Basis.IDENTITY, local_pos)


func _new_editable(kind: int) -> EditablePrimitive:
	if kind == PLACE_TRI:
		return EditableTetra.new()
	if kind == PLACE_SPHERE:
		return EditableSphere.new()
	return EditableBox.new()


func undo_last_box() -> bool:
	while not _undo.is_empty():
		var entry: Dictionary = _undo.pop_back()
		if entry.has("deleted"):
			if _restore_deleted(entry):
				return true
			_release_deleted(entry)
			continue
		if entry.has("placed"):
			if _undo_placed(entry.placed as Node3D):
				return true
			continue
		if _restore_action(entry):
			_set_hint("Undid the last paint and shape.")
			return true
	_set_hint("Nothing to undo.")
	return false


func _undo_placed(block: Node3D) -> bool:
	if block == null or not is_instance_valid(block):
		return false
	_placed.erase(block)
	_clear_block_state(block)
	block.queue_free()
	var previous := _latest_placed()
	if previous:
		_select(previous)
	_set_hint("Undid the last shape.")
	return true


func _delete_selected() -> void:
	var block: Node3D = null
	if _selected_edit and is_instance_valid(_selected_edit):
		block = _selected_edit
	elif _selected and is_instance_valid(_selected):
		block = _selected
	if block and _is_cart_placement(block):
		_delete_placed(block)
		return
	_set_hint("Click a shape on the cart. The cart and its wheels stay.")


func _delete_hit(hit: Dictionary) -> void:
	var block := _placed_from_hit(hit)
	if block:
		_delete_placed(block)
		return
	if _hit_is_protected(hit):
		_set_hint("The cart and its wheels stay.")
		return
	_set_hint("Click a shape on the cart.")


func _placed_from_hit(hit: Dictionary) -> Node3D:
	var edit := _edit_from_hit(hit)
	if edit and _is_cart_placement(edit):
		return edit
	var box := _ugc_from_hit(hit)
	if box and _is_cart_placement(box):
		return box
	return null


func _delete_placed(block: Node3D) -> void:
	if block == null or not is_instance_valid(block) or block.is_queued_for_deletion():
		return
	if not _is_cart_placement(block):
		_set_hint("The cart and its wheels stay.")
		return
	var parent := block.get_parent()
	if parent == null:
		return
	var index := block.get_index()
	var placed_index := _placed.find(block)
	_clear_block_state(block)
	parent.remove_child(block)
	if placed_index >= 0:
		_placed.remove_at(placed_index)
	_push_action({
		"deleted": block,
		"parent": parent,
		"index": index,
		"placed_index": placed_index,
	})
	var previous := _latest_placed()
	if previous:
		_select(previous)
	_set_hint("Removed %s." % block.name)


func _restore_deleted(entry: Dictionary) -> bool:
	var block: Node3D = entry.get("deleted")
	var parent: Node = entry.get("parent")
	if block == null or not is_instance_valid(block):
		return false
	if parent == null or not is_instance_valid(parent) or not parent.is_inside_tree():
		return false
	if block.get_parent() == null:
		parent.add_child(block)
		var index := clampi(int(entry.get("index", parent.get_child_count() - 1)), 0, parent.get_child_count() - 1)
		parent.move_child(block, index)
	var placed_index := int(entry.get("placed_index", -1))
	if placed_index >= 0 and block not in _placed:
		_placed.insert(clampi(placed_index, 0, _placed.size()), block)
	_select(block)
	_set_hint("Undid the last delete.")
	return true


func _release_deleted(entry: Dictionary) -> void:
	var block: Node = entry.get("deleted")
	if block and is_instance_valid(block) and block.get_parent() == null:
		block.free()


func _clear_block_state(block: Node3D) -> void:
	if _drag_box == block:
		_drag_box = null
		_drag_handle = -1
	if _drag_edit == block:
		_drag_edit = null
		_drag_handle = -1
	if _selected == block:
		_selected = null
	if _selected_edit == block:
		_selected_edit = null
	if block.has_method("set_highlighted"):
		block.call("set_highlighted", false)
	_sync_resize_handle()


func _is_cart_placement(node: Node) -> bool:
	if not (node is UGCBox or node is EditablePrimitive):
		return false
	var cart := _cart()
	if cart == null:
		return false
	var mount := cart.get_node_or_null("UGCMount")
	if mount == null:
		return false
	var current := node
	while current:
		if current == mount:
			return true
		if _is_wheel_name(str(current.name)) or current == cart:
			return false
		current = current.get_parent()
	return false


func _hit_is_protected(hit: Dictionary) -> bool:
	if hit.is_empty():
		return false
	var cart := _cart()
	var node := hit.collider as Node
	while node:
		if _is_wheel_name(str(node.name)):
			return true
		if cart and node == cart:
			return true
		node = node.get_parent()
	return false


func _is_wheel_name(node_name: String) -> bool:
	var lname := node_name.to_lower()
	return lname.begins_with("wheel") or lname.contains("tire")


func _push_action(entry: Dictionary) -> void:
	if entry.is_empty():
		return
	_undo.append(entry)
	while _undo.size() > 16:
		_release_deleted(_undo.pop_front())


func _begin_gesture() -> void:
	_gesture = {}


func _remember_cart() -> void:
	if _gesture.has("cart"):
		return
	var cart := _cart()
	if cart == null:
		return
	_gesture["cart_node"] = cart
	_gesture["cart"] = _CartPaint.snapshot(cart)


func _remember_edit(item: EditablePrimitive) -> void:
	if item == null:
		return
	if not _gesture.has("edits"):
		_gesture["edits"] = []
	for row in _gesture.edits:
		if row.node == item:
			return
	_gesture.edits.append({"node": item, "data": item.control_snapshot()})


func _remember_box(box: UGCBox) -> void:
	if box == null:
		return
	if not _gesture.has("boxes"):
		_gesture["boxes"] = []
	for row in _gesture.boxes:
		if row.node == box:
			return
	_gesture.boxes.append({"node": box, "data": box.control_snapshot()})


func _remember_mesh(mesh_instance: MeshInstance3D) -> void:
	if mesh_instance == null or mesh_instance is EditablePrimitive or mesh_instance is UGCBox:
		return
	var cart := _CartPaint.cart_of(mesh_instance)
	if cart:
		_remember_cart()
		return
	if not _gesture.has("meshes"):
		_gesture["meshes"] = []
	for row in _gesture.meshes:
		if row.node == mesh_instance:
			return
	_gesture.meshes.append({"node": mesh_instance, "data": _CartPaint.mesh_snapshot(mesh_instance)})


func _remember_branch(node: Node) -> void:
	if node == null:
		return
	if node is EditablePrimitive:
		_remember_edit(node as EditablePrimitive)
	elif node is UGCBox:
		_remember_box(node as UGCBox)
	elif node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		_remember_mesh(node as MeshInstance3D)
	for child in node.get_children():
		if _CartPaint.skip_paste_child(node, child):
			continue
		_remember_branch(child)


func _commit_gesture() -> void:
	if _gesture.is_empty():
		return
	_push_action(_gesture.duplicate(true))
	_gesture = {}


func _restore_action(entry: Dictionary) -> bool:
	var restored := false
	var cart: Node = entry.get("cart_node")
	if cart and is_instance_valid(cart) and entry.has("cart"):
		_CartPaint.apply_snapshot(cart, entry.cart)
		restored = true
	for row in entry.get("edits", []):
		var item: EditablePrimitive = row.node
		if item and is_instance_valid(item):
			item.apply_snapshot(row.data)
			restored = true
	for row in entry.get("boxes", []):
		var box: UGCBox = row.node
		if box and is_instance_valid(box):
			box.apply_snapshot(row.data)
			restored = true
	for row in entry.get("meshes", []):
		var mesh_instance: MeshInstance3D = row.node
		if mesh_instance and is_instance_valid(mesh_instance):
			_CartPaint.apply_mesh_snapshot(mesh_instance, row.data)
			restored = true
	var body = entry.get("body_node")
	if body and is_instance_valid(body) and entry.has("body_points"):
		body.apply_points(entry.body_points, true)
		restored = true
	return restored


func _latest_placed() -> Node3D:
	for index in range(_placed.size() - 1, -1, -1):
		var box := _placed[index]
		if box and is_instance_valid(box) and not box.is_queued_for_deletion():
			return box
	return null


func _resolve_slot(cart: Node3D, mount: Node3D, world_point: Vector3, world_normal: Vector3, support: Node3D) -> Dictionary:
	var deck := _deck_mount(cart, mount)
	if deck.is_empty():
		return {}
	var half := _BOX_SIZE * 0.5
	if support != null and is_instance_valid(support):
		var support_mount: Vector3 = mount.global_transform.affine_inverse() * support.global_position
		var cell := _cell_index(deck, support_mount)
		var normal_mount := _mount_vector(mount, world_normal)
		if normal_mount.y > 0.75:
			cell.y += 1
		elif absf(normal_mount.x) >= absf(normal_mount.z):
			cell.x += 1 if normal_mount.x >= 0.0 else -1
		else:
			cell.z += 1 if normal_mount.z >= 0.0 else -1
		if not _cell_open(mount, deck, cell, half):
			return {}
		return {"position": mount.global_transform * _cell_center(deck, cell)}
	var point_mount: Vector3 = mount.global_transform.affine_inverse() * world_point
	var free := _nearest_open_cell(mount, deck, point_mount, half)
	if free.is_empty():
		return {}
	return {"position": mount.global_transform * free.center}


func _deck_mount(cart: Node3D, mount: Node3D) -> Dictionary:
	var shape_node := cart.get_node_or_null("CollisionShape3D2") as CollisionShape3D
	if shape_node == null or not (shape_node.shape is BoxShape3D):
		return {}
	var box_shape := shape_node.shape as BoxShape3D
	var top_local := shape_node.transform * Vector3(0.0, box_shape.size.y * 0.5, 0.0)
	var top_world: Vector3 = cart.global_transform * top_local
	var top_mount: Vector3 = mount.global_transform.affine_inverse() * top_world
	var body_scale := cart.global_basis.get_scale().abs()
	var span_x := box_shape.size.x * body_scale.x
	var span_z := box_shape.size.z * body_scale.z
	var columns := int(floor(span_x / _BOX_SIZE.x))
	var rows := int(floor(span_z / _BOX_SIZE.z))
	if columns < 1 or rows < 1:
		return {}
	return {
		"surface_y": top_mount.y,
		"origin_x": top_mount.x - (columns - 1) * 0.5 * _BOX_SIZE.x,
		"origin_z": top_mount.z - (rows - 1) * 0.5 * _BOX_SIZE.z,
		"columns": columns,
		"rows": rows,
	}


func _cell_index(deck: Dictionary, mount_pos: Vector3) -> Vector3i:
	return Vector3i(
		int(round((mount_pos.x - float(deck.origin_x)) / _BOX_SIZE.x)),
		int(round((mount_pos.y - float(deck.surface_y) - _BOX_SIZE.y * 0.5) / _BOX_SIZE.y)),
		int(round((mount_pos.z - float(deck.origin_z)) / _BOX_SIZE.z))
	)


func _cell_center(deck: Dictionary, cell: Vector3i) -> Vector3:
	return Vector3(
		float(deck.origin_x) + cell.x * _BOX_SIZE.x,
		float(deck.surface_y) + (cell.y + 0.5) * _BOX_SIZE.y,
		float(deck.origin_z) + cell.z * _BOX_SIZE.z
	)


func _nearest_open_cell(mount: Node3D, deck: Dictionary, point_mount: Vector3, half: Vector3) -> Dictionary:
	var best := {}
	var best_distance := INF
	var reach := _BOX_SIZE.x * 1.2
	for column in int(deck.columns):
		for row in int(deck.rows):
			var cell := Vector3i(column, 0, row)
			if not _cell_open(mount, deck, cell, half):
				continue
			var center := _cell_center(deck, cell)
			var distance := Vector2(center.x - point_mount.x, center.z - point_mount.z).length()
			if distance < best_distance:
				best_distance = distance
				best = {"center": center}
	if best.is_empty() or best_distance > reach:
		return {}
	return best


func _cell_open(mount: Node3D, deck: Dictionary, cell: Vector3i, half: Vector3) -> bool:
	if cell.x < 0 or cell.z < 0 or cell.y < 0 or cell.y > 8:
		return false
	if cell.x >= int(deck.columns) or cell.z >= int(deck.rows):
		return false
	if cell.y > 0 and _box_at_cell(mount, deck, Vector3i(cell.x, cell.y - 1, cell.z)) == null:
		return false
	var center := _cell_center(deck, cell)
	return not _overlaps(mount, center, half)


func _box_at_cell(mount: Node3D, deck: Dictionary, cell: Vector3i) -> Node3D:
	for block in _mounted_blocks(mount):
		var mount_pos: Vector3 = mount.global_transform.affine_inverse() * block.global_position
		if _cell_index(deck, mount_pos) == cell:
			return block
	return null


func _overlaps(mount: Node3D, center: Vector3, half: Vector3) -> bool:
	var low := center - half
	var high := center + half
	for block in _mounted_blocks(mount):
		var bounds := _block_bounds(block, mount)
		if bounds.is_empty():
			continue
		var box_low: Vector3 = bounds.low
		var box_high: Vector3 = bounds.high
		if _ranges_overlap(low.x, high.x, box_low.x, box_high.x) and _ranges_overlap(low.y, high.y, box_low.y, box_high.y) and _ranges_overlap(low.z, high.z, box_low.z, box_high.z):
			return true
	return false


func _ranges_overlap(a0: float, a1: float, b0: float, b1: float) -> bool:
	# A shared face is side by side. Only a real intersection counts.
	return a0 < b1 - _TOUCH_GAP and a1 > b0 + _TOUCH_GAP


func _block_bounds(block: Node3D, mount: Node3D) -> Dictionary:
	var points := _block_points(block)
	if points.is_empty():
		return {}
	var inverse := mount.global_transform.affine_inverse()
	var low := Vector3(INF, INF, INF)
	var high := Vector3(-INF, -INF, -INF)
	for point in points:
		var local: Vector3 = inverse * (block.global_transform * point)
		low.x = minf(low.x, local.x)
		low.y = minf(low.y, local.y)
		low.z = minf(low.z, local.z)
		high.x = maxf(high.x, local.x)
		high.y = maxf(high.y, local.y)
		high.z = maxf(high.z, local.z)
	return {"low": low, "high": high}


func _block_points(block: Node3D) -> PackedVector3Array:
	if block is UGCBox:
		return (block as UGCBox).vertex_positions()
	if block is EditablePrimitive:
		return (block as EditablePrimitive).vertex_positions()
	return PackedVector3Array()


func _mounted_blocks(mount: Node) -> Array[Node3D]:
	var found: Array[Node3D] = []
	for child in mount.get_children():
		if (child is UGCBox or child is EditablePrimitive) and not (child as Node).is_queued_for_deletion():
			found.append(child)
	return found


func _mount_vector(mount: Node3D, world_vector: Vector3) -> Vector3:
	return mount.global_basis.orthonormalized().inverse() * world_vector


func _begin_shape(screen_position: Vector2, hit: Dictionary) -> void:
	var camera := get_viewport().get_camera_3d()
	if camera and _selected_edit and is_instance_valid(_selected_edit):
		var from := camera.project_ray_origin(screen_position)
		var direction := camera.project_ray_normal(screen_position)
		var picked := _selected_edit.pick_handle(from, direction)
		if picked >= 0:
			_drag_edit = _selected_edit
			_drag_box = null
			_drag_handle = picked
			_drag_frames = 0
			return
	if camera and _selected and is_instance_valid(_selected):
		var from_box := camera.project_ray_origin(screen_position)
		var direction_box := camera.project_ray_normal(screen_position)
		var picked_box := _selected.pick_handle(from_box, direction_box)
		if picked_box >= 0:
			_drag_box = _selected
			_drag_edit = null
			_drag_handle = picked_box
			_drag_frames = 0
			return
	var edit := _edit_from_hit(hit)
	if edit:
		_select(edit)
		_set_hint(_shape_hint(edit))
		return
	var box := _ugc_from_hit(hit)
	if box == null:
		_set_hint("Click a shape, then drag a point.")
		return
	_select(box)
	_set_hint("Yellow corners, orange edges, blue inner square.")


func _drag_pointer(relative: Vector2) -> void:
	var camera := get_viewport().get_camera_3d()
	if _mode == MODE_SHAPE and _drag_edit != null and is_instance_valid(_drag_edit) and _drag_handle >= 0:
		if camera == null:
			return
		if _drag_frames == 0:
			_remember_edit(_drag_edit)
		EditablePrimitive.drag_handle(camera, _drag_edit, _drag_handle, relative)
		_drag_frames += 1
	elif _mode == MODE_SHAPE and _drag_box != null and is_instance_valid(_drag_box) and _drag_handle >= 0:
		if camera == null:
			return
		var origin: Vector3 = _drag_box.global_transform * _drag_box.handle_position(_drag_handle)
		var direction := (_drag_box.global_basis.orthonormalized() * _drag_box.handle_direction(_drag_handle)).normalized()
		var screen_axis := _screen_axis(camera, origin, direction)
		var distance := camera.global_position.distance_to(origin)
		var meters := relative.dot(screen_axis) * maxf(distance, 0.75) * 0.001
		if _drag_frames == 0:
			_remember_box(_drag_box)
		_drag_box.move_handle(_drag_handle, meters)
		_drag_frames += 1
		_drag_box.commit(_drag_frames % 3 == 0)
	elif _mode == MODE_RESIZE and _drag_node != null and is_instance_valid(_drag_node):
		if camera == null:
			return
		if _drag_frames == 0:
			_remember_shape(_drag_node)
		var step := 1.0 + (-relative.y) * 0.008
		var next := clampf(_drag_node.scale.x * step, 0.2, 6.0)
		_scale_from_bottom(_drag_node, next)
		_sync_resize_handle()
		_drag_frames += 1
	elif _mode == MODE_MOVE and _drag_node != null and is_instance_valid(_drag_node):
		if camera == null:
			return
		if _drag_frames == 0:
			_remember_shape(_drag_node)
			_move_lock_y = _drag_node.position.y
		_slide_on_cart(_drag_node, relative)
		_drag_node.position.y = _move_lock_y
		_drag_frames += 1
	elif _mode == MODE_BODY and _drag_body != null and is_instance_valid(_drag_body) and _drag_handle >= 0:
		if camera == null:
			return
		if _drag_frames == 0:
			_remember_body()
		_drag_body.drag(camera, _drag_handle, relative)
		_drag_frames += 1
	elif (_mode == MODE_PAINT or _mode == MODE_ERASE) and _pressing:
		var hit := _physics_hit(get_viewport().get_mouse_position())
		_paint_hit(get_viewport().get_mouse_position(), hit, _mode == MODE_ERASE)


func _end_pointer() -> void:
	if _drag_box != null and is_instance_valid(_drag_box):
		_drag_box.commit(true)
	if _drag_edit != null and is_instance_valid(_drag_edit):
		_drag_edit.bake_paint()
	if _drag_body != null and is_instance_valid(_drag_body) and _drag_frames > 0:
		_drag_body.apply_points(_drag_body.points_copy(), true)
	var cart := _cart()
	if cart:
		_CartPaint.bake(cart)
	if (_mode == MODE_SHAPE or _mode == MODE_BODY or _mode == MODE_RESIZE or _mode == MODE_MOVE) and _drag_frames == 0:
		_gesture = {}
	_commit_gesture()
	_drag_box = null
	_drag_edit = null
	_drag_body = null
	_drag_node = null
	_drag_handle = -1


func _paint_hit(screen_position: Vector2, hit: Dictionary, erase: bool) -> void:
	var edit := _edit_from_hit(hit)
	if edit:
		if _CartPaint.cart_of(edit) == null:
			_set_hint("Only shapes on the cart can be painted.")
			return
		var local_edit: Vector3 = edit.global_transform.affine_inverse() * hit.position
		var edit_face := edit.nearest_face(local_edit)
		if edit_face < 0:
			return
		var edit_uv := edit.uv_on_face(edit_face, local_edit)
		_remember_edit(edit)
		if erase:
			edit.erase_at_uv(edit_uv, _brush_radius, _brush_shape)
		else:
			edit.paint_at_uv(edit_uv, _paint_color, _brush_radius, _brush_shape)
		_select(edit)
		return
	var box := _ugc_from_hit(hit)
	if box == null:
		_paint_cart(screen_position, hit, erase)
		return
	if _CartPaint.cart_of(box) == null:
		_set_hint("Only shapes on the cart can be painted.")
		return
	var local_point: Vector3 = box.global_transform.affine_inverse() * hit.position
	var face := box.nearest_face(local_point)
	if face < 0:
		return
	var uv := box.uv_on_face(face, local_point)
	_remember_box(box)
	if erase:
		box.erase_at_uv(uv, _brush_radius, _brush_shape)
	else:
		box.paint_at_uv(uv, _paint_color, _brush_radius, _brush_shape)
	_select(box)


func _paint_cart(screen_position: Vector2, hit: Dictionary, erase: bool) -> void:
	var cart := _cart()
	if cart == null:
		return
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	var from := camera.project_ray_origin(screen_position)
	var dir := camera.project_ray_normal(screen_position)
	var visual := _CartPaint.ray(cart, from, dir)
	if visual.is_empty():
		return
	if not hit.is_empty():
		if _edit_from_hit(hit) or _ugc_from_hit(hit):
			return
		var phys_distance := from.distance_to(hit.position)
		if not _hit_is_cart(hit, cart) and phys_distance + 0.001 < float(visual.distance):
			return
	_remember_cart()
	_CartPaint.paint_hit(visual, _paint_color, _brush_radius, erase, _brush_shape)


func _copy_or_paste(screen_position: Vector2, physics_hit: Dictionary) -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	var from := camera.project_ray_origin(screen_position)
	var dir := camera.project_ray_normal(screen_position)
	var visual := _closest_mesh(from, dir, 200.0)
	var target: MeshInstance3D = visual.get("mesh") as MeshInstance3D
	var mesh_distance := 100000.0
	if target != null:
		var raw_distance: Variant = visual.get("distance", mesh_distance)
		if raw_distance is float or raw_distance is int:
			mesh_distance = float(raw_distance)
	if target == null and not _hit_is_terrain(physics_hit):
		target = _mesh_near_collider(physics_hit)
		if target != null and not physics_hit.is_empty():
			var hit_pos: Variant = physics_hit.get("position")
			if hit_pos is Vector3:
				mesh_distance = from.distance_to(hit_pos)
	var ground_spot := _terrain_point(from, dir)
	var ground_distance := 100000.0
	if ground_spot.is_finite():
		ground_distance = from.distance_to(ground_spot)
	elif _hit_is_terrain(physics_hit):
		var spot: Variant = physics_hit.get("position")
		if spot is Vector3:
			ground_spot = spot
			ground_distance = from.distance_to(ground_spot)
	if ground_distance + 0.05 < mesh_distance:
		var swatch: Image = _ground_image(ground_spot)
		if swatch == null:
			_set_hint("That ground has no texture to copy.")
			return
		_clipboard = swatch
		_clipboard_name = "ground"
		_set_hint("Copied the ground. Click a shape to paste it, then you can copy another.")
		return
	if target == null:
		_set_hint("Click the ground or an object.")
		return
	if _clipboard != null:
		if _CartPaint.cart_of(target) == null:
			_set_hint("Only shapes on the cart can be painted.")
			return
		_remember_branch(target)
		var pasted := _CartPaint.apply_to_tree(target, _clipboard)
		if pasted > 0:
			_clipboard = null
			_clipboard_name = ""
			if target is UGCBox or target is EditablePrimitive:
				_select(target)
			_set_hint("Pasted onto %s. Click the ground or an object to copy another." % target.name)
			return
		_gesture = {}
	var copied := _CartPaint.copy_object(target)
	if copied == null:
		copied = image_from_mesh(target)
	if copied == null:
		_set_hint("That object has no texture to copy.")
		return
	_clipboard = copied
	_clipboard_name = target.name
	_set_hint("Copied %s. Click a shape to paste it, then you can copy another." % _clipboard_name)


func _hit_is_terrain(hit: Dictionary) -> bool:
	if hit.is_empty():
		return false
	var collider: Variant = hit.get("collider")
	if not collider is Node:
		return false
	return _under_terrain(collider as Node)


func _under_terrain(node: Node) -> bool:
	var current := node
	while current:
		if current is Terrain3D:
			return true
		current = current.get_parent()
	return false


# Heightfield march. Game collision only exists near the cart, and the clipmap
# is not a mesh node, so a ground click has to ask the terrain itself.
func _terrain_point(from: Vector3, dir: Vector3) -> Vector3:
	var scene := get_tree().current_scene
	if scene == null or dir.length_squared() < 0.0000001:
		return Vector3(INF, INF, INF)
	var best := Vector3(INF, INF, INF)
	var best_distance := 100000.0
	var names := PackedStringArray(["Terrain3D2", "Terrain3D"])
	for node_name in names:
		var terrain := scene.get_node_or_null(node_name)
		if terrain == null or not terrain.has_method("get_intersection"):
			continue
		var hit: Variant = terrain.call("get_intersection", from, dir, false)
		if not hit is Vector3:
			continue
		var point: Vector3 = hit
		if not point.is_finite():
			continue
		if absf(point.x) > 3.4e38 or absf(point.y) > 3.4e38 or absf(point.z) > 3.4e38:
			continue
		if (point - from).dot(dir) <= 0.05:
			continue
		var distance := from.distance_to(point)
		if distance < best_distance:
			best_distance = distance
			best = point
	return best


func _ground_image(spot: Vector3) -> Image:
	var match_node := get_node_or_null("/root/Match")
	if match_node == null or not match_node.has_method("ground_swatch"):
		return null
	var image: Variant = match_node.call("ground_swatch", spot)
	if image is Image:
		var swatch: Image = image
		return swatch.duplicate() as Image
	return null


# Place skips world shapes. Arena rocks and the chicken statues sit on the
# same layers as the cart, and a click that hits one of them never reaches
# the deck. Mounted shapes still count. Paint and copy keep the shared ray.
func _place_hit(screen_position: Vector2) -> Dictionary:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return {}
	var space := camera.get_world_3d().direct_space_state
	var origin := camera.project_ray_origin(screen_position)
	var direction := camera.project_ray_normal(screen_position)
	if direction.length_squared() < 0.0000001:
		return {}
	var cart := _cart()
	var exclude: Array[RID] = []
	var reach := 200.0
	for _step in 16:
		var query := PhysicsRayQueryParameters3D.create(origin, origin + direction * reach)
		query.collide_with_areas = false
		query.collision_mask = 1 | 2
		query.exclude = exclude
		var hit := space.intersect_ray(query)
		if hit.is_empty():
			return {}
		if _place_target(hit, cart):
			return hit
		var rid: RID = hit.get("rid", RID())
		if not rid.is_valid():
			return {}
		exclude.append(rid)
		var traveled: float = origin.distance_to(hit.position)
		reach -= traveled + 0.02
		origin = hit.position + direction * 0.02
		if reach <= 0.05:
			return {}
	return {}


func _place_target(hit: Dictionary, cart: Node) -> bool:
	var node := hit.collider as Node
	var shape: Node = null
	while node:
		if node is UGCBox or node is EditablePrimitive:
			shape = node
			break
		node = node.get_parent()
	if shape == null:
		return true
	if cart == null:
		return false
	var mount := cart.get_node_or_null("UGCMount") as Node
	if mount == null:
		return false
	return shape == mount or mount.is_ancestor_of(shape)


func _physics_hit(screen_position: Vector2) -> Dictionary:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return {}
	var from := camera.project_ray_origin(screen_position)
	var to := from + camera.project_ray_normal(screen_position) * 200.0
	var query := PhysicsRayQueryParameters3D.create(from, to)
	query.collide_with_areas = false
	# Layer 1 is the world. Layer 2 is UGC box collision, which does not push the cart.
	query.collision_mask = 1 | 2
	return camera.get_world_3d().direct_space_state.intersect_ray(query)


func _ugc_from_hit(hit: Dictionary) -> UGCBox:
	if hit.is_empty():
		return null
	var node := hit.collider as Node
	while node:
		if node is UGCBox:
			return node
		node = node.get_parent()
	return null


func _edit_from_hit(hit: Dictionary) -> EditablePrimitive:
	if hit.is_empty():
		return null
	var node := hit.collider as Node
	while node:
		if node is EditablePrimitive:
			return node
		node = node.get_parent()
	return null


func _hit_is_cart(hit: Dictionary, cart: Node) -> bool:
	var node := hit.collider as Node
	while node:
		if node == cart:
			return true
		node = node.get_parent()
	return false


func _cart() -> Node:
	if _cart_node and is_instance_valid(_cart_node):
		return _cart_node
	var roots: Array[Node] = []
	if get_parent():
		roots.append(get_parent())
	var scene := get_tree().current_scene
	if scene and scene not in roots:
		roots.append(scene)
	for root in roots:
		var found := _find_deck(root)
		if found:
			_cart_node = found
			return found
	return null


func _find_deck(node: Node) -> Node:
	if node.has_method("deck_placement") and node.has_method("ugc_mount"):
		return node
	for child in node.get_children():
		var found := _find_deck(child)
		if found:
			return found
	return null


func _mesh_near_collider(hit: Dictionary) -> MeshInstance3D:
	if hit.is_empty():
		return null
	var node := hit.collider as Node
	if _under_terrain(node):
		return null
	while node:
		if node is UGCBox or (node is MeshInstance3D and (node as MeshInstance3D).mesh != null):
			return node
		node = node.get_parent()
	node = hit.collider as Node
	return _first_mesh(node)


func _first_mesh(node: Node) -> MeshInstance3D:
	if node == null:
		return null
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		return node
	for child in node.get_children():
		var found := _first_mesh(child)
		if found:
			return found
	return null


func _closest_mesh(from: Vector3, dir: Vector3, max_distance: float) -> Dictionary:
	var state := {"distance": max_distance, "mesh": null}
	var host: Node = get_tree().current_scene
	if host == null:
		host = get_tree().root
	_walk_meshes(host, from, dir, state)
	if state.mesh == null:
		return {}
	return state


func _walk_meshes(node: Node, from: Vector3, dir: Vector3, state: Dictionary) -> void:
	if node is Terrain3D:
		return
	# Handle markers stay visible on their own node while the parent is hidden.
	# Testing each one pulls the whole boulder field into the click.
	var node_name := str(node.name)
	if node_name == "Handles" or node_name == "ResizeHandle":
		return
	if node is Node3D and not (node as Node3D).is_visible_in_tree():
		return
	if node is MeshInstance3D and node.get_class() != "Terrain3D":
		var mesh_instance := node as MeshInstance3D
		if EditablePrimitive.ray_hits_bounds(mesh_instance, from, dir, float(state.distance)):
			var hit_distance := _mesh_ray_distance(mesh_instance, from, dir, float(state.distance))
			if hit_distance >= 0.0 and hit_distance < float(state.distance):
				state.distance = hit_distance
				state.mesh = mesh_instance
	for child in node.get_children():
		_walk_meshes(child, from, dir, state)


func _mesh_ray_distance(mesh_instance: MeshInstance3D, from: Vector3, dir: Vector3, max_distance: float) -> float:
	var mesh := mesh_instance.mesh
	if mesh == null:
		return -1.0
	if is_zero_approx(mesh_instance.global_transform.basis.determinant()):
		return -1.0
	var inverse := mesh_instance.global_transform.affine_inverse()
	var local_from: Vector3 = inverse * from
	var local_dir: Vector3 = inverse.basis * dir
	if local_dir.length_squared() < 0.0000001:
		return -1.0
	local_dir = local_dir.normalized()
	var closest := max_distance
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
				found = true
	return closest if found else -1.0


func _screen_axis(camera: Camera3D, origin: Vector3, normal: Vector3) -> Vector2:
	# Screen Y grows downward, so a normal that points up on screen has a
	# negative Y here. Dragging the mouse that way dots positive and pushes out.
	var start := camera.unproject_position(origin)
	var shifted := camera.unproject_position(origin + normal * 0.5)
	var axis := shifted - start
	if axis.length() < 0.5:
		return Vector2(0, -1)
	return axis.normalized()


func _world() -> Node3D:
	var host: Node = get_tree().current_scene
	if host == null:
		host = get_parent() if get_parent() else get_tree().root
	if host is Node3D and (host as Node3D).scale.distance_squared_to(Vector3.ONE) > 0.0001:
		if host.get_parent():
			host = host.get_parent()
	var existing := host.get_node_or_null("UGCWorld")
	if existing is Node3D:
		return existing
	var world := Node3D.new()
	world.name = "UGCWorld"
	host.add_child(world)
	return world


func _select(block: Node3D) -> void:
	if _selected and is_instance_valid(_selected) and _selected != block:
		_selected.set_highlighted(false)
	if _selected_edit and is_instance_valid(_selected_edit) and _selected_edit != block:
		_selected_edit.set_highlighted(false)
	_selected = block as UGCBox
	_selected_edit = block as EditablePrimitive
	if _selected:
		_selected.set_highlighted(true)
	if _selected_edit:
		_selected_edit.set_highlighted(true)
	_refresh_handles()


func _refresh_handles() -> void:
	if not show_dock or get_tree() == null:
		return
	for node in get_tree().get_nodes_in_group("ugc_box"):
		if node is UGCBox:
			var box := node as UGCBox
			box.set_handles_visible(_build_mode and _mode == MODE_SHAPE and box == _selected)
	for node in get_tree().get_nodes_in_group("editable_primitive"):
		if node is EditablePrimitive:
			var item := node as EditablePrimitive
			item.set_handles_visible(_build_mode and _mode == MODE_SHAPE and item == _selected_edit)
	if _body and is_instance_valid(_body):
		_body.set_handles_visible(_build_mode and _mode == MODE_BODY and _is_seeker())
	_sync_resize_handle()


func _resize_target() -> Node3D:
	if _selected_edit and is_instance_valid(_selected_edit):
		return _selected_edit
	if _selected and is_instance_valid(_selected):
		return _selected
	return null


# Uniform scale stays centered on the bottom of the mesh, so a grow lifts
# the top and the sides and the underside stays on the cart.
static func _scale_from_bottom(shape: Node3D, next: float) -> void:
	var local := _bottom_center_local(shape)
	var anchor: Vector3 = shape.transform * local
	shape.scale = Vector3(next, next, next)
	var drifted: Vector3 = shape.transform * local
	shape.position += anchor - drifted


static func _bottom_center_local(shape: Node3D) -> Vector3:
	var mesh_node := shape as MeshInstance3D
	if mesh_node == null or mesh_node.mesh == null:
		return Vector3.ZERO
	var bounds := mesh_node.get_aabb()
	var center := bounds.get_center()
	return Vector3(center.x, bounds.position.y, center.z)


# A green cube sits on the selected shape while Resize is the active tool.
# Shape mode keeps its round points, so the square names this tool.
func _sync_resize_handle() -> void:
	var shape := _resize_target()
	var show := _build_mode and _mode == MODE_RESIZE and shape != null
	if not show:
		_drop_resize_handle()
		return
	if _resize_handle == null or not is_instance_valid(_resize_handle):
		_resize_handle = _make_resize_handle()
	if _resize_handle.get_parent() != shape:
		var old_parent := _resize_handle.get_parent()
		if old_parent:
			old_parent.remove_child(_resize_handle)
		shape.add_child(_resize_handle)
	_resize_handle.owner = null
	var top := Vector3(0.0, 0.2, 0.0)
	var mesh_node := shape as MeshInstance3D
	if mesh_node and mesh_node.mesh:
		var bounds := mesh_node.get_aabb()
		var center := bounds.get_center()
		top = Vector3(center.x, bounds.position.y + bounds.size.y, center.z)
	var scale_y: float = absf(shape.scale.y)
	if scale_y < 0.001:
		scale_y = 0.001
	var scale_x: float = absf(shape.scale.x)
	if scale_x < 0.001:
		scale_x = 0.001
	top.y += 0.03 / scale_y
	_resize_handle.position = top
	var counter: float = 1.0 / scale_x
	_resize_handle.scale = Vector3(counter, counter, counter)
	_resize_handle.visible = true


func _drop_resize_handle() -> void:
	if _resize_handle == null or not is_instance_valid(_resize_handle):
		_resize_handle = null
		return
	var old_parent := _resize_handle.get_parent()
	if old_parent:
		old_parent.remove_child(_resize_handle)
	_resize_handle.free()
	_resize_handle = null


func _make_resize_handle() -> MeshInstance3D:
	var marker := MeshInstance3D.new()
	marker.name = "ResizeHandle"
	var box := BoxMesh.new()
	box.size = Vector3(0.046, 0.046, 0.046)
	marker.mesh = box
	marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.no_depth_test = true
	material.albedo_color = Color(0.35, 0.92, 0.55)
	marker.material_override = material
	return marker


func _add_copy_samples() -> void:
	var world := _world()
	if world.get_node_or_null("CopyChecker"):
		return
	_sample_box(world, "CopyChecker", Vector3(-1.6, 0.5, 1.05), _checker_image())
	_sample_box(world, "CopyStripes", Vector3(-1.6, 0.5, -1.05), _stripe_image())


func _sample_box(world: Node3D, node_name: String, global_pos: Vector3, image: Image) -> void:
	var mesh_instance := MeshInstance3D.new()
	mesh_instance.name = node_name
	var box := BoxMesh.new()
	box.size = Vector3(1, 1, 1)
	mesh_instance.mesh = box
	var material := StandardMaterial3D.new()
	material.albedo_texture = ImageTexture.create_from_image(image)
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	mesh_instance.material_override = material
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var collision := BoxShape3D.new()
	collision.size = Vector3(1, 1, 1)
	shape.shape = collision
	body.add_child(shape)
	mesh_instance.add_child(body)
	world.add_child(mesh_instance)
	mesh_instance.global_position = global_pos


func _checker_image() -> Image:
	var image := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	for y in 64:
		for x in 64:
			var dark := (int(x / 8) + int(y / 8)) % 2 == 0
			image.set_pixel(x, y, Color(0.12, 0.12, 0.14) if dark else Color(0.92, 0.9, 0.82))
	return image


func _stripe_image() -> Image:
	var image := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	for y in 64:
		for x in 64:
			var band := int(y / 8) % 2 == 0
			image.set_pixel(x, y, Color(0.75, 0.18, 0.16) if band else Color(0.93, 0.86, 0.55))
	return image


func _solid_image(color: Color) -> Image:
	var image := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	image.fill(color)
	return image


func _image_from_texture(texture: Texture2D) -> Image:
	var image := texture.get_image()
	if image == null or image.is_empty():
		return null
	image = image.duplicate()
	if image.is_compressed():
		var error := image.decompress()
		if error != OK:
			return null
	if image.get_format() != Image.FORMAT_RGBA8:
		image.convert(Image.FORMAT_RGBA8)
	return image


func _build_ui() -> void:
	_ui_layer = CanvasLayer.new()
	_ui_layer.layer = 10
	add_child(_ui_layer)
	_dock = PanelContainer.new()
	_dock.anchor_left = 0.0
	_dock.anchor_top = 0.0
	_dock.anchor_right = 0.0
	_dock.anchor_bottom = 0.0
	_dock.offset_left = 12.0
	_dock.offset_top = 12.0
	_dock.offset_right = 320.0
	_dock.offset_bottom = 150.0
	_dock.mouse_filter = Control.MOUSE_FILTER_STOP
	_dock.add_theme_stylebox_override("panel", UiSkin.big_style())
	_ui_layer.add_child(_dock)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	_dock.add_child(column)
	_paint_i = 0
	_build_button = _make_button("Build")
	_build_button.toggle_mode = true
	_build_button.toggled.connect(set_build_mode)
	column.add_child(_build_button)
	_tools_body = VBoxContainer.new()
	_tools_body.add_theme_constant_override("separation", 8)
	_tools_body.visible = false
	column.add_child(_tools_body)
	var group := ButtonGroup.new()
	for index in MODE_NAMES.size():
		var button := _make_button("%d  %s" % [index + 1, MODE_NAMES[index]])
		button.toggle_mode = true
		button.button_group = group
		button.pressed.connect(_set_mode.bind(index))
		_mode_buttons.append(button)
		_tools_body.add_child(button)
	var place_group := ButtonGroup.new()
	_tools_body.add_child(_place_caption("Extrude"))
	_add_place_row(_tools_body, place_group, 0, 3)
	if not _place_buttons.is_empty():
		_place_buttons[0].set_pressed_no_signal(true)
	_undo_button = _make_button("Undo")
	_undo_button.pressed.connect(undo_last_box)
	_tools_body.add_child(_undo_button)
	_color_row = HBoxContainer.new()
	_color_row.name = "ColorBrush"
	_color_row.add_theme_constant_override("separation", 6)
	_color_row.visible = false
	_color_picker = _make_color_picker(_paint_color)
	_color_picker.color_changed.connect(_on_paint_color)
	_color_row.add_child(_color_picker)
	_color_row.add_child(_make_brush_row())
	_tools_body.add_child(_color_row)
	_hint = Label.new()
	_hint.custom_minimum_size = Vector2(220, 0)
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint.add_theme_color_override("font_color", Color(0.92, 0.93, 0.9))
	_tools_body.add_child(_hint)
	_fit_dock()


func _fit_dock() -> void:
	if _dock == null:
		return
	var open: bool = _tools_body != null and _tools_body.visible
	if not open:
		_dock.offset_bottom = 150.0
		return
	var fit := _dock.get_combined_minimum_size()
	var height := fit.y
	if height < 180.0:
		height = 180.0
	var view := _dock.get_viewport_rect().size
	if view.y > 64.0:
		height = minf(height, maxf(view.y - _dock.offset_top - 8.0, 180.0))
	if fit.x > 160.0:
		_dock.offset_right = _dock.offset_left + fit.x
	_dock.offset_bottom = _dock.offset_top + height


func _make_button(text: String) -> Button:
	var button := Button.new()
	button.text = text
	var texture := UiSkin.cycle(_paint_i)
	_paint_i += 1
	UiSkin.dress_button(button, texture, Vector2(240, 52), 16)
	return button


func _place_caption(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_color_override("font_color", Color(0.92, 0.93, 0.9))
	return label


func _add_place_row(column: VBoxContainer, group: ButtonGroup, first_kind: int, count: int) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	column.add_child(row)
	for offset in count:
		var place_button := _make_button(PLACE_NAMES[first_kind + offset])
		place_button.custom_minimum_size = Vector2(72, 48)
		place_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		place_button.toggle_mode = true
		place_button.button_group = group
		place_button.pressed.connect(_set_place_kind.bind(first_kind + offset))
		_place_buttons.append(place_button)
		row.add_child(place_button)


func _set_place_kind(kind: int) -> void:
	_place_kind = clampi(kind, 0, PLACE_NAMES.size() - 1)
	for index in _place_buttons.size():
		_place_buttons[index].set_pressed_no_signal(index == _place_kind)
	if _build_mode and _mode != MODE_PLACE:
		_set_mode(MODE_PLACE)
	else:
		_refresh_hint()


func _place_hint() -> String:
	match _place_kind:
		PLACE_BOX:
			return "Click the deck for a box. Points push straight in or out. The white point moves the whole box."
		PLACE_TRI:
			return "Click the deck for a triangle. It sits on a flat face with the point up. Points push straight in or out."
		PLACE_SPHERE:
			return "Click the deck for a sphere. Thirty points push straight in or out from the center."
		_:
			return "Click the deck for a side-by-side box, or a shape top to stack. Undo removes the last one."


func _shape_hint(_item: EditablePrimitive) -> String:
	return "Drag a point straight in or out. The white point moves the whole shape."


func _shape_from_hit(hit: Dictionary) -> Node3D:
	var edit := _edit_from_hit(hit)
	if edit:
		return edit
	return _ugc_from_hit(hit)


func _begin_resize(hit: Dictionary) -> void:
	var shape := _shape_from_hit(hit)
	if shape == null:
		_set_hint("Click a shape. A green square shows that Resize has it.")
		return
	_select(shape)
	_drag_node = shape
	_drag_frames = 0
	_set_hint("The green square is Resize. Drag up to grow the shape upward from its bottom. Drag down to shrink it. The bottom stays on the cart.")


func _begin_move(hit: Dictionary) -> void:
	var shape := _shape_from_hit(hit)
	if shape == null:
		_set_hint("Click a shape, then drag it along the cart. Its height stays put.")
		return
	_select(shape)
	_drag_node = shape
	_move_lock_y = shape.position.y
	_drag_frames = 0
	_set_hint("Drag the shape around the cart. It stays at its height and stops a little past the tires.")


func _remember_shape(shape: Node3D) -> void:
	if shape is UGCBox:
		_remember_box(shape as UGCBox)
	elif shape is EditablePrimitive:
		_remember_edit(shape as EditablePrimitive)


func _slide_on_cart(shape: Node3D, relative: Vector2) -> void:
	var camera := get_viewport().get_camera_3d()
	var parent := shape.get_parent() as Node3D
	if camera == null or parent == null:
		return
	var axis_x := parent.global_basis.x
	var axis_z := parent.global_basis.z
	if axis_x.length_squared() < 0.0000001 or axis_z.length_squared() < 0.0000001:
		return
	axis_x = axis_x.normalized()
	axis_z = axis_z.normalized()
	var origin := shape.global_position
	var screen_x := _screen_axis(camera, origin, axis_x)
	var screen_z := _screen_axis(camera, origin, axis_z)
	var scale := maxf(camera.global_position.distance_to(origin), 0.75) * 0.002
	var world_delta := axis_x * (relative.dot(screen_x) * scale) + axis_z * (relative.dot(screen_z) * scale)
	var local_delta: Vector3 = parent.global_transform.basis.inverse() * world_delta
	local_delta.y = 0.0
	shape.position += local_delta
	_clamp_move_circle(shape)


func _clamp_move_circle(shape: Node3D) -> void:
	var cart := _cart() as Node3D
	if cart == null:
		return
	var radius := _move_circle_radius(cart)
	if radius <= 0.0:
		return
	var local: Vector3 = cart.global_transform.affine_inverse() * shape.global_position
	var flat := Vector2(local.x, local.z)
	var dist := flat.length()
	if dist <= radius or dist <= 0.0001:
		return
	flat *= radius / dist
	local.x = flat.x
	local.z = flat.y
	shape.global_position = cart.global_transform * local


func _move_circle_radius(cart: Node3D) -> float:
	var reach := _tire_flat_reach(cart, cart)
	if reach <= 0.0:
		reach = _deck_flat_reach(cart)
	var scale_h := maxf(absf(cart.global_basis.get_scale().x), absf(cart.global_basis.get_scale().z))
	return reach + _MOVE_PAST_EDGE / maxf(scale_h, 0.0001)


func _tire_flat_reach(cart: Node3D, node: Node) -> float:
	var best := 0.0
	var lname := str(node.name).to_lower()
	if node != cart and node is MeshInstance3D and (lname.begins_with("wheel") or lname.contains("tire")):
		best = _wheel_flat_reach(cart, node as MeshInstance3D)
	for child in node.get_children():
		best = maxf(best, _tire_flat_reach(cart, child))
	return best


func _wheel_flat_reach(cart: Node3D, mesh_node: MeshInstance3D) -> float:
	var bounds := mesh_node.get_aabb()
	var best := 0.0
	var origin := bounds.position
	var size := bounds.size
	for ix in 2:
		for iy in 2:
			for iz in 2:
				var corner := origin + Vector3(size.x * float(ix), size.y * float(iy), size.z * float(iz))
				var local: Vector3 = cart.global_transform.affine_inverse() * (mesh_node.global_transform * corner)
				best = maxf(best, Vector2(local.x, local.z).length())
	return best


func _deck_flat_reach(cart: Node3D) -> float:
	var shape_node := cart.get_node_or_null("CollisionShape3D2") as CollisionShape3D
	if shape_node == null or not (shape_node.shape is BoxShape3D):
		return 1.0
	var half := (shape_node.shape as BoxShape3D).size * 0.5
	var best := 0.0
	for x in [-half.x, half.x]:
		for z in [-half.z, half.z]:
			var local: Vector3 = shape_node.transform * Vector3(x, 0.0, z)
			best = maxf(best, Vector2(local.x, local.z).length())
	return best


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
	_brush_plus = _make_brush_step_button("+")
	_brush_plus.name = "BrushPlus"
	_brush_plus.pressed.connect(_nudge_brush.bind(1.0))
	block.add_child(_brush_plus)
	_brush_slider = VSlider.new()
	_brush_slider.name = "BrushSlider"
	_brush_slider.min_value = _BRUSH_MIN
	_brush_slider.max_value = _BRUSH_MAX
	_brush_slider.step = _BRUSH_STEP
	_brush_slider.value = _brush_radius
	_brush_slider.focus_mode = Control.FOCUS_NONE
	_brush_slider.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_brush_slider.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_brush_slider.custom_minimum_size = Vector2(28, 80)
	_brush_slider.value_changed.connect(_on_brush_slider)
	block.add_child(_brush_slider)
	_brush_readout = Label.new()
	_brush_readout.name = "BrushValue"
	_brush_readout.text = str(int(_brush_radius))
	_brush_readout.custom_minimum_size = Vector2(36, 18)
	_brush_readout.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_brush_readout.add_theme_color_override("font_color", Color(0.92, 0.93, 0.9))
	block.add_child(_brush_readout)
	_brush_minus = _make_brush_step_button("-")
	_brush_minus.name = "BrushMinus"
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


func _make_brush_step_button(text: String) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = Vector2(28, 28)
	return button


func _nudge_brush(steps: float) -> void:
	_set_brush_size(_brush_radius + steps * _BRUSH_STEP)


func _on_brush_slider(value: float) -> void:
	_set_brush_size(value)


func _set_brush_size(value: float) -> void:
	_brush_radius = clampf(value, _BRUSH_MIN, _BRUSH_MAX)
	if _brush_slider and not is_equal_approx(_brush_slider.value, _brush_radius):
		_brush_slider.set_value_no_signal(_brush_radius)
	if _brush_readout:
		_brush_readout.text = str(int(_brush_radius))
	if _brush_minus:
		_brush_minus.disabled = _brush_radius <= _BRUSH_MIN + 0.001
	if _brush_plus:
		_brush_plus.disabled = _brush_radius >= _BRUSH_MAX - 0.001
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


func _on_paint_color(color: Color) -> void:
	_paint_color = color


func _refresh_hint() -> void:
	var show_brush := _build_mode and (_mode == MODE_PAINT or _mode == MODE_ERASE)
	if _color_picker:
		_color_picker.visible = _build_mode and _mode == MODE_PAINT
	if _brush_row:
		_brush_row.visible = show_brush
	if _color_row:
		_color_row.visible = show_brush
	if not _build_mode:
		_set_hint("B opens build. WASD drives. Arrows orbit. Scroll zooms.")
	else:
		match _mode:
			MODE_PLACE:
				_set_hint(_place_hint())
			MODE_SHAPE:
				_set_hint(_shape_hint(_selected_edit))
			MODE_COPY:
				_set_hint("Click the ground or an object to copy its texture. The next click on a shape pastes it, then you can copy another.")
			MODE_PAINT:
				_set_hint("Paint stays on the surface you touch, including the tires. Brush %d. The upper notch on the bar beside it is a circle. Below that the brush gets taller, and above it the brush gets wider." % int(_brush_radius))
			MODE_ERASE:
				_set_hint("Erase back toward the last paste, including the tires. Brush %d. The upper notch on the bar beside it is a circle. Below that the brush gets taller, and above it the brush gets wider." % int(_brush_radius))
			MODE_DELETE:
				_set_hint("Click a shape on the cart to remove it. The cart and its wheels stay.")
			MODE_RESIZE:
				_set_hint("The green square is Resize. Drag up to grow the shape upward from its bottom. Drag down to shrink it. The bottom stays on the cart.")
			MODE_MOVE:
				_set_hint("Drag the shape around the cart. It stays at its height and stops a little past the tires.")
			MODE_BODY:
				_set_hint("Drag a yellow corner or a point on the blue cross. The wheels stay put.")
	_fit_dock.call_deferred()


func _set_hint(text: String) -> void:
	if _hint:
		_hint.text = text

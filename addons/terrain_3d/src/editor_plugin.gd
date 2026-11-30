# Copyright © 2023-2026 Cory Petkovsek, Roope Palmroos, and Contributors.
# Editor Plugin for Terrain3D
@tool
extends EditorPlugin


# Includes
const Terrain3DUI: Script = preload("res://addons/terrain_3d/src/ui.gd")
const ExportPlugin: Script = preload("res://addons/terrain_3d/src/export_plugin.gd")
const ASSET_DOCK: String = "res://addons/terrain_3d/src/asset_dock.tscn"
const ASSET_DOCK_45: String = "res://addons/terrain_3d/src/asset_dock_45.tscn"
# Paint Autoshader writes this control value. Base texture 31 is the lava surface.
const _LAVA_CONTROL := (31 << 27) | 1
const _LAVA_CLEAR := 1

# Editor Plugin
var debug: int = 0 # Set in _edit()
var editor: Terrain3DEditor
var editor_settings: EditorSettings
var ui: Node # Terrain3DUI see Godot #75388
var asset_dock: PanelContainer
var current_region_position: Vector2
var mouse_global_position: Vector3 = Vector3.ZERO
var godot_editor_window: Window # The Godot Editor window
var godot_editor_viewport_container: Node # The Node3DEditorViewportContainer that contains all viewports
var viewport: SubViewport # Viewport the mouse was last in
var mouse_in_main: bool = false # Helper to track when mouse is in the editor vp
var export_plugin: EditorExportPlugin = ExportPlugin.new()

# Terrain
var terrain: Terrain3D
var _last_terrain: Terrain3D
var nav_region: NavigationRegion3D

# Input
var modifier_ctrl: bool
var modifier_alt: bool
var modifier_shift: bool
var _last_modifiers: int = 0
var _input_mode: int = 0 # -1: camera move, 0: none, 1: operating
var rmb_release_time: int = 0
var _use_meta: bool = false
# Shift+F is handled by this plugin before the editor captures the mouse.
# Latch that flight so W/A/S/E stay movement keys instead of sculpt tools.
var _freelook_toggle: bool = false
var _freelook_held: bool = false
var _saw_mouse_capture: bool = false
var _freelook_arm_frames: int = 0
var _tunnel_last := Vector3(INF, INF, INF)
# The cut lies on the face that was clicked. Axes stay fixed for the stroke
# so the opening does not stretch with the heightmap.
var _tunnel_plane_origin := Vector3(INF, INF, INF)
var _tunnel_into := Vector3.ZERO
# Camera aim, flipped so it points into the surface. The bore follows this
# ray. The face normal stays on _tunnel_into for the outline and the shell.
var _tunnel_ray := Vector3.ZERO
var _tunnel_right := Vector3.ZERO
var _tunnel_up := Vector3.ZERO
var _tunnel_backed: Dictionary = {}
# First height of each column in this stroke, and how far that column has
# already been pushed straight along the bore. A new stroke can go deeper.
var _tunnel_base_height: Dictionary = {}
var _tunnel_cut_depth: Dictionary = {}
var _tunnel_stroke_texture: int = -1
# Mouse moves only extend this path. A short delay carves the next stretch
# so one drag does not stamp every column on every motion.
# Matches Terrain3DUI.TUNNEL_STRENGTH_SCALE. Strength 0..100 maps through this.
const TUNNEL_STRENGTH_SCALE: float = 4.0
const TUNNEL_APPLY_DELAY_MS: int = 100
# One mouse event must not walk the whole opening. Each frame edits a
# small block of columns, then returns so the editor can draw.
const TUNNEL_CELLS_PER_TICK: int = 120
# A brush larger than this is pulled in toward the stroke so the scan
# cannot walk a whole region in one drag.
const TUNNEL_COLUMN_LIMIT: int = 8000
# Heights outside this band of the original surface are rejected. An
# unbounded write feeds the collision shape a value that takes the editor down.
const TUNNEL_HEIGHT_BAND: float = 64.0
var _tunnel_path: Array[Vector3] = []
var _tunnel_next_ms: int = 0
var _tunnel_holding: bool = false
var _tunnel_pending_dot: bool = false
var _tunnel_scan_on: bool = false
var _tunnel_scan_from := Vector3.ZERO
var _tunnel_scan_to := Vector3.ZERO
var _tunnel_scan_x: int = 0
var _tunnel_scan_z: int = 0
var _tunnel_scan_x0: int = 0
var _tunnel_scan_x1: int = 0
var _tunnel_scan_z0: int = 0
var _tunnel_scan_z1: int = 0
var _tunnel_scan_spacing: float = 1.0
var _tunnel_scan_shape := ""
var _tunnel_scan_half: float = 0.0
var _tunnel_scan_meters: float = 0.0
var _tunnel_scan_bore: float = 0.0
var _tunnel_scan_length: float = 1.0
var _tunnel_scan_basis: Basis = Basis.IDENTITY
var _tunnel_scan_filling: bool = false
var _tunnel_cursor: Node3D
var _tunnel_cursor_key: String = ""
var _tunnel_cut_basis: Basis = Basis.IDENTITY
var _tunnel_yaw: float = 0.0
var _tunnel_pitch: float = 0.0
var _tunnel_aim_set: bool = false
# True while a key or Alt-drag is writing the Rotate slider, so that write
# does not snap the smooth yaw back to the slider step.
var _tunnel_rotate_pushing: bool = false
var _tunnel_cursor_point: Vector3 = Vector3.ZERO
var _tunnel_cursor_placed: bool = false
var _tunnel_camera: Camera3D
var _clipmap_camera: Camera3D
var _tunnel_scan_wrote: bool = false
var _tunnel_edited: bool = false
var _tunnel_stroke_shape := ""
var _tunnel_stroke_half: float = 0.0
var _tunnel_stroke_depth: float = 0.0
var _tunnel_stroke_bore: float = 0.0
var _tunnel_stroke_length: float = 1.0
var _tunnel_stroke_basis: Basis = Basis.IDENTITY
var _tunnel_stroke_reach: float = 0.0
var _tunnel_stroke_filling: bool = false
# Region locations touched by the open stroke. Collision is refreshed from
# this list on a later frame, after the height textures have uploaded.
var _tunnel_region_locs: Array[Vector2i] = []
var _tunnel_collide_queue: Array[Vector2i] = []
var _tunnel_collision_due: bool = false
var _tunnel_collision_wait: bool = false
var _tunnel_stop_due: bool = false
# The cut is a saved mesh, not a height smear. TerrainCuts lives under the
# terrain and keeps one mesh per stroke so each stroke can wear its own texture.
var _tunnel_cuts: Node3D
var _tunnel_active: MeshInstance3D
var _tunnel_shell_verts: PackedVector3Array = PackedVector3Array()
var _tunnel_shell_norms: PackedVector3Array = PackedVector3Array()
var _tunnel_shell_uvs: PackedVector2Array = PackedVector2Array()
var _tunnel_local_cache: PackedVector3Array = PackedVector3Array()
var _tunnel_local_key: String = ""
var _tunnel_stamps: Array = []
var _tunnel_ring_columns: Array[Vector2i] = []
var _tunnel_clip_buf: PackedVector3Array = PackedVector3Array()
var _tunnel_undo_before: Array = []
var _tunnel_undo_after: Array = []
var _tunnel_undo_ready: bool = false
var _tunnel_undo_armed: bool = false
var _tunnel_undo_edited: bool = false
var _tunnel_stamp_origin: Vector3 = Vector3.ZERO
var _tunnel_roof_cache: Dictionary = {}
var _tunnel_scan_into: Vector3 = Vector3.ZERO
var _tunnel_scan_into_to: Vector3 = Vector3.ZERO
var _tunnel_hold_ray_origin: Vector3 = Vector3.ZERO
var _tunnel_hold_ray_dir: Vector3 = Vector3.DOWN
var _tunnel_hold_ray: bool = false
var _tunnel_mouth_built: bool = false
var _tunnel_mouth_emitted: bool = false
var _tunnel_pre_click: int = 0
var _tunnel_cap_ring: PackedVector3Array = PackedVector3Array()
var _tunnel_cap_top: PackedVector3Array = PackedVector3Array()
var _tunnel_cap_forward: Vector3 = Vector3.FORWARD
var _tunnel_cap_drag: Vector3 = Vector3.ZERO
var _tunnel_skirted: Dictionary = {}


func _init() -> void:
	if debug:
		print("Terrain3DEditorPlugin: _init")
	if OS.get_name() == "macOS":
		_use_meta = true
	
	# Get the Godot Editor window. Structure is root:Window/EditorNode/Base Control
	godot_editor_window = EditorInterface.get_base_control().get_parent().get_parent()
	godot_editor_window.focus_entered.connect(_on_godot_focus_entered)
	EditorInterface.get_inspector().mouse_entered.connect(func(): mouse_in_main = false)


func get_editor_viewport_container() -> Node:
	if godot_editor_viewport_container:
		return godot_editor_viewport_container
	# 4.8 could also use this option
	# EditorInterface.get_dock_by_name("3D").find_child("*Node3DEditorViewportContainer*", true, false)
	var node: Node = EditorInterface.get_editor_viewport_3d(0)
	while node != null and node.get_class() != "Node3DEditorViewportContainer":
		node = node.get_parent()
	godot_editor_viewport_container = node
	return node


func _enter_tree() -> void:
	if debug:
		print("Terrain3DEditorPlugin: _enter_tree")
	editor = Terrain3DEditor.new()
	setup_editor_settings()
	ui = Terrain3DUI.new()
	ui.plugin = self
	add_child(ui)

	scene_changed.connect(_on_scene_changed)
	get_tree().node_added.connect(_hold_editor_terrain)
	set_process(true)
	var edited := EditorInterface.get_edited_scene_root()
	if edited != null:
		for terrain_node in _edited_terrains(edited):
			_hold_editor_terrain(terrain_node)

	# Load Godot 4.6+ asset dock or pre-4.6
	if Engine.get_version_info().hex >= 0x040600:
		asset_dock = load(ASSET_DOCK).instantiate()
	else:
		asset_dock = load(ASSET_DOCK_45).instantiate()
	asset_dock.initialize(self)
	export_plugin.plugin = self
	add_export_plugin(export_plugin)


func _exit_tree() -> void:
	_tunnel_drop_cursor()
	if debug:
		print("Terrain3DEditorPlugin: _exit_tree")
	asset_dock.remove_dock(true)
	asset_dock.queue_free()
	ui.queue_free()
	editor.free()

	scene_changed.disconnect(_on_scene_changed)
	if get_tree().node_added.is_connected(_hold_editor_terrain):
		get_tree().node_added.disconnect(_hold_editor_terrain)
	godot_editor_window.focus_entered.disconnect(_on_godot_focus_entered)
	remove_export_plugin(export_plugin)


func _on_godot_focus_entered() -> void:
	if debug > 1:
		print("Terrain3DEditorPlugin: _on_godot_focus_entered")
	_read_input()


## EditorPlugin selection function call chain isn't consistent. Here's the map of calls:
## Assume we handle Terrain3D and NavigationRegion3D  
# Click Terrain3D: 					_handles(Terrain3D), _edit(Terrain3D), _make_visible(true)
# Deselect:							_edit(null), _make_visible(false)
# Click other node:					_handles(OtherNode)
# Click NavRegion3D:				_handles(NavReg3D), _edit(NavReg3D), _make_visible(true)
# Click NavRegion3D, Terrain3D:		_handles(Terrain3D), _make_visible(true), _edit(Terrain3D)
# Click Terrain3D, NavRegion3D:		_handles(NavReg3D), _make_visible(true), _edit(NavReg3D)
func _handles(p_object: Object) -> bool:
	if p_object is Terrain3D:
		return true
	elif p_object is NavigationRegion3D and is_instance_valid(_last_terrain):
		return true
	
	# Terrain3DObjects requires access to EditorUndoRedoManager. The only way to make sure it
	# always has it, is to pass it in here. _edit is NOT called if the node is cut and pasted.
	elif p_object is Terrain3DObjects:
		p_object.editor_setup(self)
	elif p_object is Node3D and p_object.get_parent() is Terrain3DObjects:
		p_object.get_parent().editor_setup(self)
	
	return false


func _edit(p_object: Object) -> void:
	if !p_object:
		_clear()

	if p_object is Terrain3D:
		if p_object == terrain:
			return
		_tunnel_drop_cursor()
		terrain = p_object
		_last_terrain = terrain
		terrain.set_plugin(self)
		terrain.set_editor(editor)
		debug = terrain.debug_level
		editor.set_terrain(terrain)
		terrain.set_meta("_edit_lock_", true)
		ui.set_visible(true)

		# Get alerted when a new asset list is loaded
		if not terrain.assets_changed.is_connected(asset_dock.update_assets):
			terrain.assets_changed.connect(asset_dock.update_assets)
		asset_dock.update_assets()
	else:
		_clear()

	if is_terrain_valid(_last_terrain):
		if p_object is NavigationRegion3D:
			ui.set_visible(true, true)
			nav_region = p_object
		else:
			nav_region = null

	
func _make_visible(p_visible: bool, p_redraw: bool = false) -> void:
	if debug:
		print("Terrain3DEditorPlugin: _make_visible(%s, %s)" % [ p_visible, p_redraw ])
	if p_visible and is_selected():
		ui.set_visible(true)
		asset_dock.update_dock()
	else:
		ui.set_visible(false)


func _process(_delta: float) -> void:
	_aim_clipmap_camera()
	_tunnel_tick()
	# The editor captures the mouse only after this plugin returns, so the
	# Shift+F event itself cannot see the capture. Arm the latch on that
	# key, then keep it only if capture actually starts.
	if not Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT) and not Input.is_mouse_button_pressed(MOUSE_BUTTON_MIDDLE):
		_freelook_held = false
	if _mouse_captured():
		_saw_mouse_capture = true
		_freelook_toggle = true
		_freelook_arm_frames = 0
		return
	if _saw_mouse_capture:
		_saw_mouse_capture = false
		if not _freelook_held:
			_freelook_toggle = false
		return
	if _freelook_toggle and not _freelook_held:
		_freelook_arm_frames += 1
		if _freelook_arm_frames > 3:
			_freelook_toggle = false
			_freelook_arm_frames = 0


func _clear() -> void:
	_tunnel_drop_cursor()
	_freelook_toggle = false
	_freelook_held = false
	_saw_mouse_capture = false
	_freelook_arm_frames = 0
	if is_terrain_valid():
		editor.set_tool(Terrain3DEditor.TOOL_MAX)
		editor.set_operation(Terrain3DEditor.OP_MAX)
		terrain = null
		editor.set_terrain(null)
		ui.clear_picking()


func _forward_3d_gui_input(p_viewport_camera: Camera3D, p_event: InputEvent) -> AfterGUIInput:
	mouse_in_main = true
	if not is_terrain_valid():
		return AFTER_GUI_INPUT_PASS

	_track_editor_freelook(p_event)
	# Flight look sends a mouse motion every frame. Raycasting each one stalls
	# the viewport, and stopping the event skips the editor's freelook handler.
	if _flight_blocks_terrain(p_event):
		return AFTER_GUI_INPUT_PASS

	var continue_input: AfterGUIInput = _read_input(p_event)
	if continue_input != AFTER_GUI_INPUT_CUSTOM:
		return continue_input
	# Keys never need a terrain hit.
	if p_event is InputEventKey or p_event is InputEventShortcut:
		return AFTER_GUI_INPUT_PASS
	
	## Setup active camera & viewport
	# Always update this for all inputs, as the mouse position can move without
	# necessarily being a InputEventMouseMotion object. get_intersection() also
	# returns the last frame position, and should be updated more frequently.
	
	# Snap terrain to current camera 
	terrain.set_camera(p_viewport_camera)

	# Detect if viewport is set to half_resolution
	# Structure is: Node3DEditorViewportContainer/Node3DEditorViewport(4)/SubViewportContainer/SubViewport/Camera3D
	viewport = p_viewport_camera.get_parent()
	var full_resolution: bool = false if viewport.get_parent().stretch_shrink == 2 else true

	## Get mouse location on terrain
	# Project 2D mouse position to 3D position and direction
	var vp_mouse_pos: Vector2 = viewport.get_mouse_position()
	var mouse_pos: Vector2 = vp_mouse_pos if full_resolution else vp_mouse_pos / 2
	var camera_pos: Vector3 = p_viewport_camera.project_ray_origin(mouse_pos)
	var camera_dir: Vector3 = p_viewport_camera.project_ray_normal(mouse_pos)

	ui.update_decal()

	# While a chunk is editing, keep the ray and resolve it on a later frame.
	# The hit itself still comes from the terrain mesh, the same way Raise does.
	if _tunnel_stroke_active() and _tunnel_scan_on and _input_mode > 0 and p_event is InputEventMouseMotion:
		_tunnel_hold_ray_origin = camera_pos
		_tunnel_hold_ray_dir = camera_dir
		_tunnel_hold_ray = true
		_tunnel_camera = p_viewport_camera
		return AFTER_GUI_INPUT_STOP

	# DEPRECATED - Remove 1.2 - If region tool, grab mouse position without considering height
	#if editor.get_tool() == Terrain3DEditor.REGION:
		#var t = -Vector3(0, 1, 0).dot(camera_pos) / Vector3(0, 1, 0).dot(camera_dir)
		#mouse_global_position = (camera_pos + t * camera_dir)
	#else:
	#Else look for intersection with terrain
	var intersection_point: Vector3 = terrain.get_intersection(camera_pos, camera_dir, true)
	var missed: bool = intersection_point.z > 3.4e38 or is_nan(intersection_point.y)
	if missed:
		return AFTER_GUI_INPUT_PASS
	mouse_global_position = intersection_point
	if _tunnel_hover(mouse_global_position, p_viewport_camera, p_event):
		return AFTER_GUI_INPUT_STOP
	
	## Handle mouse movement
	if p_event is InputEventMouseMotion:

		if ui.live_info_panel:
			ui.live_info_panel.update(mouse_global_position)

		if _input_mode != -1: # Not cam rotation
			## Update region highlight
			var region_position: Vector2 = ( Vector2(mouse_global_position.x, mouse_global_position.z) \
				/ (terrain.get_region_size() * terrain.get_vertex_spacing()) ).floor()

			if _input_mode > 0 and editor.is_operating():
				# Inject pressure - Relies on C++ set_brush_data() using same dictionary instance
				ui.brush_data["mouse_pressure"] = p_event.pressure

				_apply_brush(mouse_global_position, p_viewport_camera, camera_pos, camera_dir)
				return AFTER_GUI_INPUT_STOP
			
		return AFTER_GUI_INPUT_PASS

	if p_event is InputEventMouseButton and _input_mode > 0:
		if p_event.is_pressed():
			# If picking
			if ui.is_picking():
				ui.pick(mouse_global_position)
				if not ui.operation_builder or not ui.operation_builder.is_ready():
					return AFTER_GUI_INPUT_STOP
			
			if modifier_ctrl and editor.get_tool() == Terrain3DEditor.HEIGHT:
				var height: float = terrain.data.get_height(mouse_global_position)
				ui.brush_data["height"] = height
				ui.tool_settings.set_setting("height", height)
				
			# If adjusting regions
			if editor.get_tool() == Terrain3DEditor.REGION:
				# Skip regions that already exist or don't
				var has_region: bool = terrain.data.has_regionp(mouse_global_position)
				var op: int = editor.get_operation()
				if	( has_region and op == Terrain3DEditor.ADD) or \
					( not has_region and op == Terrain3DEditor.SUBTRACT ):
					return AFTER_GUI_INPUT_STOP
			
			# If an automatic operation is ready to go (e.g. gradient)
			if ui.operation_builder and ui.operation_builder.is_ready():
				ui.operation_builder.apply_operation(editor, mouse_global_position, p_viewport_camera.rotation.y)
				return AFTER_GUI_INPUT_STOP
			
			# Mouse clicked, start editing. A previous stroke may still be open
			# while its collision refresh waits for a later frame.
			if editor.is_operating():
				_tunnel_close_editor_operation()
			_tunnel_stop_due = false
			editor.start_operation(mouse_global_position)
			_reset_tunnel_stroke()
			_apply_brush(mouse_global_position, p_viewport_camera, camera_pos, camera_dir)
			return AFTER_GUI_INPUT_STOP
		
		# _input_apply released, save undo data
		elif editor.is_operating():
			if ui != null and ui._tunnel_selected() and (_tunnel_work_left() or _tunnel_edited):
				# The rest of the drag finishes a few columns at a time.
				# Collision is refreshed after that, on its own frame.
				_tunnel_holding = false
				if not _tunnel_work_left():
					_tunnel_finish_stroke()
			else:
				_tunnel_close_editor_operation()
				_reset_tunnel_stroke()
			return AFTER_GUI_INPUT_STOP

	return AFTER_GUI_INPUT_PASS


func _read_input(p_event: InputEvent = null) -> AfterGUIInput:
	## Determine if user is moving camera or applying
	if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) or \
		p_event is InputEventMouseButton and p_event.is_released() and \
		p_event.get_button_index() == MOUSE_BUTTON_LEFT:
			_input_mode = 1 
	else:
			_input_mode = 0
	
	match get_setting("editors/3d/navigation/navigation_scheme", 0):
		2, 1: # Modo, Maya
			if Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT) or \
	 			( Input.is_key_pressed(KEY_ALT) and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) ):
					_input_mode = -1 
			if p_event is InputEventMouseButton and p_event.is_released() and \
				( p_event.get_button_index() == MOUSE_BUTTON_RIGHT or \
				( Input.is_key_pressed(KEY_ALT) and p_event.get_button_index() == MOUSE_BUTTON_LEFT )):
					rmb_release_time = Time.get_ticks_msec()
		0, _: # Godot
			if Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT) or \
				Input.is_mouse_button_pressed(MOUSE_BUTTON_MIDDLE):
					_input_mode = -1 
			if p_event is InputEventMouseButton and p_event.is_released() and \
				( p_event.get_button_index() == MOUSE_BUTTON_RIGHT or \
				p_event.get_button_index() == MOUSE_BUTTON_MIDDLE ):
					rmb_release_time = Time.get_ticks_msec()
	if _mouse_captured() or _editor_freelook_active():
		_input_mode = -1
	elif p_event is InputEventMouse:
		var mouse_event := p_event as InputEventMouse
		var nav_buttons := MOUSE_BUTTON_MASK_RIGHT | MOUSE_BUTTON_MASK_MIDDLE
		if mouse_event.button_mask & nav_buttons:
			_input_mode = -1
	if _input_mode < 0:
		# Camera is moving, skip input
		return AFTER_GUI_INPUT_PASS

	## Determine modifiers pressed
	modifier_shift = Input.is_key_pressed(KEY_SHIFT)
	
	# Editor responds to modifier_ctrl so we must register touchscreen Invert 
	if _use_meta:
		modifier_ctrl = Input.is_key_pressed(KEY_META) || ui.inverted_input
	else:
		modifier_ctrl = Input.is_key_pressed(KEY_CTRL) || ui.inverted_input
	
	# Keybind enum: Alt,Space,Meta,Capslock
	var alt_key: int
	match get_setting("terrain3d/config/alt_key_bind", 0):
		3: alt_key = KEY_CAPSLOCK
		2: alt_key = KEY_META
		1: alt_key = KEY_SPACE
		0, _: alt_key = KEY_ALT
	modifier_alt = Input.is_key_pressed(alt_key)
	var current_mods: int = int(modifier_shift) | int(modifier_ctrl) << 1 | int(modifier_alt) << 2

	## Process Hotkeys
	if p_event is InputEventKey and \
			current_mods == 0 and \
			p_event.is_pressed() and \
			consume_hotkey(p_event):
		# Hotkey found, consume event, and stop input processing
		EditorInterface.get_editor_viewport_3d().set_input_as_handled()
		return AFTER_GUI_INPUT_STOP

	# Brush data is cleared on set_tool, or clicking textures in the asset dock
	# Update modifiers if changed or missing
	if  _last_modifiers != current_mods or not ui.brush_data.has("modifier_shift"):
		_last_modifiers = current_mods
		ui.brush_data["modifier_shift"] = modifier_shift
		ui.brush_data["modifier_ctrl"] = modifier_ctrl
		ui.brush_data["modifier_alt"] = modifier_alt
		ui.set_active_operation()

	## Continue processing input
	return AFTER_GUI_INPUT_CUSTOM


func _mouse_captured() -> bool:
	if Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
		return true
	return DisplayServer.mouse_get_mode() == DisplayServer.MOUSE_MODE_CAPTURED


func _is_freelook_toggle(key: InputEventKey) -> bool:
	if key.echo or not key.pressed:
		return false
	if key.ctrl_pressed or key.alt_pressed or key.meta_pressed or not key.shift_pressed:
		return false
	return key.keycode == KEY_F or key.physical_keycode == KEY_F


func _is_freelook_exit(key: InputEventKey) -> bool:
	return key.pressed and not key.echo and (key.keycode == KEY_ESCAPE or key.physical_keycode == KEY_ESCAPE)


func _is_freelook_move_key(key: InputEventKey) -> bool:
	var code := key.keycode if key.keycode != KEY_NONE else key.physical_keycode
	return code == KEY_W or code == KEY_A or code == KEY_S or code == KEY_D \
			or code == KEY_Q or code == KEY_E \
			or key.physical_keycode == KEY_W or key.physical_keycode == KEY_A \
			or key.physical_keycode == KEY_S or key.physical_keycode == KEY_D \
			or key.physical_keycode == KEY_Q or key.physical_keycode == KEY_E


func _track_editor_freelook(p_event: InputEvent) -> void:
	if p_event == null:
		return
	if p_event is InputEventMouseButton:
		var button := p_event as InputEventMouseButton
		if button.button_index == MOUSE_BUTTON_RIGHT or button.button_index == MOUSE_BUTTON_MIDDLE:
			_freelook_held = button.pressed
			# Releasing the flight button leaves freelook, including a Shift+F flight.
			if not button.pressed:
				_freelook_toggle = false
		elif button.button_index == MOUSE_BUTTON_LEFT and button.pressed and not _mouse_captured():
			_freelook_toggle = false
			_freelook_held = false
	elif p_event is InputEventKey:
		var key := p_event as InputEventKey
		if _is_freelook_toggle(key):
			# Set, don't toggle. A second copy of this key must not cancel the flight
			# before the editor captures the mouse.
			_freelook_toggle = true
			_freelook_arm_frames = 0
		elif _is_freelook_exit(key):
			_freelook_toggle = false
			_freelook_held = false


func _editor_freelook_active() -> bool:
	return _freelook_toggle or _freelook_held


func _flight_blocks_terrain(p_event: InputEvent) -> bool:
	if _mouse_captured() or _editor_freelook_active():
		return true
	if p_event is InputEventMouseButton:
		var button := p_event as InputEventMouseButton
		return button.button_index == MOUSE_BUTTON_RIGHT or button.button_index == MOUSE_BUTTON_MIDDLE
	if p_event is InputEventMouse:
		var mouse_event := p_event as InputEventMouse
		var nav_buttons := MOUSE_BUTTON_MASK_RIGHT | MOUSE_BUTTON_MASK_MIDDLE
		if mouse_event.button_mask & nav_buttons:
			return true
		return Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT) or Input.is_mouse_button_pressed(MOUSE_BUTTON_MIDDLE)
	if p_event is InputEventKey:
		var key := p_event as InputEventKey
		if _is_freelook_toggle(key) or _is_freelook_exit(key):
			return true
		if _is_freelook_move_key(key) and (Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT) or Input.is_mouse_button_pressed(MOUSE_BUTTON_MIDDLE)):
			return true
	return false


func _apply_brush(mouse_position: Vector3, camera: Camera3D, _ray_origin: Vector3, _ray_dir: Vector3) -> void:
	if ui != null and ui._tunnel_selected():
		# Same height stamp as Raise. The slider angle keeps 0 level with the world axes.
		editor.operate(mouse_position, _tunnel_yaw)
	else:
		editor.operate(mouse_position, camera.rotation.y)
	if editor.get_tool() == Terrain3DEditor.AUTOSHADER:
		_stamp_lava_paint(mouse_position)


# The autoshader bit is already on for untouched ground, so the lava look
# uses base texture 31. Size is the brush diameter, the same as the decal.
func _stamp_lava_paint(center: Vector3) -> void:
	if not is_terrain_valid() or ui == null or terrain.data == null:
		return
	var diameter := float(ui.brush_data.get("size", 20.0))
	var radius := maxf(diameter * 0.5, 0.5)
	var spacing := float(terrain.vertex_spacing)
	if spacing < 0.25:
		spacing = 1.0
	var painting := editor.get_operation() == Terrain3DEditor.ADD
	var extent := int(ceil(radius / spacing))
	var origin_x := int(round(center.x / spacing))
	var origin_z := int(round(center.z / spacing))
	var radius_sq := radius * radius
	for iz in range(-extent, extent + 1):
		for ix in range(-extent, extent + 1):
			var wx := float(origin_x + ix) * spacing
			var wz := float(origin_z + iz) * spacing
			var dx := wx - center.x
			var dz := wz - center.z
			if dx * dx + dz * dz > radius_sq:
				continue
			var lookup := Vector3(wx, center.y, wz)
			if not terrain.data.has_regionp(lookup):
				continue
			if painting:
				terrain.data.set_control(lookup, _LAVA_CONTROL)
				continue
			var current := int(terrain.data.get_control(lookup))
			var base_id := ((current & 0xFFFFFFFF) >> 27) & 31
			if base_id == 31:
				terrain.data.set_control(lookup, _LAVA_CLEAR)
	terrain.data.update_maps(Terrain3DRegion.TYPE_CONTROL, false, false)


func _reset_tunnel_stroke() -> void:
	_tunnel_last = Vector3(INF, INF, INF)
	_tunnel_plane_origin = Vector3(INF, INF, INF)
	_tunnel_into = Vector3.ZERO
	_tunnel_ray = Vector3.ZERO
	_tunnel_right = Vector3.ZERO
	_tunnel_up = Vector3.ZERO
	_tunnel_backed.clear()
	_tunnel_base_height.clear()
	_tunnel_cut_depth.clear()
	_tunnel_stroke_texture = -1
	_tunnel_path.clear()
	_tunnel_next_ms = 0
	_tunnel_holding = false
	_tunnel_pending_dot = false
	_tunnel_scan_on = false
	_tunnel_scan_wrote = false
	_tunnel_edited = false
	_tunnel_stroke_shape = ""
	_tunnel_stroke_half = 0.0
	_tunnel_stroke_depth = 0.0
	_tunnel_stroke_bore = 0.0
	_tunnel_stroke_reach = 0.0
	_tunnel_stroke_filling = false
	_tunnel_region_locs.clear()


func _tunnel_stroke_active() -> bool:
	return ui != null and ui._tunnel_selected() and _tunnel_plane_origin.x < 1.0e20


func _tunnel_work_left() -> bool:
	return _tunnel_scan_on or _tunnel_pending_dot or not _tunnel_path.is_empty()


# Removes the ground inside the visible shape and lays a new mesh on its faces.
# The mouse event only queues the stroke. Frames after that edit a few
# columns at a time. Ctrl, or the fill button, clears the cut.
func _operate_tunnel(hit: Vector3, camera: Camera3D, ray_origin: Vector3, ray_dir: Vector3) -> void:
	if camera == null or ui == null:
		return
	var center: Vector3 = hit
	var starting: bool = _tunnel_plane_origin.x > 1.0e20
	if starting:
		_tunnel_begin_plane(hit, camera, ray_dir)
	_tunnel_remember_stroke()
	_tunnel_holding = true
	if starting:
		_tunnel_last = center
		_tunnel_path.clear()
		_tunnel_pending_dot = true
		_tunnel_next_ms = Time.get_ticks_msec()
		_tunnel_shell_verts = PackedVector3Array()
		_tunnel_shell_norms = PackedVector3Array()
		_tunnel_shell_uvs = PackedVector2Array()
		_tunnel_stamps.clear()
		_tunnel_active = null
		_tunnel_mouth_built = false
		_tunnel_mouth_emitted = false
		_tunnel_pre_click = 0
		_tunnel_cap_ring = PackedVector3Array()
		_tunnel_cap_top = PackedVector3Array()
		_tunnel_cap_forward = Vector3.FORWARD
		_tunnel_cap_drag = Vector3.ZERO
		_tunnel_skirted.clear()
		_tunnel_undo_before = _tunnel_shell_snapshot()
		_tunnel_undo_armed = true
		_tunnel_undo_edited = false
		return
	if _tunnel_path.is_empty() or _tunnel_path[_tunnel_path.size() - 1].distance_squared_to(center) >= 0.04:
		_tunnel_path.append(center)


func _tunnel_remember_stroke() -> void:
	_tunnel_stroke_shape = ui._tunnel_shape()
	_tunnel_stroke_half = ui.tunnel_half_size()
	_tunnel_stroke_depth = ui.tunnel_indent_meters()
	_tunnel_stroke_bore = ui.tunnel_bore(_tunnel_stroke_half)
	_tunnel_stroke_length = ui.tunnel_length(_tunnel_stroke_half)
	_tunnel_stroke_basis = _tunnel_cut_basis
	_tunnel_stroke_reach = ui.tunnel_reach(_tunnel_stroke_shape, _tunnel_stroke_half)
	_tunnel_stroke_filling = ui.tunnel_filling(ui.inverted_input or modifier_ctrl)
	_tunnel_stroke_texture = _tunnel_selected_texture()


# Edits the queued drag a few columns at a time. Map uploads and collision
# stay off the mouse event, and off each other. Rebuilding collision in the
# same call as the height upload was closing the editor.
func _tunnel_tick() -> void:
	if _tunnel_cursor_placed and ui != null and ui._tunnel_selected():
		_tunnel_sync_cursor(_tunnel_cursor_point, _tunnel_camera)
	elif ui != null and not ui._tunnel_selected():
		_tunnel_hide_cursor()
	if _tunnel_stop_due:
		_tunnel_stop_due = false
		if editor != null and editor.is_operating() and not _tunnel_holding and not _tunnel_scan_on and _tunnel_path.is_empty() and not _tunnel_pending_dot:
			_tunnel_close_editor_operation()
			return
	if _tunnel_scan_on:
		_tunnel_scan_chunk()
		return
	if _tunnel_hold_ray and is_terrain_valid():
		var held_origin: Vector3 = _tunnel_hold_ray_origin
		var held_dir: Vector3 = _tunnel_hold_ray_dir
		_tunnel_hold_ray = false
		var held_hit: Vector3 = terrain.get_intersection(held_origin, held_dir, true)
		var held_miss: bool = held_hit.z > 3.4e38 or is_nan(held_hit.y)
		if not held_miss:
			mouse_global_position = held_hit
			_tunnel_sync_cursor(held_hit, _tunnel_camera)
			if _tunnel_holding and _tunnel_camera != null and is_instance_valid(_tunnel_camera):
				_operate_tunnel(held_hit, _tunnel_camera, held_origin, held_dir)
	if _tunnel_collision_due and not _tunnel_holding and _tunnel_path.is_empty() and not _tunnel_pending_dot:
		if _tunnel_collision_wait:
			_tunnel_collision_wait = false
			return
		_tunnel_apply_collision()
		return
	if _tunnel_last.x > 1.0e20 or ui == null or not is_terrain_valid():
		return
	var now: int = Time.get_ticks_msec()
	if now < _tunnel_next_ms:
		return
	if _tunnel_pending_dot:
		_tunnel_pending_dot = false
		_tunnel_begin_scan(_tunnel_last, _tunnel_last)
		return
	if _tunnel_path.is_empty():
		if not _tunnel_holding:
			_tunnel_finish_stroke()
		return
	var budget: float = maxf(_tunnel_stroke_half, 0.5)
	var from: Vector3 = _tunnel_last
	var cursor: Vector3 = _tunnel_last
	while budget > 0.001 and not _tunnel_path.is_empty():
		var target: Vector3 = _tunnel_path[0]
		var span: float = cursor.distance_to(target)
		if span <= 0.001:
			_tunnel_path.remove_at(0)
			continue
		if span <= budget:
			cursor = target
			budget -= span
			_tunnel_path.remove_at(0)
		else:
			cursor = cursor.lerp(target, budget / span)
			budget = 0.0
	if cursor.distance_squared_to(from) > 0.000001:
		_tunnel_last = cursor
		_tunnel_begin_scan(from, cursor)
		return
	_tunnel_next_ms = now + TUNNEL_APPLY_DELAY_MS
	if not _tunnel_holding and _tunnel_path.is_empty():
		_tunnel_finish_stroke()


func _tunnel_finish_stroke() -> void:
	if not _tunnel_scan_filling:
		_tunnel_cap_end()
		_tunnel_flush_active()
	if _tunnel_edited:
		_tunnel_queue_collision()
	else:
		_tunnel_stop_due = true
	_reset_tunnel_stroke()


# Copies the regions this stroke changed. The refresh itself waits until
# the next frames, so it never shares a call with update_maps.
func _tunnel_queue_collision() -> void:
	for loc in _tunnel_region_locs:
		var spot: Vector2i = loc
		if not _tunnel_collide_queue.has(spot):
			_tunnel_collide_queue.append(spot)
	_tunnel_collision_due = true
	_tunnel_collision_wait = true


func _tunnel_begin_plane(hit: Vector3, camera: Camera3D, ray_dir: Vector3) -> void:
	var normal: Vector3 = terrain.data.get_normal(hit)
	if is_nan(normal.x) or normal.length_squared() < 0.0001:
		normal = Vector3.UP
	else:
		normal = normal.normalized()
	# The face we can see points back toward the camera.
	if normal.dot(ray_dir) > 0.0:
		normal = -normal
	_tunnel_into = -normal
	var cam_basis: Basis = camera.global_transform.basis
	var screen_up: Vector3 = cam_basis.y - normal * cam_basis.y.dot(normal)
	if screen_up.length_squared() < 0.0001:
		var cam_forward: Vector3 = -cam_basis.z
		screen_up = cam_forward - normal * cam_forward.dot(normal)
	if screen_up.length_squared() < 0.0001:
		screen_up = Vector3.FORWARD - normal * normal.z
	if screen_up.length_squared() < 0.0001:
		screen_up = Vector3.RIGHT
	screen_up = screen_up.normalized()
	var screen_right: Vector3 = screen_up.cross(normal)
	if screen_right.length_squared() < 0.0001:
		screen_right = Vector3.RIGHT
	elif screen_right.dot(cam_basis.x) < 0.0:
		screen_right = -screen_right
	_tunnel_up = screen_up
	_tunnel_right = screen_right.normalized()
	_tunnel_plane_origin = hit
	var aim: Vector3 = ray_dir
	if aim.length_squared() < 0.0001:
		aim = _tunnel_into
	else:
		aim = aim.normalized()
	# normal points back at the camera. The bore goes the other way.
	if aim.dot(normal) > 0.0:
		aim = -aim
	_tunnel_ray = aim


func _tunnel_on_plane(ray_origin: Vector3, ray_dir: Vector3, fallback: Vector3) -> Vector3:
	var outward: Vector3 = -_tunnel_into
	var denom: float = ray_dir.dot(outward)
	if absf(denom) < 0.00001:
		return fallback
	var t: float = (_tunnel_plane_origin - ray_origin).dot(outward) / denom
	if t < 0.0:
		return fallback
	return ray_origin + ray_dir * t


# Sets up one stretch. The columns are edited later, a few per frame.
func _tunnel_begin_scan(from: Vector3, to: Vector3) -> void:
	if _tunnel_scan_on or editor == null:
		return
	var spacing: float = terrain.get_vertex_spacing()
	var half: float = _tunnel_stroke_half
	if spacing <= 0.0 or half <= 0.0:
		return
	var into: Vector3 = _tunnel_into_at(from)
	var into_to: Vector3 = _tunnel_into_at(to)
	_tunnel_scan_into = into
	_tunnel_scan_into_to = into_to
	var depth_t: float = clampf(_tunnel_stroke_depth / TUNNEL_STRENGTH_SCALE, 0.0, 1.0)
	var depth: float = lerpf(half * 0.22, half * 0.7, depth_t)
	var buried_from: Vector3 = from + into * depth
	var buried_to: Vector3 = to + into_to * depth
	var min_x: float = minf(minf(from.x, to.x), minf(buried_from.x, buried_to.x)) - half
	var max_x: float = maxf(maxf(from.x, to.x), maxf(buried_from.x, buried_to.x)) + half
	var min_z: float = minf(minf(from.z, to.z), minf(buried_from.z, buried_to.z)) - half
	var max_z: float = maxf(maxf(from.z, to.z), maxf(buried_from.z, buried_to.z)) + half
	var box := Vector4(min_x, max_x, min_z, max_z)
	if is_nan(box.x) or is_nan(box.y) or is_nan(box.z) or is_nan(box.w):
		return
	var x0: int = int(floor(box.x / spacing))
	var x1: int = int(floor(box.y / spacing))
	var z0: int = int(floor(box.z / spacing))
	var z1: int = int(floor(box.w / spacing))
	var span_x: int = x1 - x0 + 1
	var span_z: int = z1 - z0 + 1
	if span_x <= 0 or span_z <= 0 or span_x > 100000 or span_z > 100000:
		return
	var columns: int = span_x * span_z
	if columns > TUNNEL_COLUMN_LIMIT:
		var keep: float = sqrt(float(TUNNEL_COLUMN_LIMIT) / float(columns))
		var fx: float = (from.x + to.x) * 0.5 / spacing
		var fz: float = (from.z + to.z) * 0.5 / spacing
		x0 = int(floor(fx + (float(x0) - fx) * keep))
		x1 = int(ceil(fx + (float(x1) - fx) * keep))
		z0 = int(floor(fz + (float(z0) - fz) * keep))
		z1 = int(ceil(fz + (float(z1) - fz) * keep))
		if x1 < x0 or z1 < z0:
			return
		columns = (x1 - x0 + 1) * (z1 - z0 + 1)
		if columns <= 0 or columns > TUNNEL_COLUMN_LIMIT * 2:
			return
	_tunnel_scan_from = from
	_tunnel_scan_to = to
	_tunnel_scan_x0 = x0
	_tunnel_scan_x1 = x1
	_tunnel_scan_z0 = z0
	_tunnel_scan_z1 = z1
	_tunnel_scan_x = x0
	_tunnel_scan_z = z0
	_tunnel_scan_spacing = spacing
	_tunnel_scan_shape = _tunnel_stroke_shape
	_tunnel_scan_half = half
	_tunnel_scan_meters = _tunnel_stroke_depth
	_tunnel_scan_bore = _tunnel_stroke_bore
	_tunnel_scan_length = _tunnel_stroke_length
	_tunnel_scan_basis = _tunnel_stroke_basis
	var spin: float = _tunnel_yaw
	if _tunnel_scan_into.length_squared() > 0.0001:
		_tunnel_scan_basis = _tunnel_surface_basis(-_tunnel_scan_into, spin)
	_tunnel_scan_filling = _tunnel_stroke_filling
	_tunnel_scan_wrote = false
	_tunnel_ring_columns.clear()
	_tunnel_scan_on = true
	_tunnel_scan_chunk()


# Edits one small block, then uploads the maps. Collision waits until the
# button is up and every queued block has finished.
func _tunnel_scan_chunk() -> void:
	if not _tunnel_scan_on or not is_terrain_valid():
		_tunnel_scan_on = false
		return
	var visited: int = 0
	var wrote: bool = false
	while visited < TUNNEL_CELLS_PER_TICK and _tunnel_scan_on:
		if _tunnel_indent_column(_tunnel_scan_x, _tunnel_scan_z):
			wrote = true
		visited += 1
		_tunnel_scan_x += 1
		if _tunnel_scan_x > _tunnel_scan_x1:
			_tunnel_scan_x = _tunnel_scan_x0
			_tunnel_scan_z += 1
			if _tunnel_scan_z > _tunnel_scan_z1:
				_tunnel_scan_on = false
	if wrote:
		_tunnel_scan_wrote = true
	if _tunnel_scan_on:
		return
	if is_terrain_valid():
		if _tunnel_scan_filling:
			_tunnel_erase_swept()
		else:
			_tunnel_build_passage()
			_tunnel_patch_ring()
		_tunnel_flush_active()
	if _tunnel_scan_wrote and is_terrain_valid():
		_tunnel_edited = true
		_tunnel_undo_edited = true
		terrain.data.update_maps(Terrain3DRegion.TYPE_CONTROL, false, false)
	_tunnel_scan_wrote = false
	_tunnel_next_ms = Time.get_ticks_msec() + TUNNEL_APPLY_DELAY_MS
	if not _tunnel_holding and _tunnel_path.is_empty() and not _tunnel_pending_dot:
		_tunnel_finish_stroke()


# Alt-drag turns the cutter. The event is consumed so the drag does not carve.
func _tunnel_hover(_point: Vector3, camera: Camera3D, event: InputEvent) -> bool:
	if ui == null or not ui._tunnel_selected():
		_tunnel_hide_cursor()
		return false
	_tunnel_camera = camera
	_tunnel_hide_cursor()
	if event is InputEventMouseMotion and modifier_alt:
		var motion := event as InputEventMouseMotion
		_tunnel_spin(motion.relative, camera)
		ui.update_decal()
		return true
	return false


func _tunnel_spin(relative: Vector2, _camera: Camera3D) -> void:
	_tunnel_yaw -= (relative.x + relative.y) * 0.008
	_tunnel_yaw = clampf(_tunnel_yaw, 0.0, PI)
	_tunnel_aim_set = true
	_tunnel_push_rotate()


func _tunnel_nudge(yaw_step: float, pitch_step: float) -> void:
	_tunnel_yaw += yaw_step + pitch_step
	_tunnel_yaw = clampf(_tunnel_yaw, 0.0, PI)
	_tunnel_aim_set = true
	_tunnel_push_rotate()
	if _tunnel_cursor_placed:
		_tunnel_sync_cursor(_tunnel_cursor_point, _tunnel_camera)


# The Rotate slider is 0–180 degrees. 0 keeps the level surface basis.
func _tunnel_apply_rotate() -> void:
	if _tunnel_rotate_pushing or ui == null or ui.tool_settings == null:
		return
	var degrees: float = clampf(float(ui.tool_settings.get_setting("carve_rotate")), 0.0, 180.0)
	_tunnel_yaw = deg_to_rad(degrees)
	_tunnel_aim_set = true
	if _tunnel_cursor_placed:
		_tunnel_sync_cursor(_tunnel_cursor_point, _tunnel_camera)


func _tunnel_push_rotate() -> void:
	if ui == null or ui.tool_settings == null:
		return
	var degrees: float = clampf(roundf(rad_to_deg(_tunnel_yaw)), 0.0, 180.0)
	var current: float = float(ui.tool_settings.get_setting("carve_rotate"))
	if absf(current - degrees) < 0.5:
		return
	_tunnel_rotate_pushing = true
	ui.tool_settings.set_setting("carve_rotate", degrees)
	_tunnel_rotate_pushing = false


func _tunnel_current_basis(_camera: Camera3D) -> Basis:
	return Basis(Vector3.UP, _tunnel_yaw) * Basis(Vector3.RIGHT, _tunnel_pitch)


func _tunnel_sync_cursor(point: Vector3, camera: Camera3D) -> void:
	if camera != null and not is_instance_valid(camera):
		camera = null
	if not is_terrain_valid() or ui == null:
		return
	var shape: String = ui._tunnel_shape()
	if shape == "":
		_tunnel_hide_cursor()
		return
	_tunnel_cursor_point = point
	_tunnel_cursor_placed = true
	var outward: Vector3 = _tunnel_face_outward(point, camera)
	var spin: float = _tunnel_yaw
	_tunnel_cut_basis = _tunnel_surface_basis(outward, spin)
	var half: float = ui.tunnel_half_size()
	_tunnel_ensure_cursor()
	if _tunnel_cursor == null:
		return
	_tunnel_rebuild_cursor(shape, half, half * 2.0)
	_tunnel_cursor.global_transform = Transform3D(_tunnel_cut_basis, point + outward * 0.06)
	_tunnel_cursor.visible = true


func _tunnel_ensure_cursor() -> void:
	if _tunnel_cursor != null and is_instance_valid(_tunnel_cursor):
		return
	_tunnel_cursor = Node3D.new()
	_tunnel_cursor.name = "TunnelCursor"
	var body := MeshInstance3D.new()
	body.name = "Body"
	body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	body.material_override = _tunnel_cursor_material(Color(0.62, 0.9, 1.0, 0.24))
	var edges := MeshInstance3D.new()
	edges.name = "Edges"
	edges.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	edges.material_override = _tunnel_cursor_material(Color(0.9, 0.98, 1.0, 0.95))
	_tunnel_cursor.add_child(body)
	_tunnel_cursor.add_child(edges)
	terrain.add_child(_tunnel_cursor, false, Node.INTERNAL_MODE_BACK)
	_tunnel_cursor_key = ""


func _tunnel_cursor_material(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_color = color
	mat.disable_receive_shadows = true
	return mat


func _tunnel_rebuild_cursor(shape: String, half: float, _length: float) -> void:
	var key: String = "%s|%.3f" % [shape, half]
	if key == _tunnel_cursor_key:
		return
	_tunnel_cursor_key = key
	var body := _tunnel_cursor.get_node_or_null("Body") as MeshInstance3D
	var edges := _tunnel_cursor.get_node_or_null("Edges") as MeshInstance3D
	if body == null or edges == null:
		return
	body.mesh = _tunnel_flat_mesh(shape, half)
	edges.mesh = _tunnel_flat_edges(shape, half)


func _tunnel_face_outward(point: Vector3, camera: Camera3D) -> Vector3:
	return _tunnel_outward_at(point, camera)


func _tunnel_outward_at(point: Vector3, camera: Camera3D) -> Vector3:
	var normal := Vector3.UP
	if is_terrain_valid():
		var sampled: Vector3 = terrain.data.get_normal(point)
		if not is_nan(sampled.x) and sampled.length_squared() > 0.0001:
			normal = sampled.normalized()
	if camera != null and is_instance_valid(camera):
		var to_cam: Vector3 = camera.global_position - point
		if normal.dot(to_cam) < 0.0:
			normal = -normal
	return normal


func _tunnel_into_at(point: Vector3) -> Vector3:
	var normal := Vector3.UP
	if is_terrain_valid():
		var sampled: Vector3 = terrain.data.get_normal(point)
		if not is_nan(sampled.x) and sampled.length_squared() > 0.0001:
			normal = sampled.normalized()
	return -normal


func _tunnel_surface_basis(normal: Vector3, spin: float) -> Basis:
	var n: Vector3 = normal.normalized()
	var ref := Vector3.FORWARD
	if absf(n.dot(Vector3.UP)) < 0.85:
		ref = Vector3.UP
	var x: Vector3 = ref.cross(n)
	if x.length_squared() < 0.0001:
		x = Vector3.RIGHT
	x = x.normalized()
	var z: Vector3 = n.cross(x).normalized()
	x = x.rotated(n, spin)
	z = z.rotated(n, spin)
	return Basis(x, n, z)


func _tunnel_flat_points(shape: String, half: float) -> PackedVector3Array:
	var pts := PackedVector3Array()
	if shape == "square":
		pts.append(Vector3(-half, 0.0, -half))
		pts.append(Vector3(half, 0.0, -half))
		pts.append(Vector3(half, 0.0, half))
		pts.append(Vector3(-half, 0.0, half))
	elif shape == "triangle":
		var tri_h: float = half * sqrt(3.0)
		var apex: float = tri_h * (2.0 / 3.0)
		var base: float = -tri_h / 3.0
		pts.append(Vector3(0.0, 0.0, apex))
		pts.append(Vector3(-half, 0.0, base))
		pts.append(Vector3(half, 0.0, base))
	else:
		var steps: int = 20
		for i in steps:
			var ang: float = TAU * float(i) / float(steps)
			pts.append(Vector3(cos(ang) * half, 0.0, sin(ang) * half))
	return pts


func _tunnel_flat_mesh(shape: String, half: float) -> ArrayMesh:
	var p: PackedVector3Array = _tunnel_flat_points(shape, half)
	var verts := PackedVector3Array()
	if p.size() >= 3:
		for i in range(1, p.size() - 1):
			_tunnel_add_tri(verts, p[0], p[i], p[i + 1])
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _tunnel_flat_edges(shape: String, half: float) -> ArrayMesh:
	var p: PackedVector3Array = _tunnel_flat_points(shape, half)
	var verts := PackedVector3Array()
	for i in p.size():
		_tunnel_add_line(verts, p[i], p[(i + 1) % p.size()])
	return _tunnel_line_mesh(verts)


func _tunnel_hide_cursor() -> void:
	if _tunnel_cursor != null and is_instance_valid(_tunnel_cursor):
		_tunnel_cursor.visible = false


func _tunnel_drop_cursor() -> void:
	if _tunnel_cursor != null and is_instance_valid(_tunnel_cursor):
		_tunnel_cursor.queue_free()
	_tunnel_cursor = null
	_tunnel_cursor_key = ""
	_tunnel_cursor_placed = false


func _tunnel_shape_extents(shape: String, half: float, _length: float) -> Vector3:
	if shape == "triangle":
		var base_r: float = half * sqrt(8.0 / 9.0)
		return Vector3(base_r, half, base_r)
	return Vector3(half, half, half)


func _tunnel_volume_aabb(center: Vector3, orient: Basis, shape: String, half: float, length: float) -> Vector4:
	var extents: Vector3 = _tunnel_shape_extents(shape, half, length)
	var min_x: float = center.x
	var max_x: float = center.x
	var min_z: float = center.z
	var max_z: float = center.z
	for ix in 2:
		for iy in 2:
			for iz in 2:
				var sign := Vector3(-1.0 if ix == 0 else 1.0, -1.0 if iy == 0 else 1.0, -1.0 if iz == 0 else 1.0)
				var corner: Vector3 = center + orient.x * sign.x * extents.x + orient.y * sign.y * extents.y + orient.z * sign.z * extents.z
				min_x = minf(min_x, corner.x)
				max_x = maxf(max_x, corner.x)
				min_z = minf(min_z, corner.z)
				max_z = maxf(max_z, corner.z)
	return Vector4(min_x, max_x, min_z, max_z)


# Local axis dotted with the vertical world line through (wx, wz).
# x is the bias, y is the slope in world Y.
func _tunnel_axis_line(axis: Vector3, origin: Vector3, wx: float, wz: float) -> Vector2:
	var bias: float = axis.x * (wx - origin.x) + axis.z * (wz - origin.z) - axis.y * origin.y
	return Vector2(bias, axis.y)


# World Y interval where this column is inside the cutter.
func _tunnel_cutter_span(wx: float, wz: float, origin: Vector3, orient: Basis, shape: String, half: float, length: float) -> Vector2:
	var extents: Vector3 = _tunnel_shape_extents(shape, half, length)
	var reach: float = extents.x + extents.y + extents.z
	var span := Vector2(origin.y - reach, origin.y + reach)
	var lx: Vector2 = _tunnel_axis_line(orient.x, origin, wx, wz)
	var ly: Vector2 = _tunnel_axis_line(orient.y, origin, wx, wz)
	var lz: Vector2 = _tunnel_axis_line(orient.z, origin, wx, wz)
	if shape == "circle":
		return _tunnel_sphere_span(lx, ly, lz, half, span)
	if shape == "triangle":
		return _tunnel_tetra_span(lx, ly, lz, half, span)
	span = _tunnel_clip_max(lx.x, lx.y, extents.x, span)
	span = _tunnel_clip_max(-lx.x, -lx.y, extents.x, span)
	span = _tunnel_clip_max(ly.x, ly.y, extents.y, span)
	span = _tunnel_clip_max(-ly.x, -ly.y, extents.y, span)
	span = _tunnel_clip_max(lz.x, lz.y, extents.z, span)
	span = _tunnel_clip_max(-lz.x, -lz.y, extents.z, span)
	return span


func _tunnel_sphere_span(lx: Vector2, ly: Vector2, lz: Vector2, radius: float, span: Vector2) -> Vector2:
	var a: float = lx.y * lx.y + ly.y * ly.y + lz.y * lz.y
	var b: float = 2.0 * (lx.x * lx.y + ly.x * ly.y + lz.x * lz.y)
	var c: float = lx.x * lx.x + ly.x * ly.x + lz.x * lz.x - radius * radius
	return _tunnel_quad_span(a, b, c, span)


func _tunnel_quad_span(a: float, b: float, c: float, span: Vector2) -> Vector2:
	if is_nan(span.x) or span.x > span.y:
		return Vector2(NAN, NAN)
	if a < 0.0000001:
		if absf(b) < 0.0000001:
			if c <= 0.0:
				return span
			return Vector2(NAN, NAN)
		var edge: float = -c / b
		if b > 0.0:
			if span.x > edge:
				return Vector2(NAN, NAN)
			return Vector2(span.x, minf(span.y, edge))
		var lo: float = maxf(span.x, edge)
		if lo > span.y:
			return Vector2(NAN, NAN)
		return Vector2(lo, span.y)
	var disc: float = b * b - 4.0 * a * c
	if disc < 0.0:
		return Vector2(NAN, NAN)
	var root: float = sqrt(disc)
	var y0: float = (-b - root) / (2.0 * a)
	var y1: float = (-b + root) / (2.0 * a)
	if y0 > y1:
		var swap: float = y0
		y0 = y1
		y1 = swap
	var low: float = maxf(span.x, y0)
	var high: float = minf(span.y, y1)
	if low > high:
		return Vector2(NAN, NAN)
	return Vector2(low, high)


# Regular tetrahedron, centroid at the origin, point on local +Y.
# The circumradius matches the sphere so the three cutters share a size.
func _tunnel_tetra_points(radius: float) -> PackedVector3Array:
	var base_y: float = -radius / 3.0
	var base_r: float = radius * sqrt(8.0 / 9.0)
	var pts := PackedVector3Array()
	for i in 3:
		var ang: float = TAU * float(i) / 3.0
		pts.append(Vector3(cos(ang) * base_r, base_y, sin(ang) * base_r))
	pts.append(Vector3(0.0, radius, 0.0))
	return pts


func _tunnel_tetra_span(lx: Vector2, ly: Vector2, lz: Vector2, radius: float, span: Vector2) -> Vector2:
	var p: PackedVector3Array = _tunnel_tetra_points(radius)
	span = _tunnel_clip_face(p[0], p[1], p[3], lx, ly, lz, span)
	span = _tunnel_clip_face(p[1], p[2], p[3], lx, ly, lz, span)
	span = _tunnel_clip_face(p[2], p[0], p[3], lx, ly, lz, span)
	span = _tunnel_clip_face(p[0], p[2], p[1], lx, ly, lz, span)
	return span


# Keeps the half-space on the centroid side of one face.
func _tunnel_clip_face(a: Vector3, b: Vector3, c: Vector3, lx: Vector2, ly: Vector2, lz: Vector2, span: Vector2) -> Vector2:
	var n: Vector3 = (b - a).cross(c - a)
	if n.length_squared() < 0.0000001:
		return span
	if n.dot(a) < 0.0:
		n = -n
	var rhs: float = n.dot(a)
	var bias: float = n.x * lx.x + n.y * ly.x + n.z * lz.x
	var slope: float = n.x * lx.y + n.y * ly.y + n.z * lz.y
	return _tunnel_clip_max(bias, slope, rhs, span)


func _tunnel_add_line(verts: PackedVector3Array, a: Vector3, b: Vector3) -> void:
	verts.append(a)
	verts.append(b)


func _tunnel_line_mesh(verts: PackedVector3Array) -> ArrayMesh:
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, arrays)
	return mesh


func _tunnel_box_edges(extents: Vector3) -> ArrayMesh:
	var verts := PackedVector3Array()
	var corners: Array[Vector3] = []
	for ix in 2:
		for iy in 2:
			for iz in 2:
				corners.append(Vector3(-extents.x if ix == 0 else extents.x, -extents.y if iy == 0 else extents.y, -extents.z if iz == 0 else extents.z))
	for i in corners.size():
		for j in range(i + 1, corners.size()):
			var delta: Vector3 = corners[j] - corners[i]
			var shared: int = 0
			if is_zero_approx(delta.x):
				shared += 1
			if is_zero_approx(delta.y):
				shared += 1
			if is_zero_approx(delta.z):
				shared += 1
			if shared == 2:
				_tunnel_add_line(verts, corners[i], corners[j])
	return _tunnel_line_mesh(verts)


func _tunnel_tetra_mesh(radius: float) -> ArrayMesh:
	var p: PackedVector3Array = _tunnel_tetra_points(radius)
	var verts := PackedVector3Array()
	_tunnel_add_tri(verts, p[0], p[1], p[3])
	_tunnel_add_tri(verts, p[1], p[2], p[3])
	_tunnel_add_tri(verts, p[2], p[0], p[3])
	_tunnel_add_tri(verts, p[0], p[2], p[1])
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _tunnel_add_tri(verts: PackedVector3Array, a: Vector3, b: Vector3, c: Vector3) -> void:
	verts.append(a)
	verts.append(b)
	verts.append(c)


func _tunnel_tetra_edges(radius: float) -> ArrayMesh:
	var p: PackedVector3Array = _tunnel_tetra_points(radius)
	var verts := PackedVector3Array()
	_tunnel_add_line(verts, p[0], p[1])
	_tunnel_add_line(verts, p[1], p[2])
	_tunnel_add_line(verts, p[2], p[0])
	_tunnel_add_line(verts, p[0], p[3])
	_tunnel_add_line(verts, p[1], p[3])
	_tunnel_add_line(verts, p[2], p[3])
	return _tunnel_line_mesh(verts)


func _tunnel_sphere_edges(radius: float) -> ArrayMesh:
	var verts := PackedVector3Array()
	var steps: int = 24
	for ring in 3:
		var previous := Vector3.ZERO
		for step in steps + 1:
			var ang: float = TAU * float(step) / float(steps)
			var point := Vector3.ZERO
			if ring == 0:
				point = Vector3(cos(ang), sin(ang), 0.0) * radius
			elif ring == 1:
				point = Vector3(cos(ang), 0.0, sin(ang)) * radius
			else:
				point = Vector3(0.0, cos(ang), sin(ang)) * radius
			if step > 0:
				_tunnel_add_line(verts, previous, point)
			previous = point
	return _tunnel_line_mesh(verts)


func _tunnel_passage_depth() -> float:
	var t: float = clampf(_tunnel_scan_meters / TUNNEL_STRENGTH_SCALE, 0.0, 1.0)
	return lerpf(_tunnel_scan_half * 0.22, _tunnel_scan_half * 0.7, t)


func _tunnel_passage_frame(forward: Vector3) -> Basis:
	var f: Vector3 = forward
	if f.length_squared() < 0.000001:
		f = _tunnel_scan_into
	if f.length_squared() < 0.000001:
		f = Vector3.DOWN
	f = f.normalized()
	var right: Vector3 = _tunnel_scan_basis.x - f * _tunnel_scan_basis.x.dot(f)
	var up: Vector3 = _tunnel_scan_basis.z - f * _tunnel_scan_basis.z.dot(f)
	if right.length_squared() < 0.0001:
		right = up.cross(f)
	if up.length_squared() < 0.0001:
		up = f.cross(right)
	if right.length_squared() < 0.0001:
		right = Vector3.RIGHT
	right = right.normalized()
	up = up - right * up.dot(right)
	if up.length_squared() < 0.0001:
		up = f.cross(right)
	up = up.normalized()
	return Basis(right, up, f)


func _tunnel_section_hits(point: Vector3, a: Vector3, b: Vector3, expand: float) -> bool:
	if ui == null:
		return false
	var ab: Vector3 = b - a
	var len2: float = ab.length_squared()
	var t: float = 0.0
	var forward: Vector3 = _tunnel_scan_into
	if len2 > 0.000001:
		t = clampf((point - a).dot(ab) / len2, 0.0, 1.0)
		forward = ab
	elif forward.length_squared() < 0.0001:
		return false
	var closest: Vector3 = a + ab * t
	var frame: Basis = _tunnel_passage_frame(forward)
	var delta: Vector3 = point - closest
	var reach: float = maxf(_tunnel_scan_half + expand, 0.05)
	return ui.tunnel_contains(_tunnel_scan_shape, delta.dot(frame.x), delta.dot(frame.y), reach)


func _tunnel_passage_hits(point: Vector3, expand: float) -> bool:
	if ui == null:
		return false
	var into: Vector3 = _tunnel_scan_into
	if into.length_squared() < 0.0001:
		return false
	var from_s: Vector3 = _tunnel_scan_from
	var to_s: Vector3 = _tunnel_scan_to
	var span: Vector3 = to_s - from_s
	var len2: float = span.length_squared()
	var along_path: float = 0.0
	if len2 > 0.000001:
		along_path = clampf((point - from_s).dot(span) / len2, 0.0, 1.0)
	var closest: Vector3 = from_s + span * along_path
	var into_b: Vector3 = _tunnel_scan_into_to
	if into_b.length_squared() > 0.0001:
		into = into.lerp(into_b, along_path).normalized()
	var delta: Vector3 = point - closest
	var depth: float = _tunnel_passage_depth()
	var into_dist: float = delta.dot(into)
	if into_dist < -0.12 or into_dist > depth + 0.15 + expand:
		return false
	var lateral: Vector3 = delta - into * into_dist
	var frame: Basis = _tunnel_passage_frame(into)
	var reach: float = maxf(_tunnel_scan_half + expand, 0.05)
	return ui.tunnel_contains(_tunnel_scan_shape, lateral.dot(frame.x), lateral.dot(frame.y), reach)


func _tunnel_section_ring(center: Vector3, right: Vector3, up: Vector3, scale: float) -> PackedVector3Array:
	var half: float = _tunnel_scan_half * scale
	var pts := PackedVector3Array()
	if _tunnel_scan_shape == "square":
		pts.append(center + right * half + up * half)
		pts.append(center - right * half + up * half)
		pts.append(center - right * half - up * half)
		pts.append(center + right * half - up * half)
	elif _tunnel_scan_shape == "triangle":
		var tri_h: float = half * sqrt(3.0)
		var apex: float = tri_h * (2.0 / 3.0)
		var base: float = -tri_h / 3.0
		pts.append(center + up * apex)
		pts.append(center - right * half + up * base)
		pts.append(center + right * half + up * base)
	else:
		var steps: int = 12
		for i in steps:
			var ang: float = TAU * float(i) / float(steps)
			pts.append(center + right * cos(ang) * half + up * sin(ang) * half)
	return pts


func _tunnel_emit_tri(a: Vector3, b: Vector3, c: Vector3) -> void:
	_tunnel_clip_buf.resize(0)
	_tunnel_clip_tri(a, b, c, _tunnel_clip_buf)
	var j: int = 0
	while j + 2 < _tunnel_clip_buf.size():
		_tunnel_push_tri(_tunnel_clip_buf[j], _tunnel_clip_buf[j + 1], _tunnel_clip_buf[j + 2])
		j += 3


func _tunnel_emit_wound(a: Vector3, b: Vector3, c: Vector3, outward: Vector3) -> void:
	var n: Vector3 = (b - a).cross(c - a)
	if n.length_squared() < 0.0000001:
		return
	if n.dot(outward) < 0.0:
		_tunnel_emit_tri(a, c, b)
	else:
		_tunnel_emit_tri(a, b, c)


func _tunnel_extrude(a_center: Vector3, b_center: Vector3, forward_hint: Vector3) -> void:
	if _tunnel_shell_verts.size() > 60000:
		return
	var forward: Vector3 = b_center - a_center
	if forward.length_squared() < 0.000001:
		forward = forward_hint
	if forward.length_squared() < 0.000001:
		return
	var frame: Basis = _tunnel_passage_frame(forward)
	var ring_a: PackedVector3Array = _tunnel_section_ring(a_center, frame.x, frame.y, _tunnel_lip_scale())
	var ring_b: PackedVector3Array = _tunnel_section_ring(b_center, frame.x, frame.y, 1.0)
	var count: int = ring_a.size()
	if count < 3 or ring_b.size() != count:
		return
	var mid: Vector3 = (a_center + b_center) * 0.5
	for i in count:
		var j: int = (i + 1) % count
		var radial: Vector3 = (ring_a[i] + ring_b[i]) * 0.5 - mid
		_tunnel_emit_wound(ring_a[i], ring_a[j], ring_b[j], radial)
		_tunnel_emit_wound(ring_a[i], ring_b[j], ring_b[i], radial)
	_tunnel_cap_ring = ring_b
	_tunnel_cap_forward = frame.z


func _tunnel_lip_scale() -> float:
	if _tunnel_scan_half <= 0.05:
		return 1.0
	return 1.0 + _tunnel_scan_spacing * 0.75 / _tunnel_scan_half


func _tunnel_frame_for(into: Vector3) -> Basis:
	var saved: Basis = _tunnel_scan_basis
	if into.length_squared() > 0.0001:
		var spin: float = _tunnel_yaw
		_tunnel_scan_basis = _tunnel_surface_basis(-into.normalized(), spin)
	var frame: Basis = _tunnel_passage_frame(into)
	_tunnel_scan_basis = saved
	return frame


func _tunnel_connect_rings(ring_a: PackedVector3Array, ring_b: PackedVector3Array, outward_from: Vector3) -> void:
	var count: int = ring_a.size()
	if count < 3 or ring_b.size() != count:
		return
	for i in count:
		var j: int = (i + 1) % count
		var radial: Vector3 = (ring_a[i] + ring_b[i]) * 0.5 - outward_from
		_tunnel_emit_wound(ring_a[i], ring_a[j], ring_b[j], radial)
		_tunnel_emit_wound(ring_a[i], ring_b[j], ring_b[i], radial)


func _tunnel_trim_shell(count: int) -> void:
	if count < 0:
		count = 0
	if _tunnel_shell_verts.size() > count:
		_tunnel_shell_verts.resize(count)
	if _tunnel_shell_norms.size() > count:
		_tunnel_shell_norms.resize(count)
	if _tunnel_shell_uvs.size() > count:
		_tunnel_shell_uvs.resize(count)


func _tunnel_emit_quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, outward: Vector3) -> void:
	_tunnel_emit_wound(a, b, c, outward)
	_tunnel_emit_wound(a, c, d, outward)


func _tunnel_fan_floor(ring: PackedVector3Array, forward: Vector3) -> void:
	if ring.size() < 3 or _tunnel_shell_verts.size() > 60000:
		return
	var center := Vector3.ZERO
	for point in ring:
		center += point
	center /= float(ring.size())
	var face: Vector3 = forward
	if face.length_squared() < 0.0001:
		face = Vector3.UP
	for i in ring.size():
		var a: Vector3 = ring[i]
		var b: Vector3 = ring[(i + 1) % ring.size()]
		var n: Vector3 = (a - center).cross(b - center)
		if n.dot(face) < 0.0:
			_tunnel_emit_tri(center, b, a)
		else:
			_tunnel_emit_tri(center, a, b)


# Drag along the face, with the press direction removed.
func _tunnel_tangent_drag(from_s: Vector3, to_s: Vector3, into: Vector3) -> Vector3:
	var drag: Vector3 = to_s - from_s
	if into.length_squared() > 0.0001:
		var n: Vector3 = into.normalized()
		drag = drag - n * drag.dot(n)
	if drag.length_squared() < 0.000001:
		return Vector3.ZERO
	return drag.normalized()


func _tunnel_ring_center(ring: PackedVector3Array) -> Vector3:
	var center := Vector3.ZERO
	if ring.is_empty():
		return center
	for point in ring:
		center += point
	return center / float(ring.size())


# Walls for one end of the shape. Positive keep_sign keeps the face that
# points along drag. Zero keeps every face, which is the stationary stamp.
func _tunnel_end_walls(top: PackedVector3Array, bot: PackedVector3Array, center: Vector3, drag: Vector3, keep_sign: float) -> void:
	var count: int = top.size()
	if count < 3 or bot.size() != count:
		return
	var use_drag: bool = drag.length_squared() > 0.0001 and absf(keep_sign) > 0.01
	for i in count:
		var j: int = (i + 1) % count
		var outward: Vector3 = (top[i] + top[j]) * 0.5 - center
		if use_drag:
			var reach: float = outward.length()
			if reach < 0.0001:
				continue
			var along: float = outward.dot(drag) / reach
			if keep_sign > 0.0 and along < 0.45:
				continue
			if keep_sign < 0.0 and along > -0.45:
				continue
		_tunnel_emit_quad(top[i], top[j], bot[j], bot[i], outward)


func _tunnel_sweep_span(top_a: PackedVector3Array, bot_a: PackedVector3Array, top_b: PackedVector3Array, bot_b: PackedVector3Array, from_s: Vector3, drag: Vector3) -> void:
	var count: int = top_a.size()
	if count < 3 or top_b.size() != count or bot_a.size() != count or bot_b.size() != count:
		return
	var center_a: Vector3 = _tunnel_ring_center(bot_a)
	var center_b: Vector3 = _tunnel_ring_center(bot_b)
	var floor_up: Vector3 = -drag
	if _tunnel_scan_into.length_squared() > 0.0001:
		floor_up = -_tunnel_scan_into.normalized()
	for i in count:
		var j: int = (i + 1) % count
		_tunnel_emit_wound(center_a, bot_a[i], bot_b[i], floor_up)
		_tunnel_emit_wound(center_a, bot_b[i], center_b, floor_up)
		var outward: Vector3 = (top_a[i] + top_a[j]) * 0.5 - from_s
		var reach: float = outward.length()
		var along: float = 0.0
		if reach > 0.0001 and drag.length_squared() > 0.0001:
			along = outward.dot(drag) / reach
		if absf(along) < 0.5:
			var rear: int = i
			var front: int = j
			if top_a[j].dot(drag) < top_a[i].dot(drag):
				rear = j
				front = i
			_tunnel_emit_quad(top_a[rear], top_b[front], bot_b[front], bot_a[rear], outward)
		var vertex_out: Vector3 = top_a[i] - from_s
		var vertex_reach: float = vertex_out.length()
		var vertex_along: float = 0.0
		if vertex_reach > 0.0001 and drag.length_squared() > 0.0001:
			vertex_along = vertex_out.dot(drag) / vertex_reach
		if absf(vertex_along) < 0.55:
			_tunnel_emit_quad(top_a[i], top_b[i], bot_b[i], bot_a[i], vertex_out)


func _tunnel_build_passage() -> void:
	if _tunnel_shell_verts.size() > 60000:
		return
	var into: Vector3 = _tunnel_scan_into
	if into.length_squared() < 0.0001:
		return
	var into_to: Vector3 = _tunnel_scan_into_to
	if into_to.length_squared() < 0.0001:
		into_to = into
	var depth: float = _tunnel_passage_depth()
	var from_s: Vector3 = _tunnel_scan_from
	var to_s: Vector3 = _tunnel_scan_to
	var frame_a: Basis = _tunnel_frame_for(into)
	var frame_b: Basis = _tunnel_frame_for(into_to)
	var lip: float = _tunnel_lip_scale()
	var top_a: PackedVector3Array = _tunnel_section_ring(from_s, frame_a.x, frame_a.y, lip)
	var bot_a: PackedVector3Array = _tunnel_section_ring(from_s + into * depth, frame_a.x, frame_a.y, 1.0)
	var dragging: bool = from_s.distance_squared_to(to_s) > 0.000001
	if not dragging:
		_tunnel_pre_click = _tunnel_shell_verts.size()
		_tunnel_connect_rings(top_a, bot_a, from_s + into * depth * 0.5)
		_tunnel_fan_floor(bot_a, -into)
		_tunnel_mouth_built = true
		_tunnel_mouth_emitted = false
		_tunnel_cap_ring = bot_a
		_tunnel_cap_top = PackedVector3Array()
		_tunnel_cap_forward = -into
		_tunnel_cap_drag = Vector3.ZERO
		return
	var drag: Vector3 = _tunnel_tangent_drag(from_s, to_s, into)
	if not _tunnel_mouth_emitted:
		# The stationary stamp includes every face. A drag replaces it with
		# the back of the shape, then the sweep carries the sides forward.
		_tunnel_trim_shell(_tunnel_pre_click)
		_tunnel_skirted.clear()
		_tunnel_end_walls(top_a, bot_a, from_s, drag, -1.0)
		_tunnel_fan_floor(bot_a, -into)
		_tunnel_mouth_built = true
		_tunnel_mouth_emitted = true
	var top_b: PackedVector3Array = _tunnel_section_ring(to_s, frame_b.x, frame_b.y, lip)
	var bot_b: PackedVector3Array = _tunnel_section_ring(to_s + into_to * depth, frame_b.x, frame_b.y, 1.0)
	_tunnel_sweep_span(top_a, bot_a, top_b, bot_b, from_s, drag)
	_tunnel_cap_ring = bot_b
	_tunnel_cap_top = top_b
	_tunnel_cap_forward = -into_to
	_tunnel_cap_drag = drag


func _tunnel_cap_end() -> void:
	var ring: PackedVector3Array = _tunnel_cap_ring
	if ring.size() < 3 or _tunnel_shell_verts.size() > 60000:
		return
	if _tunnel_cap_top.size() == ring.size():
		var center: Vector3 = _tunnel_ring_center(_tunnel_cap_top)
		_tunnel_end_walls(_tunnel_cap_top, ring, center, _tunnel_cap_drag, 1.0)
		_tunnel_fan_floor(ring, _tunnel_cap_forward)
	_tunnel_cap_ring = PackedVector3Array()
	_tunnel_cap_top = PackedVector3Array()


# Opens ground that sits inside the passage. Height stays put, so the
# hillside texture stays on the hillside. The cave itself is a new mesh.
func _tunnel_indent_column(gx: int, gz: int) -> bool:
	var spacing: float = _tunnel_scan_spacing
	var from: Vector3 = _tunnel_scan_from
	var wx: float = float(gx) * spacing
	var wz: float = float(gz) * spacing
	var lookup := Vector3(wx + spacing * 0.25, from.y, wz + spacing * 0.25)
	if not terrain.data.has_regionp(lookup):
		return false
	var height_pixel: Color = terrain.data.get_pixel(Terrain3DRegion.TYPE_HEIGHT, lookup)
	var height: float = height_pixel.r
	if not is_finite(height):
		return false
	var column := Vector2i(gx, gz)
	if not _tunnel_base_height.has(column):
		_tunnel_base_height[column] = height
	var vertex := Vector3(wx, height, wz)
	if not _tunnel_passage_hits(vertex, 0.0):
		return false
	var already: bool = bool(terrain.data.get_control_hole(lookup))
	if _tunnel_scan_filling:
		if not already:
			return false
	elif already:
		return false
	var region: Terrain3DRegion = terrain.data.get_regionp(lookup)
	if region == null or editor == null:
		return false
	var region_id: int = region.get_instance_id()
	if not _tunnel_backed.has(region_id):
		editor.backup_region(region)
		_tunnel_backed[region_id] = true
		var region_loc: Vector2i = region.location
		if not _tunnel_region_locs.has(region_loc):
			_tunnel_region_locs.append(region_loc)
	terrain.data.set_control_hole(lookup, not _tunnel_scan_filling)
	if not _tunnel_scan_filling:
		_tunnel_ring_columns.append(column)
	return true


func _tunnel_close_editor_operation() -> void:
	if _tunnel_undo_armed and _tunnel_undo_edited:
		_tunnel_undo_after = _tunnel_shell_snapshot()
		_tunnel_undo_ready = true
		_tunnel_rebuild_cut_collision()
	_tunnel_undo_armed = false
	_tunnel_undo_edited = false
	if editor != null and editor.is_operating():
		editor.stop_operation()
	_tunnel_undo_ready = false


func _tunnel_height_at(x: float, z: float) -> float:
	if not is_terrain_valid():
		return NAN
	var lookup := Vector3(x, _tunnel_scan_from.y, z)
	if not terrain.data.has_regionp(lookup):
		return NAN
	return terrain.data.get_height(lookup)


func _tunnel_column_holed(gx: int, gz: int) -> bool:
	var spacing: float = _tunnel_scan_spacing
	if spacing <= 0.0 or not is_terrain_valid():
		return false
	var lookup := Vector3(float(gx) * spacing + spacing * 0.25, _tunnel_scan_from.y, float(gz) * spacing + spacing * 0.25)
	if not terrain.data.has_regionp(lookup):
		return false
	return bool(terrain.data.get_control_hole(lookup))


func _tunnel_point_in_volume(point: Vector3, origin: Vector3, orient: Basis, shape: String, half: float, length: float, expand: float) -> bool:
	var use_half: float = maxf(half + expand, 0.05)
	var use_length: float = maxf(length + expand * 2.0, use_half * 2.0)
	if shape == "circle":
		use_length = use_half * 2.0
	var span: Vector2 = _tunnel_cutter_span(point.x, point.z, origin, orient, shape, use_half, use_length)
	if is_nan(span.x) or span.x > span.y:
		return false
	return point.y >= span.x - expand and point.y <= span.y + expand


func _tunnel_swept_contains(point: Vector3, expand: float) -> bool:
	return _tunnel_passage_hits(point, expand)


func _tunnel_hidden_by_stamp(point: Vector3) -> bool:
	for stamp in _tunnel_stamps:
		if not (stamp is Dictionary):
			continue
		var data: Dictionary = stamp
		var origin: Vector3 = data["origin"]
		var orient: Basis = data["basis"]
		var shape: String = str(data["shape"])
		var half: float = float(data["half"])
		var length: float = float(data["length"])
		if _tunnel_point_in_volume(point, origin, orient, shape, half, length, -0.08):
			return true
	return false


func _tunnel_face_steps(span_m: float) -> int:
	var spacing: float = 1.0
	if is_terrain_valid():
		spacing = maxf(float(terrain.get_vertex_spacing()), 0.25)
	var steps: int = int(ceil(maxf(span_m, spacing) / spacing))
	return clampi(steps, 2, 8)


func _tunnel_bilinear(a: Vector3, b: Vector3, c: Vector3, d: Vector3, u: float, v: float) -> Vector3:
	return a.lerp(b, u).lerp(d.lerp(c, u), v)


func _tunnel_append_wound(dst: PackedVector3Array, a: Vector3, b: Vector3, c: Vector3, outward: Vector3) -> void:
	var n: Vector3 = (b - a).cross(c - a)
	if n.length_squared() < 0.0000001:
		return
	if n.dot(outward) < 0.0:
		dst.append(a)
		dst.append(c)
		dst.append(b)
	else:
		dst.append(a)
		dst.append(b)
		dst.append(c)


func _tunnel_append_quad(dst: PackedVector3Array, a: Vector3, b: Vector3, c: Vector3, d: Vector3, outward: Vector3) -> void:
	var n_u: int = _tunnel_face_steps(a.distance_to(b))
	var n_v: int = _tunnel_face_steps(a.distance_to(d))
	for iu in n_u:
		for iv in n_v:
			var u0: float = float(iu) / float(n_u)
			var u1: float = float(iu + 1) / float(n_u)
			var v0: float = float(iv) / float(n_v)
			var v1: float = float(iv + 1) / float(n_v)
			var p00: Vector3 = _tunnel_bilinear(a, b, c, d, u0, v0)
			var p10: Vector3 = _tunnel_bilinear(a, b, c, d, u1, v0)
			var p01: Vector3 = _tunnel_bilinear(a, b, c, d, u0, v1)
			var p11: Vector3 = _tunnel_bilinear(a, b, c, d, u1, v1)
			_tunnel_append_wound(dst, p00, p10, p11, outward)
			_tunnel_append_wound(dst, p00, p11, p01, outward)


func _tunnel_bary(a: Vector3, b: Vector3, c: Vector3, i: int, j: int, n: int) -> Vector3:
	var k: int = n - i - j
	return (a * float(k) + b * float(i) + c * float(j)) / float(n)


func _tunnel_append_tri_face(dst: PackedVector3Array, a: Vector3, b: Vector3, c: Vector3, outward: Vector3, splits: int) -> void:
	for i in splits:
		var row: int = splits - i
		for j in row:
			var p00: Vector3 = _tunnel_bary(a, b, c, i, j, splits)
			var p10: Vector3 = _tunnel_bary(a, b, c, i + 1, j, splits)
			var p01: Vector3 = _tunnel_bary(a, b, c, i, j + 1, splits)
			_tunnel_append_wound(dst, p00, p10, p01, outward)
			if i + j + 1 < splits:
				var p11: Vector3 = _tunnel_bary(a, b, c, i + 1, j + 1, splits)
				_tunnel_append_wound(dst, p10, p11, p01, outward)


func _tunnel_sphere_point(u: float, v: float, radius: float) -> Vector3:
	var theta: float = u * TAU
	var phi: float = v * PI
	return Vector3(sin(phi) * cos(theta), cos(phi), sin(phi) * sin(theta)) * radius


func _tunnel_build_sphere(dst: PackedVector3Array, radius: float) -> void:
	var rings: int = clampi(_tunnel_face_steps(PI * radius), 6, 12)
	var segs: int = clampi(_tunnel_face_steps(TAU * radius), 8, 16)
	for y in rings:
		for x in segs:
			var p00: Vector3 = _tunnel_sphere_point(float(x) / float(segs), float(y) / float(rings), radius)
			var p10: Vector3 = _tunnel_sphere_point(float(x + 1) / float(segs), float(y) / float(rings), radius)
			var p01: Vector3 = _tunnel_sphere_point(float(x) / float(segs), float(y + 1) / float(rings), radius)
			var p11: Vector3 = _tunnel_sphere_point(float(x + 1) / float(segs), float(y + 1) / float(rings), radius)
			var outward: Vector3 = p00 + p10 + p01 + p11
			if outward.length_squared() < 0.0001:
				outward = Vector3.UP
			_tunnel_append_wound(dst, p00, p10, p11, outward)
			_tunnel_append_wound(dst, p00, p11, p01, outward)


func _tunnel_build_box(dst: PackedVector3Array, half: float, length: float) -> void:
	var e: Vector3 = _tunnel_shape_extents("square", half, length)
	_tunnel_append_quad(dst, Vector3(-e.x, e.y, -e.z), Vector3(e.x, e.y, -e.z), Vector3(e.x, e.y, e.z), Vector3(-e.x, e.y, e.z), Vector3.UP)
	_tunnel_append_quad(dst, Vector3(-e.x, -e.y, -e.z), Vector3(e.x, -e.y, -e.z), Vector3(e.x, -e.y, e.z), Vector3(-e.x, -e.y, e.z), Vector3.DOWN)
	_tunnel_append_quad(dst, Vector3(e.x, -e.y, -e.z), Vector3(e.x, -e.y, e.z), Vector3(e.x, e.y, e.z), Vector3(e.x, e.y, -e.z), Vector3.RIGHT)
	_tunnel_append_quad(dst, Vector3(-e.x, -e.y, e.z), Vector3(-e.x, -e.y, -e.z), Vector3(-e.x, e.y, -e.z), Vector3(-e.x, e.y, e.z), Vector3.LEFT)
	_tunnel_append_quad(dst, Vector3(-e.x, -e.y, e.z), Vector3(e.x, -e.y, e.z), Vector3(e.x, e.y, e.z), Vector3(-e.x, e.y, e.z), Vector3.BACK)
	_tunnel_append_quad(dst, Vector3(e.x, -e.y, -e.z), Vector3(-e.x, -e.y, -e.z), Vector3(-e.x, e.y, -e.z), Vector3(e.x, e.y, -e.z), Vector3.FORWARD)


func _tunnel_build_tetra(dst: PackedVector3Array, radius: float) -> void:
	var p: PackedVector3Array = _tunnel_tetra_points(radius)
	var splits: int = _tunnel_face_steps(radius * 2.0)
	_tunnel_append_tri_face(dst, p[0], p[1], p[3], _tunnel_tetra_outward(p[0], p[1], p[3]), splits)
	_tunnel_append_tri_face(dst, p[1], p[2], p[3], _tunnel_tetra_outward(p[1], p[2], p[3]), splits)
	_tunnel_append_tri_face(dst, p[2], p[0], p[3], _tunnel_tetra_outward(p[2], p[0], p[3]), splits)
	_tunnel_append_tri_face(dst, p[0], p[2], p[1], _tunnel_tetra_outward(p[0], p[2], p[1]), splits)


func _tunnel_tetra_outward(a: Vector3, b: Vector3, c: Vector3) -> Vector3:
	var n: Vector3 = (b - a).cross(c - a)
	if n.dot(a) < 0.0:
		n = -n
	if n.length_squared() < 0.0000001:
		return Vector3.UP
	return n.normalized()


func _tunnel_build_local(shape: String, half: float, length: float) -> void:
	var key: String = "%s|%.3f|%.3f" % [shape, half, length]
	if key == _tunnel_local_key and _tunnel_local_cache.size() >= 3:
		return
	_tunnel_local_key = key
	var dst := PackedVector3Array()
	if shape == "circle":
		_tunnel_build_sphere(dst, half)
	elif shape == "triangle":
		_tunnel_build_tetra(dst, half)
	else:
		_tunnel_build_box(dst, half, length)
	_tunnel_local_cache = dst


func _tunnel_ground_depth(point: Vector3) -> float:
	var h: float = _tunnel_height_at(point.x, point.z)
	if is_nan(h):
		return -1000.0
	return h - point.y + 0.08


# Where a previous stroke already pushed the heightmap down to the cutter
# floor, the real surface is the ground just outside the volume. The new
# faces are clipped to that roof so the walls stay with the shape.
func _tunnel_roof_at(x: float, z: float) -> float:
	var h: float = _tunnel_height_at(x, z)
	if is_nan(h):
		return NAN
	var spacing: float = 1.0
	if is_terrain_valid():
		spacing = maxf(float(terrain.get_vertex_spacing()), 0.25)
	var key := Vector2i(int(floor(x / spacing)), int(floor(z / spacing)))
	if _tunnel_roof_cache.has(key):
		var cached: Variant = _tunnel_roof_cache[key]
		if cached is float:
			return float(cached)
	var span: Vector2 = _tunnel_cutter_span(x, z, _tunnel_stamp_origin, _tunnel_scan_basis, _tunnel_scan_shape, _tunnel_scan_half, _tunnel_scan_length)
	var roof: float = h
	var thick: bool = not is_nan(span.x) and span.y - span.x > maxf(_tunnel_scan_half * 0.5, 0.35)
	if thick and h <= span.x + 0.25:
		roof = _tunnel_outside_roof(x, z, h, spacing)
	_tunnel_roof_cache[key] = roof
	return roof


func _tunnel_outside_roof(x: float, z: float, floor_h: float, spacing: float) -> float:
	var step: float = maxf(spacing, 0.5)
	var rise: float = maxf(_tunnel_scan_half * 0.45, 0.45)
	var reach: float = maxf(_tunnel_scan_half, _tunnel_scan_length * 0.5)
	var limit: float = maxf(reach, step) + step * 2.0
	var best: float = floor_h
	var hits: int = 0
	for k in 8:
		var ang: float = float(k) * TAU / 8.0
		var walked: float = step
		var found: bool = false
		while walked <= limit and not found:
			var sx: float = x + cos(ang) * walked
			var sz: float = z + sin(ang) * walked
			walked += step
			var sh: float = _tunnel_height_at(sx, sz)
			if is_nan(sh):
				found = true
				continue
			var span: Vector2 = _tunnel_cutter_span(sx, sz, _tunnel_stamp_origin, _tunnel_scan_basis, _tunnel_scan_shape, _tunnel_scan_half, _tunnel_scan_length)
			var outside: bool = is_nan(span.x) or sh > span.y + 0.05
			if not outside:
				continue
			found = true
			if sh >= floor_h + rise:
				if hits == 0 or sh < best:
					best = sh
				hits += 1
	if hits >= 3:
		return best
	return floor_h


func _tunnel_clip_tri(a: Vector3, b: Vector3, c: Vector3, dst: PackedVector3Array) -> void:
	var poly: Array[Vector3] = [a, b, c]
	var depth: Array[float] = [_tunnel_ground_depth(a), _tunnel_ground_depth(b), _tunnel_ground_depth(c)]
	var kept: Array[Vector3] = []
	for i in 3:
		var j: int = (i + 1) % 3
		var di: float = depth[i]
		var dj: float = depth[j]
		if di >= 0.0:
			kept.append(poly[i])
		if (di >= 0.0) != (dj >= 0.0):
			var denom: float = di - dj
			if absf(denom) > 0.0000001:
				kept.append(poly[i].lerp(poly[j], di / denom))
	if kept.size() < 3:
		return
	for k in range(1, kept.size() - 1):
		dst.append(kept[0])
		dst.append(kept[k])
		dst.append(kept[k + 1])


func _tunnel_push_tri(a: Vector3, b: Vector3, c: Vector3) -> void:
	var n: Vector3 = (b - a).cross(c - a)
	if n.length_squared() < 0.0000001:
		return
	n = n.normalized()
	_tunnel_shell_verts.append(a)
	_tunnel_shell_verts.append(b)
	_tunnel_shell_verts.append(c)
	_tunnel_shell_norms.append(n)
	_tunnel_shell_norms.append(n)
	_tunnel_shell_norms.append(n)
	_tunnel_shell_uvs.append(_tunnel_face_uv(a, n))
	_tunnel_shell_uvs.append(_tunnel_face_uv(b, n))
	_tunnel_shell_uvs.append(_tunnel_face_uv(c, n))


func _tunnel_face_uv(point: Vector3, normal: Vector3) -> Vector2:
	var scale: float = 0.2
	if absf(normal.y) >= 0.55:
		return Vector2(point.x, point.z) * scale
	if absf(normal.x) >= absf(normal.z):
		return Vector2(point.z, point.y) * scale
	return Vector2(point.x, point.y) * scale


func _tunnel_append_shape(origin: Vector3) -> void:
	_tunnel_stamp_origin = origin
	_tunnel_roof_cache.clear()
	var orient: Basis = _tunnel_scan_basis
	var count: int = _tunnel_local_cache.size()
	var i: int = 0
	while i + 2 < count:
		var a: Vector3 = origin + orient * _tunnel_local_cache[i]
		var b: Vector3 = origin + orient * _tunnel_local_cache[i + 1]
		var c: Vector3 = origin + orient * _tunnel_local_cache[i + 2]
		i += 3
		_tunnel_clip_buf.resize(0)
		_tunnel_clip_tri(a, b, c, _tunnel_clip_buf)
		var j: int = 0
		while j + 2 < _tunnel_clip_buf.size():
			var ca: Vector3 = _tunnel_clip_buf[j]
			var cb: Vector3 = _tunnel_clip_buf[j + 1]
			var cc: Vector3 = _tunnel_clip_buf[j + 2]
			j += 3
			if _tunnel_hidden_by_stamp((ca + cb + cc) / 3.0):
				continue
			_tunnel_push_tri(ca, cb, cc)
	_tunnel_stamps.append({
		"origin": origin,
		"basis": orient,
		"shape": _tunnel_scan_shape,
		"half": _tunnel_scan_half,
		"length": _tunnel_scan_length,
	})


func _tunnel_stamp_segment() -> void:
	_tunnel_build_local(_tunnel_scan_shape, _tunnel_scan_half, _tunnel_scan_length)
	var from: Vector3 = _tunnel_scan_from
	var travel: float = from.distance_to(_tunnel_scan_to)
	var step: float = maxf(_tunnel_scan_half * 0.75, 0.5)
	var count: int = int(ceil(travel / step)) + 1
	if count > 16:
		count = 16
	for i in count:
		var t: float = 0.0
		if count > 1:
			t = float(i) / float(count - 1)
		_tunnel_append_shape(from.lerp(_tunnel_scan_to, t))


func _tunnel_to_rim(inside: Vector3, outside: Vector3) -> Vector3:
	var lo: float = 0.0
	var hi: float = 1.0
	for _step in 6:
		var mid: float = (lo + hi) * 0.5
		var sample: Vector3 = inside.lerp(outside, mid)
		var h: float = _tunnel_height_at(sample.x, sample.z)
		if is_nan(h):
			hi = mid
			continue
		sample.y = h
		if _tunnel_swept_contains(sample, 0.0):
			lo = mid
		else:
			hi = mid
	var edge: Vector3 = inside.lerp(outside, hi)
	var edge_h: float = _tunnel_height_at(edge.x, edge.z)
	if is_nan(edge_h):
		return outside
	edge.y = edge_h
	return edge


func _tunnel_boundary_point(outside: Vector3, inside: Vector3) -> Vector3:
	var lo: float = 0.0
	var hi: float = 1.0
	for _step in 6:
		var mid: float = (lo + hi) * 0.5
		var sample: Vector3 = outside.lerp(inside, mid)
		if _tunnel_passage_hits(sample, 0.0):
			hi = mid
		else:
			lo = mid
	return outside.lerp(inside, hi)


# Keeps the hillside up to the outline. The interior stays open for the pressed shape.
func _tunnel_patch_quad(qx: int, qz: int) -> void:
	var key := Vector2i(qx, qz)
	if _tunnel_skirted.has(key) or _tunnel_shell_verts.size() > 60000:
		return
	var spacing: float = _tunnel_scan_spacing
	var corners: Array[Vector2i] = [
		Vector2i(qx, qz),
		Vector2i(qx + 1, qz),
		Vector2i(qx + 1, qz + 1),
		Vector2i(qx, qz + 1),
	]
	var pos: Array[Vector3] = []
	var inside: Array[bool] = []
	var inside_count: int = 0
	for i in 4:
		var cell: Vector2i = corners[i]
		var wx: float = float(cell.x) * spacing
		var wz: float = float(cell.y) * spacing
		var h: float = _tunnel_height_at(wx, wz)
		if is_nan(h):
			return
		var vertex := Vector3(wx, h, wz)
		var in_shape: bool = _tunnel_passage_hits(vertex, 0.0)
		if not in_shape and _tunnel_column_holed(cell.x, cell.y):
			return
		inside.append(in_shape)
		if in_shape:
			inside_count += 1
		pos.append(vertex)
	if inside_count == 0 or inside_count == 4:
		return
	_tunnel_skirted[key] = true
	var ring: Array[Vector3] = []
	for i in 4:
		var j: int = (i + 1) % 4
		if not inside[i]:
			ring.append(pos[i])
		if inside[i] != inside[j]:
			if inside[i]:
				ring.append(_tunnel_boundary_point(pos[j], pos[i]))
			else:
				ring.append(_tunnel_boundary_point(pos[i], pos[j]))
	if ring.size() < 3:
		return
	var outward: Vector3 = (pos[1] - pos[0]).cross(pos[2] - pos[0])
	if outward.length_squared() < 0.0000001:
		outward = Vector3.UP
	if _tunnel_camera != null and is_instance_valid(_tunnel_camera):
		if outward.dot(_tunnel_camera.global_position - pos[0]) < 0.0:
			outward = -outward
	elif outward.y < 0.0:
		outward = -outward
	for k in range(1, ring.size() - 1):
		_tunnel_emit_wound(ring[0], ring[k], ring[k + 1], outward)


func _tunnel_patch_ring() -> void:
	var seen: Dictionary = {}
	for column in _tunnel_ring_columns:
		for ox in 2:
			for oz in 2:
				var key := Vector2i(column.x - ox, column.y - oz)
				if seen.has(key):
					continue
				seen[key] = true
				_tunnel_patch_quad(key.x, key.y)


func _tunnel_picked_albedo() -> Texture2D:
	if _tunnel_stroke_texture < 0 or not is_terrain_valid() or terrain.assets == null:
		return null
	if not terrain.assets.has_method("get_texture_asset"):
		return null
	var asset: Object = terrain.assets.call("get_texture_asset", _tunnel_stroke_texture)
	if asset == null:
		return null
	var tex: Variant = asset.get("albedo_texture")
	if tex is Texture2D:
		return tex as Texture2D
	return null


func _tunnel_shell_material() -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.roughness = 0.92
	mat.albedo_color = Color(0.62, 0.58, 0.52)
	var albedo: Texture2D = _tunnel_picked_albedo()
	if albedo != null:
		mat.albedo_texture = albedo
		mat.albedo_color = Color.WHITE
	return mat


func _tunnel_own(node: Node) -> void:
	if not is_terrain_valid() or node == null:
		return
	var root: Node = terrain.owner
	if root == null:
		root = EditorInterface.get_edited_scene_root()
	if root == null or root == node:
		return
	if root.is_ancestor_of(node):
		node.owner = root


func _tunnel_find_cuts() -> Node3D:
	if _tunnel_cuts != null and is_instance_valid(_tunnel_cuts):
		return _tunnel_cuts
	if not is_terrain_valid():
		return null
	var found := terrain.get_node_or_null("TerrainCuts") as Node3D
	if found != null:
		_tunnel_cuts = found
	return _tunnel_cuts


func _tunnel_ensure_cuts() -> Node3D:
	var found: Node3D = _tunnel_find_cuts()
	if found != null:
		return found
	if not is_terrain_valid():
		return null
	_tunnel_cuts = Node3D.new()
	_tunnel_cuts.name = "TerrainCuts"
	terrain.add_child(_tunnel_cuts)
	_tunnel_own(_tunnel_cuts)
	return _tunnel_cuts


func _tunnel_flush_active() -> void:
	if _tunnel_shell_verts.size() < 3:
		return
	_tunnel_undo_edited = true
	var cuts: Node3D = _tunnel_ensure_cuts()
	if cuts == null:
		return
	if _tunnel_active == null or not is_instance_valid(_tunnel_active):
		_tunnel_active = MeshInstance3D.new()
		_tunnel_active.name = "Cut%d" % Time.get_ticks_msec()
		_tunnel_active.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		_tunnel_active.material_override = _tunnel_shell_material()
		cuts.add_child(_tunnel_active)
		_tunnel_own(_tunnel_active)
	var mesh := ArrayMesh.new()
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _tunnel_shell_verts
	arrays[Mesh.ARRAY_NORMAL] = _tunnel_shell_norms
	arrays[Mesh.ARRAY_TEX_UV] = _tunnel_shell_uvs
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_tunnel_active.mesh = mesh


func _tunnel_arm_collision(mesh_node: MeshInstance3D) -> void:
	if mesh_node == null:
		return
	var body := mesh_node.get_node_or_null("CutBody") as StaticBody3D
	if body == null:
		body = StaticBody3D.new()
		body.name = "CutBody"
		body.collision_layer = 1
		body.collision_mask = 1
		mesh_node.add_child(body)
		_tunnel_own(body)
	var shape_node := body.get_node_or_null("CutShape") as CollisionShape3D
	if shape_node == null:
		shape_node = CollisionShape3D.new()
		shape_node.name = "CutShape"
		body.add_child(shape_node)
		_tunnel_own(shape_node)
	if mesh_node.mesh == null or mesh_node.mesh.get_surface_count() == 0:
		shape_node.shape = null
		return
	shape_node.shape = mesh_node.mesh.create_trimesh_shape()


func _tunnel_rebuild_cut_collision() -> void:
	var cuts: Node3D = _tunnel_find_cuts()
	if cuts == null:
		return
	for child in cuts.get_children():
		if child is MeshInstance3D:
			_tunnel_arm_collision(child as MeshInstance3D)


func _tunnel_erase_swept() -> void:
	var cuts: Node3D = _tunnel_find_cuts()
	if cuts == null:
		return
	var doomed: Array[Node] = []
	for child in cuts.get_children():
		if not (child is MeshInstance3D):
			continue
		var mesh_node := child as MeshInstance3D
		if mesh_node.mesh == null or mesh_node.mesh.get_surface_count() == 0:
			continue
		var arrays: Array = mesh_node.mesh.surface_get_arrays(0)
		var src_v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var src_n: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var src_u: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var dst_v := PackedVector3Array()
		var dst_n := PackedVector3Array()
		var dst_u := PackedVector2Array()
		var removed: bool = false
		var tris: int = int(src_v.size() / 3)
		for i in tris:
			var a: Vector3 = src_v[i * 3]
			var b: Vector3 = src_v[i * 3 + 1]
			var c: Vector3 = src_v[i * 3 + 2]
			var margin: float = maxf(_tunnel_scan_spacing * 1.15, 0.45)
			if _tunnel_swept_contains((a + b + c) / 3.0, margin):
				removed = true
				continue
			dst_v.append(a)
			dst_v.append(b)
			dst_v.append(c)
			if src_n.size() == src_v.size():
				dst_n.append(src_n[i * 3])
				dst_n.append(src_n[i * 3 + 1])
				dst_n.append(src_n[i * 3 + 2])
			if src_u.size() == src_v.size():
				dst_u.append(src_u[i * 3])
				dst_u.append(src_u[i * 3 + 1])
				dst_u.append(src_u[i * 3 + 2])
		if not removed:
			continue
		_tunnel_undo_edited = true
		if dst_v.size() < 3:
			doomed.append(mesh_node)
			continue
		var mesh := ArrayMesh.new()
		var next: Array = []
		next.resize(Mesh.ARRAY_MAX)
		next[Mesh.ARRAY_VERTEX] = dst_v
		if dst_n.size() == dst_v.size():
			next[Mesh.ARRAY_NORMAL] = dst_n
		if dst_u.size() == dst_v.size():
			next[Mesh.ARRAY_TEX_UV] = dst_u
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, next)
		mesh_node.mesh = mesh
	for node in doomed:
		if node == _tunnel_active:
			_tunnel_active = null
		node.free()


func _tunnel_shell_snapshot() -> Array:
	var cuts: Node3D = _tunnel_find_cuts()
	var items: Array = []
	if cuts == null:
		return items
	for child in cuts.get_children():
		if not (child is MeshInstance3D):
			continue
		var mesh_node := child as MeshInstance3D
		if mesh_node.mesh == null or mesh_node.mesh.get_surface_count() == 0:
			continue
		var arrays: Array = mesh_node.mesh.surface_get_arrays(0)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		if verts.size() < 3:
			continue
		var norms: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var albedo: Texture2D = null
		var tint := Color(0.62, 0.58, 0.52)
		var mat := mesh_node.material_override as StandardMaterial3D
		if mat != null:
			albedo = mat.albedo_texture
			tint = mat.albedo_color
		items.append({
			"v": verts.duplicate(),
			"n": norms.duplicate(),
			"u": uvs.duplicate(),
			"albedo": albedo,
			"tint": tint,
		})
	return items


func _tunnel_apply_shell_snapshot(items: Array) -> void:
	var cuts: Node3D = _tunnel_ensure_cuts()
	if cuts == null:
		return
	var old: Array = cuts.get_children()
	for child in old:
		cuts.remove_child(child)
		child.free()
	_tunnel_active = null
	for item in items:
		if not (item is Dictionary):
			continue
		var data: Dictionary = item
		var raw_v: Variant = data.get("v", null)
		var raw_n: Variant = data.get("n", null)
		var raw_u: Variant = data.get("u", null)
		if not (raw_v is PackedVector3Array):
			continue
		var verts: PackedVector3Array = raw_v
		if verts.size() < 3:
			continue
		var norms := PackedVector3Array()
		var uvs := PackedVector2Array()
		if raw_n is PackedVector3Array:
			norms = raw_n
		if raw_u is PackedVector2Array:
			uvs = raw_u
		var mesh := ArrayMesh.new()
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		if norms.size() == verts.size():
			arrays[Mesh.ARRAY_NORMAL] = norms
		if uvs.size() == verts.size():
			arrays[Mesh.ARRAY_TEX_UV] = uvs
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var mesh_node := MeshInstance3D.new()
		mesh_node.name = "Cut%d" % (cuts.get_child_count() + 1)
		mesh_node.mesh = mesh
		mesh_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		var mat := StandardMaterial3D.new()
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mat.roughness = 0.92
		var tint: Color = Color(0.62, 0.58, 0.52)
		var raw_tint: Variant = data.get("tint", tint)
		if raw_tint is Color:
			tint = raw_tint
		mat.albedo_color = tint
		var raw_albedo: Variant = data.get("albedo", null)
		if raw_albedo is Texture2D:
			mat.albedo_texture = raw_albedo
			mat.albedo_color = Color.WHITE
		mesh_node.material_override = mat
		cuts.add_child(mesh_node)
		_tunnel_own(mesh_node)
		_tunnel_arm_collision(mesh_node)


func _tunnel_ray_tri(origin: Vector3, dir: Vector3, a: Vector3, b: Vector3, c: Vector3) -> float:
	var edge1: Vector3 = b - a
	var edge2: Vector3 = c - a
	var pvec: Vector3 = dir.cross(edge2)
	var det: float = edge1.dot(pvec)
	if absf(det) < 0.0000001:
		return -1.0
	var inv: float = 1.0 / det
	var tvec: Vector3 = origin - a
	var u: float = tvec.dot(pvec) * inv
	if u < 0.0 or u > 1.0:
		return -1.0
	var qvec: Vector3 = tvec.cross(edge1)
	var v: float = dir.dot(qvec) * inv
	if v < 0.0 or u + v > 1.0:
		return -1.0
	var t: float = edge2.dot(qvec) * inv
	if t < 0.0:
		return -1.0
	return t


func _tunnel_ray_cuts(origin: Vector3, dir: Vector3) -> Vector3:
	var cuts: Node3D = _tunnel_find_cuts()
	if cuts == null:
		return Vector3(NAN, NAN, NAN)
	var best_t: float = 1.0e20
	var best := Vector3(NAN, NAN, NAN)
	for child in cuts.get_children():
		if not (child is MeshInstance3D):
			continue
		var mesh_node := child as MeshInstance3D
		if mesh_node.mesh == null or mesh_node.mesh.get_surface_count() == 0:
			continue
		var arrays: Array = mesh_node.mesh.surface_get_arrays(0)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var xform: Transform3D = mesh_node.global_transform
		var local_o: Vector3 = xform.affine_inverse() * origin
		var local_d: Vector3 = xform.basis.inverse() * dir
		var tris: int = int(verts.size() / 3)
		for i in tris:
			var hit_t: float = _tunnel_ray_tri(local_o, local_d, verts[i * 3], verts[i * 3 + 1], verts[i * 3 + 2])
			if hit_t >= 0.0 and hit_t < best_t:
				best_t = hit_t
				best = xform * (local_o + local_d * hit_t)
	return best


# Keeps the Y interval where bias + slope * y stays at or under limit.
func _tunnel_clip_max(bias: float, slope: float, limit: float, span: Vector2) -> Vector2:
	if is_nan(span.x):
		return span
	if absf(slope) < 0.0000001:
		if bias <= limit:
			return span
		return Vector2(NAN, NAN)
	var edge: float = (limit - bias) / slope
	if slope > 0.0:
		if span.x > edge:
			return Vector2(NAN, NAN)
		return Vector2(span.x, minf(span.y, edge))
	if span.y < edge:
		return Vector2(NAN, NAN)
	return Vector2(maxf(span.x, edge), span.y)


func _tunnel_selected_texture() -> int:
	if ui == null:
		return -1
	var ids: Variant = ui.brush_data.get("texture_asset_ids", [])
	if not (ids is Array):
		return -1
	var id_list: Array = ids as Array
	if id_list.is_empty():
		return -1
	return int(id_list[0])


# Refreshes editor collision after the height textures are already uploaded.
# Dynamic / Editor ignores the region and rebuilds the patch around the camera,
# so one call covers the stroke. Full / Editor updates one edited region per
# frame. rebuild=true on a full terrain calls build() for every region, which
# is what was taking the editor down. Vector2i.MAX is never passed.
func _tunnel_apply_collision() -> void:
	if not is_terrain_valid():
		_tunnel_collision_due = false
		_tunnel_collision_wait = false
		_tunnel_collide_queue.clear()
		_tunnel_stop_due = true
		return
	var mode: int = int(terrain.collision_mode)
	var collision: Object = terrain.collision
	if mode == 2 and collision != null and collision.has_method("update") and not _tunnel_collide_queue.is_empty():
		var loc: Vector2i = _tunnel_collide_queue[0]
		_tunnel_collide_queue.clear()
		_tunnel_collision_due = false
		collision.call("update", loc, true)
		_tunnel_stop_due = true
		return
	if mode == 4 and collision != null and collision.has_method("update") and not _tunnel_collide_queue.is_empty():
		var loc_full: Vector2i = _tunnel_collide_queue[0]
		_tunnel_collide_queue.remove_at(0)
		collision.call("update", loc_full, false)
		if _tunnel_collide_queue.is_empty():
			_tunnel_collision_due = false
			_tunnel_stop_due = true
		return
	_tunnel_collision_due = false
	_tunnel_collision_wait = false
	_tunnel_collide_queue.clear()
	_tunnel_stop_due = true


# Returns true if hotkey matches and operation triggered
func consume_hotkey(p_event: InputEventKey) -> bool:
	# Handle repeatable keys
	if ui != null and ui._tunnel_selected():
		if p_event.keycode == KEY_COMMA:
			_tunnel_nudge(-0.1, 0.0)
			return true
		if p_event.keycode == KEY_PERIOD:
			_tunnel_nudge(0.1, 0.0)
			return true
		if p_event.keycode == KEY_SEMICOLON:
			_tunnel_nudge(0.0, -0.1)
			return true
		if p_event.keycode == KEY_APOSTROPHE:
			_tunnel_nudge(0.0, 0.1)
			return true
	match p_event.keycode:
		KEY_BRACKETLEFT:
			ui.tool_settings.set_setting("size", ui.tool_settings.get_setting("size") - 1)
			return true
		KEY_BRACKETRIGHT:
			ui.tool_settings.set_setting("size", ui.tool_settings.get_setting("size") + 1)
			return true
		KEY_MINUS:
			ui.tool_settings.set_setting("strength", ui.tool_settings.get_setting("strength") - 1)
			return true
		KEY_EQUAL:
			ui.tool_settings.set_setting("strength", ui.tool_settings.get_setting("strength") + 1)
			return true
		
	if p_event.is_echo():
		return false
		
	# Handle non-repeatable keys
	match p_event.keycode:
		KEY_1, KEY_KP_1:
			terrain.set_show_region_grid(!terrain.get_show_region_grid())
		KEY_2, KEY_KP_2:
			terrain.label_distance = 4096.0 if is_zero_approx(terrain.label_distance) else 0.0 
		KEY_3, KEY_KP_3:
			terrain.material.set_show_contours(!terrain.get_show_contours())
		KEY_4, KEY_KP_4:
			terrain.set_show_slope(!terrain.get_show_slope())
		KEY_5, KEY_KP_5:
			terrain.set_show_vertex_grid(!terrain.get_show_vertex_grid())
		KEY_E:
			ui.toolbar.get_button("AddRegion").set_pressed(true)
		KEY_R:
			ui.toolbar.get_button("Raise").set_pressed(true)
		KEY_H:
			ui.toolbar.get_button("Height").set_pressed(true)
		KEY_S:
			ui.toolbar.get_button("Slope").set_pressed(true)
		KEY_C:
			ui.toolbar.get_button("PaintColor").set_pressed(true)
		KEY_N:
			ui.toolbar.get_button("PaintNavigableArea").set_pressed(true)
		KEY_I:
			ui.toolbar.get_button("InstanceMeshes").set_pressed(true)
		KEY_X:
			ui.toolbar.get_button("AddHoles").set_pressed(true)
		KEY_W:
			ui.toolbar.get_button("PaintWetness").set_pressed(true)
		KEY_B:
			ui.toolbar.get_button("PaintTexture").set_pressed(true)
		KEY_V:
			ui.toolbar.get_button("SprayTexture").set_pressed(true)
		KEY_A:
			ui.toolbar.get_button("PaintAutoshader").set_pressed(true)
		KEY_T:
			ui.tool_settings.inverse_slope_range()
		_:
			return false
	return true


func _editor_view_camera() -> Camera3D:
	var viewport := EditorInterface.get_editor_viewport_3d(0)
	if viewport == null:
		return null
	return viewport.get_camera_3d()


func _edited_terrains(root: Node) -> Array[Terrain3D]:
	var found: Array[Terrain3D] = []
	if root is Terrain3D:
		found.append(root as Terrain3D)
	for node in root.find_children("", "Terrain3D", true, false):
		if node is Terrain3D:
			found.append(node as Terrain3D)
	return found


func _hold_editor_terrain(node: Node) -> void:
	if not (node is Terrain3D):
		return
	var terrain_node := node as Terrain3D
	# ENTER_TREE already enabled physics. Stop it before the next tick can
	# call _grab_camera with no camera. The deferred wake turns it back on.
	terrain_node.set_physics_process(false)
	_wake_editor_terrain.call_deferred(terrain_node)


# _grab_camera errors and disables LOD updates when this runs with no camera.
# Keep physics off until the editor view camera exists, then aim without
# writing clipmap_target (that property saves into the map).
func _wake_editor_terrain(node: Node) -> void:
	if not is_instance_valid(node) or not (node is Terrain3D):
		return
	var terrain_node := node as Terrain3D
	var cam := _editor_view_camera()
	if cam == null:
		terrain_node.set_physics_process(false)
		return
	if terrain_node.has_method("set_camera"):
		terrain_node.set_camera(cam)
	terrain_node.set_physics_process(true)
	_clipmap_camera = cam


func _aim_clipmap_camera() -> void:
	var cam := _editor_view_camera()
	var root := EditorInterface.get_edited_scene_root()
	if root == null:
		return
	if cam == null:
		for terrain_node in _edited_terrains(root):
			if is_instance_valid(terrain_node) and terrain_node.is_physics_processing():
				terrain_node.set_physics_process(false)
		return
	var camera_changed := cam != _clipmap_camera
	_clipmap_camera = cam
	for terrain_node in _edited_terrains(root):
		if not is_instance_valid(terrain_node):
			continue
		if camera_changed or not terrain_node.is_physics_processing():
			if terrain_node.has_method("set_camera"):
				terrain_node.set_camera(cam)
			terrain_node.set_physics_process(true)


func _on_scene_changed(scene_root: Node) -> void:
	_clipmap_camera = null
	if debug:
		print("Terrain3DEditorPlugin: _on_scene_changed: ", scene_root)
	if not scene_root:
		return
		
	for node in scene_root.find_children("", "Terrain3DObjects"):
		node.editor_setup(self)

	asset_dock.update_assets()


func get_terrain() -> Terrain3D:
	if is_terrain_valid():
		return terrain
	elif is_instance_valid(_last_terrain) and is_terrain_valid(_last_terrain):
		return _last_terrain
	else:
		return null


func is_terrain_valid(p_terrain: Terrain3D = null) -> bool:
	var t: Terrain3D
	if p_terrain:
		t = p_terrain
	else:
		t = terrain
	if is_instance_valid(t) and t.is_inside_tree() and t.data:
		return true
	return false


func is_selected() -> bool:
	var selected: Array[Node] = EditorInterface.get_selection().get_selected_nodes()
	for node in selected:
		if ( is_instance_valid(_last_terrain) and node.get_instance_id() == _last_terrain.get_instance_id() ) or \
			node is Terrain3D:
				return true
	return false	


func select_terrain() -> void:
	if debug and is_selected():
		print("Terrain3DEditorPlugin: Terrain is selected, skipping")
	if is_instance_valid(_last_terrain) and is_terrain_valid(_last_terrain) and not is_selected():
		var es: EditorSelection = EditorInterface.get_selection()
		if debug:
			print("Terrain3DEditorPlugin: Clearing and reselecting terrain")
		es.clear()
		es.add_node(_last_terrain)


## Editor Settings


func setup_editor_settings() -> void:
	editor_settings = EditorInterface.get_editor_settings()
	if not editor_settings.has_setting("terrain3d/config/alt_key_bind"):
		editor_settings.set("terrain3d/config/alt_key_bind", 0)
	var property_info = {
		"name": "terrain3d/config/alt_key_bind",
		"type": TYPE_INT,
		"hint": PROPERTY_HINT_ENUM,
		"hint_string": "Alt,Space,Meta,Capslock"
	}
	editor_settings.add_property_info(property_info)
	

func set_setting(p_str: String, p_value: Variant) -> void:
	editor_settings.set_setting(p_str, p_value)


func get_setting(p_str: String, p_default: Variant) -> Variant:
	if editor_settings.has_setting(p_str):
		return editor_settings.get_setting(p_str)
	else:
		return p_default


func has_setting(p_str: String) -> bool:
	return editor_settings.has_setting(p_str)


func erase_setting(p_str: String) -> void:
	editor_settings.erase(p_str)


## Undo / Redo Functions


func create_undo_action(p_action_name: String) -> void:
	get_undo_redo().create_action(p_action_name, UndoRedo.MERGE_DISABLE, terrain)
	# The terrain editor opens this action while it still can take methods.
	# The cut mesh rides the same undo as the hole map.
	if _tunnel_undo_ready:
		_tunnel_undo_ready = false
		add_undo_method(_tunnel_apply_shell_snapshot.bind(_tunnel_undo_before))
		add_do_method(_tunnel_apply_shell_snapshot.bind(_tunnel_undo_after))


func add_undo_method(p_method: Callable) -> void:
	var args := [ p_method.get_object(), p_method.get_method() ]
	args.append_array(p_method.get_bound_arguments())
	get_undo_redo().add_undo_method.callv(args)


func add_do_method(p_method: Callable) -> void:
	var args := [ p_method.get_object(), p_method.get_method() ]
	args.append_array(p_method.get_bound_arguments())
	get_undo_redo().add_do_method.callv(args)


func commit_action(p_execute: bool) -> void:
	get_undo_redo().commit_action(p_execute)

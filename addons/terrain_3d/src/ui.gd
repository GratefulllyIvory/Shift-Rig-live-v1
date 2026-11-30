# Copyright © 2023-2026 Cory Petkovsek, Roope Palmroos, and Contributors.
# UI for Terrain3D
extends Node


# Includes
const TerrainMenu: Script = preload("res://addons/terrain_3d/menu/terrain_menu.gd")
const TerrainToolbar: Script = preload("res://addons/terrain_3d/src/toolbar.gd")
const TerrainToolSettings: Script = preload("res://addons/terrain_3d/src/tool_settings.gd")
const OperationBuilder: Script = preload("res://addons/terrain_3d/src/operation_builder.gd")
const GradientOperationBuilder: Script = preload("res://addons/terrain_3d/src/gradient_operation_builder.gd")
const LIVE_INFO_PANEL: String = "res://addons/terrain_3d/src/live_info_panel.tscn"

# Decal colors
const COLOR_RAISE := Color(1., 1., 1.) # White
const COLOR_LOWER := Color(0.2, 0.2, 0.2) # Dark gray
const COLOR_SMOOTH := Color(0.5, 0.0, 0.2) # Dark Red
const COLOR_AVERAGE := Color(0.6, 0.1, 0.3) # Neutral purple
const COLOR_LIFT := Color(1.0, 0.6, 0.0) # Bright orange
const COLOR_FLATTEN := Color(0.0, 0.6, 1.0) # Cyan
const COLOR_HEIGHT := Color(0.0, 0.8, 0.8) # Brighter cyan
const COLOR_SLOPE := Color(1.0, 1.0, 0.0) # Bright yellow
const COLOR_PAINT := Color(0.0, 0.5, 0.0) # Dark green
const COLOR_SPRAY := Color(0.4, 0.8, 0.4) # Lighter green
const COLOR_UNSPRAY := Color(0.5, 0.2, 0.5) # Neutral purple
const COLOR_WET := Color(0.4, 0.6, 1.0) # Light blue
const COLOR_DRY := Color(0.6, 0.4, 0.0) # Warm brown
const COLOR_AUTOSHADER := Color(0.36, 0.2, 0.09) # Chocolate
const COLOR_HOLES := Color(0.1, 0.1, 0.1) # Near-black
const COLOR_NAVIGATION := Color(0.5, 0.2, 0.5) # Purple
const COLOR_INSTANCE := Color(0.863, 0.08, 0.235) # Crimson
const COLOR_UNINSTANCE := Color(0.2, 0.9, 0.6) # Cyan-green
const COLOR_PICK := Color.WHITE

const OP_NONE: int = 0x0
const OP_POSITIVE_ONLY: int = 0x01
const OP_NEGATIVE_ONLY: int = 0x02
# Bore depth is this multiple of the size slider. 33% of a 20 m opening
# reaches about 26 m into the face. The cut is always at least as deep as
# its radius, so the face opens fully.
const TUNNEL_STRENGTH_SCALE: float = 4.0

@onready var region_texture := ImageTexture.new() :
	set(value):
		var image: Image = Image.create_empty(1, 1, false, Image.FORMAT_R8)
		image.fill(Color.WHITE)
		value.create_from_image(image)
		region_texture = value


var plugin: EditorPlugin # Actually Terrain3DEditorPlugin, but Godot still has CRC errors
var toolbar: TerrainToolbar
var tool_settings: TerrainToolSettings
var terrain_menu: TerrainMenu
var live_info_panel: Terrain3DLiveInfoPanel
var setting_has_changed: bool = false
var visible: bool = false
var picking: int = Terrain3DEditor.TOOL_MAX
var picking_callback: Callable
var brush_data: Dictionary
var operation_builder: OperationBuilder
var active_tool: Terrain3DEditor.Tool = Terrain3DEditor.TOOL_MAX
var _selected_tool: Terrain3DEditor.Tool = Terrain3DEditor.TOOL_MAX
var active_operation: Terrain3DEditor.Operation = Terrain3DEditor.OP_MAX
var _selected_operation: Terrain3DEditor.Operation = Terrain3DEditor.OP_MAX
var _showing_tunnel_shape := ""
var _tunnel_brushes: Dictionary = {}
var inverted_input: bool = false

# 3 Editor decals: 0 = cursor, 1 = slope point1, 2 = slope point2
var mat_rid: RID
var editor_brush_texture_rid: RID = RID()
var editor_decal_position: Array[Vector2] = [Vector2(), Vector2(), Vector2()]
var editor_decal_rotation: Array[float] = [0., 0., 0.]
var editor_decal_size: Array[float] = [0., 0., 0.]
var editor_decal_color: Array[Color] = [Color(), Color(), Color()]
var editor_decal_visible: Array[bool] = [false, false, false]
var editor_decal_part: Array[bool] = [true, true] # Decal[0] cursor components: brush, reticle
var editor_decal_timer: Timer
var editor_decal_fade: float :
	set(value):
		editor_decal_fade = value
		if editor_decal_color.size() > 0:
			editor_decal_color[0].a = value
			if is_shader_valid():
				RenderingServer.material_set_param(mat_rid, "_editor_decal_color", editor_decal_color)
				if value < 0.001:
					var r_map: PackedInt32Array = plugin.terrain.data.get_region_map()
					RenderingServer.material_set_param(mat_rid, "_region_map", r_map)


func _enter_tree() -> void:
	if plugin.debug:
		print("Terrain3DUI: _enter_tree()")

	toolbar = TerrainToolbar.new()
	toolbar.plugin = plugin
	toolbar.hide()
	toolbar.tool_changed.connect(_on_tool_changed)
	
	tool_settings = TerrainToolSettings.new()
	tool_settings.setting_changed.connect(_on_setting_changed)
	tool_settings.picking.connect(_on_picking)
	tool_settings.plugin = plugin
	tool_settings.hide()

	terrain_menu = TerrainMenu.new()
	terrain_menu.plugin = plugin
	terrain_menu.hide()

	plugin.add_control_to_container(EditorPlugin.CONTAINER_SPATIAL_EDITOR_SIDE_LEFT, toolbar)
	plugin.add_control_to_container(EditorPlugin.CONTAINER_SPATIAL_EDITOR_BOTTOM, tool_settings)
	plugin.add_control_to_container(EditorPlugin.CONTAINER_SPATIAL_EDITOR_MENU, terrain_menu)

	_on_tool_changed(Terrain3DEditor.REGION, Terrain3DEditor.ADD)
	
	editor_decal_timer = Timer.new()
	editor_decal_timer.wait_time = .5
	editor_decal_timer.one_shot = true
	editor_decal_timer.timeout.connect(func():
		get_tree().create_tween().tween_property(self, "editor_decal_fade", 0.0, 0.15))
	add_child(editor_decal_timer)
	setup_live_info_panel()


func _exit_tree() -> void:
	if plugin.debug:
		print("Terrain3DUI: _exit_tree()")
	plugin.remove_control_from_container(EditorPlugin.CONTAINER_SPATIAL_EDITOR_SIDE_LEFT, toolbar)
	plugin.remove_control_from_container(EditorPlugin.CONTAINER_SPATIAL_EDITOR_BOTTOM, tool_settings)
	toolbar.queue_free()
	tool_settings.queue_free()
	terrain_menu.queue_free()
	editor_decal_timer.queue_free()
	live_info_panel.queue_free()


func set_visible(p_visible: bool, p_menu_only: bool = false) -> void:
	if plugin.debug:
		print("Terrain3DUI: set_visible(%s, %s)" % [ p_visible, p_menu_only ])

	terrain_menu.set_visible(p_visible)

	if p_menu_only:
		toolbar.set_visible(false)
		tool_settings.set_visible(false)
	else:
		visible = p_visible
		toolbar.set_visible(p_visible)
		tool_settings.set_visible(p_visible)
		live_info_panel.set_visible(p_visible)

	if plugin.editor and plugin.terrain and p_visible:
			await get_tree().process_frame # Won't work, otherwise
			if plugin.debug:
				print("Terrain3DUI: set_visible: calling _on_tool_changed()")
			_on_tool_changed(_selected_tool, _selected_operation)
			if _selected_tool in [ Terrain3DEditor.REGION, Terrain3DEditor.NAVIGATION ]:
				plugin.terrain.material.update(Terrain3DMaterial.FULL_REBUILD)

	
func set_menu_visibility(p_list: Control, p_visible: bool) -> void:
	if p_list:
		p_list.get_parent().get_parent().visible = p_visible
	

func _tunnel_shape() -> String:
	if toolbar == null:
		return ""
	for button in toolbar.add_tool_group.get_buttons():
		if button.button_pressed and bool(button.get_meta("Tunnel", false)):
			return str(button.get_meta("TunnelShape", "circle"))
	return ""


func _tunnel_selected() -> bool:
	return _tunnel_shape() != ""


# Width of the opening. The size slider is the full diameter or side.
func tunnel_half_size() -> float:
	var size: float = 20.0
	if tool_settings:
		size = float(tool_settings.get_setting("size"))
	return maxf(size, 0.1) * 0.5


# Meters the mesh moves on one stroke, before the rim falloff.
# Same scale Raise uses, times four, so the indent stays a dent in the mesh.
func tunnel_indent_meters() -> float:
	var strength: float = 33.0
	if tool_settings:
		strength = float(tool_settings.get_setting("strength"))
	return maxf(strength, 0.0) / 100.0 * TUNNEL_STRENGTH_SCALE


# Falloff across the face shape. 1 at the center, 0 outside the rim.
# up_m points toward the top of the view.
func tunnel_indent_alpha(shape: String, right_m: float, up_m: float, half: float) -> float:
	if half <= 0.0:
		return 0.0
	var u: float = right_m / half
	var v: float = -up_m / half
	return _tunnel_alpha(shape, u, v, Vector2(0.0, -1.0), Vector2(-1.0, 1.0), Vector2(1.0, 1.0))


# All three cutters use the size slider for every axis. The box stays a cube
# and the triangle stays a tetrahedron.
func tunnel_length(half: float) -> float:
	return maxf(half, 0.1) * 2.0


# Strength slider turned into meters.
func tunnel_bore(half: float) -> float:
	var strength: float = 33.0
	if tool_settings:
		strength = float(tool_settings.get_setting("strength"))
	var scaled: float = (half * 2.0) * (strength / 100.0) * TUNNEL_STRENGTH_SCALE
	return maxf(half, scaled)


# Search radius on the face. The triangle apex sits past the circle radius.
func tunnel_reach(shape: String, half: float) -> float:
	if shape == "triangle":
		return half * 2.0 * sqrt(3.0) / 3.0
	return half


# Hard shape on the face. right_m and up_m are meters from the center.
# The triangle is equilateral and points toward the top of the view.
func tunnel_contains(shape: String, right_m: float, up_m: float, half: float) -> bool:
	if half <= 0.0:
		return false
	if shape == "square":
		return maxf(absf(right_m), absf(up_m)) <= half
	if shape == "triangle":
		var side: float = half * 2.0
		var height: float = side * sqrt(3.0) * 0.5
		var apex_y: float = height * (2.0 / 3.0)
		var base_y: float = -height / 3.0
		var weights: Vector3 = _triangle_weights(Vector2(right_m, up_m), Vector2(0.0, apex_y), Vector2(-half, base_y), Vector2(half, base_y))
		return weights.x >= 0.0 and weights.y >= 0.0 and weights.z >= 0.0
	return Vector2(right_m, up_m).length() <= half


# The fill button closes the cut. Ctrl on the cut button does the same.
# Ctrl on the fill button opens it again.
func tunnel_filling(inverted: bool) -> bool:
	var closing: bool = _selected_operation == Terrain3DEditor.SUBTRACT
	if inverted:
		return not closing
	return closing


# Circle, square, and triangle tunnels share the size slider. The mask
# replaces the gallery brush while one of those tools is selected.
func apply_tunnel_brush() -> void:
	var shape := _tunnel_shape()
	if shape == "":
		return
	brush_data["brush"] = _tunnel_mask(shape)


# The shape mask is the stamp. Strength stays on the same scale Raise uses.
func prepare_tunnel_brush() -> void:
	apply_tunnel_brush()
	var slider_strength: float = 33.0
	if tool_settings:
		slider_strength = float(tool_settings.get_setting("strength"))
	brush_data["strength"] = slider_strength
	brush_data["align_to_view"] = false
	brush_data["brush_spin_speed"] = 0.0
	brush_data["gamma"] = 1.0


func _tunnel_mask(shape: String) -> Array:
	if _tunnel_brushes.has(shape):
		return _tunnel_brushes[shape]
	var size := 256
	var img := Image.create_empty(size, size, false, Image.FORMAT_RF)
	img.fill(Color(0, 0, 0, 1))
	var span := float(size - 1)
	var apex := Vector2(0.0, -1.0)
	var base_left := Vector2(-1.0, 1.0)
	var base_right := Vector2(1.0, 1.0)
	for y in size:
		for x in size:
			var u := (float(x) / span) * 2.0 - 1.0
			var v := (float(y) / span) * 2.0 - 1.0
			var alpha := _tunnel_alpha(shape, u, v, apex, base_left, base_right)
			if alpha > 0.0:
				img.set_pixel(x, y, Color(alpha, 0, 0, 1))
	img.resize(1024, 1024, Image.INTERPOLATE_CUBIC)
	var tex := ImageTexture.create_from_image(img)
	var pair: Array = [img, tex]
	_tunnel_brushes[shape] = pair
	return pair


# The center stays at full depth. The rim slopes to nothing, so the terrain
# mesh forms a channel the way Raise forms a mound.
func _tunnel_alpha(shape: String, u: float, v: float, apex: Vector2, base_left: Vector2, base_right: Vector2) -> float:
	var rim := 0.22
	if shape == "square":
		return _rim_falloff(maxf(absf(u), absf(v)), rim)
	if shape == "triangle":
		var weights := _triangle_weights(Vector2(u, v), apex, base_left, base_right)
		if weights.x < 0.0 or weights.y < 0.0 or weights.z < 0.0:
			return 0.0
		return clampf(minf(weights.x, minf(weights.y, weights.z)) / 0.14, 0.0, 1.0)
	return _rim_falloff(Vector2(u, v).length(), rim)


func _rim_falloff(edge: float, rim: float) -> float:
	if edge >= 1.0:
		return 0.0
	var inner := 1.0 - rim
	if edge <= inner:
		return 1.0
	var t := clampf((edge - inner) / rim, 0.0, 1.0)
	var smooth := t * t * (3.0 - 2.0 * t)
	return 1.0 - smooth


func _triangle_weights(point: Vector2, a: Vector2, b: Vector2, c: Vector2) -> Vector3:
	var edge_ab := b - a
	var edge_ac := c - a
	var from_a := point - a
	var dot_ab_ab := edge_ab.dot(edge_ab)
	var dot_ab_ac := edge_ab.dot(edge_ac)
	var dot_ab_pa := edge_ab.dot(from_a)
	var dot_ac_ac := edge_ac.dot(edge_ac)
	var dot_ac_pa := edge_ac.dot(from_a)
	var denom := dot_ab_ab * dot_ac_ac - dot_ab_ac * dot_ab_ac
	if is_zero_approx(denom):
		return Vector3(-1.0, -1.0, -1.0)
	var along_ab := (dot_ac_ac * dot_ab_pa - dot_ab_ac * dot_ac_pa) / denom
	var along_ac := (dot_ab_ab * dot_ac_pa - dot_ab_ac * dot_ab_pa) / denom
	return Vector3(1.0 - along_ab - along_ac, along_ab, along_ac)


func _on_tool_changed(p_tool: Terrain3DEditor.Tool, p_operation: Terrain3DEditor.Operation) -> void:
	if plugin.debug:
		print("Terrain3DUI: _on_tool_changed: ", p_tool, ", ", p_operation)
	var tunnel_shape := _tunnel_shape()
	if active_tool == p_tool and active_operation == p_operation and tunnel_shape == _showing_tunnel_shape:
		return
	_showing_tunnel_shape = tunnel_shape
	_selected_tool = p_tool
	_selected_operation = p_operation
	clear_picking()
	set_menu_visibility(tool_settings.advanced_list, true)
	set_menu_visibility(tool_settings.scale_list, false)
	set_menu_visibility(tool_settings.rotation_list, false)
	set_menu_visibility(tool_settings.height_list, false)
	set_menu_visibility(tool_settings.color_list, false)
	set_menu_visibility(tool_settings.collision_list, false)

	# Select which settings to show. Options in tool_settings.gd:_ready
	var to_show: PackedStringArray = []
	
	match _selected_tool:
		Terrain3DEditor.REGION:
			to_show.push_back("instructions")
			to_show.push_back("invert")
			set_menu_visibility(tool_settings.advanced_list, false)

		Terrain3DEditor.SCULPT:
			to_show.push_back("brush")
			to_show.push_back("size")
			to_show.push_back("strength")
			if _selected_operation in [Terrain3DEditor.ADD, Terrain3DEditor.SUBTRACT]:
					to_show.push_back("invert")
			elif _selected_operation == Terrain3DEditor.GRADIENT:
				to_show.push_back("gradient_points")
				to_show.push_back("drawable")

		Terrain3DEditor.HEIGHT:
			to_show.push_back("brush")
			to_show.push_back("size")
			to_show.push_back("strength")
			to_show.push_back("height")
			to_show.push_back("height_picker")
			to_show.push_back("invert")

		Terrain3DEditor.TEXTURE:
			to_show.push_back("brush")
			to_show.push_back("size")
			to_show.push_back("enable_texture")
			to_show.push_back("texture_picker")
			if _selected_operation == Terrain3DEditor.ADD:
				to_show.push_back("strength")
				to_show.push_back("invert")
			to_show.push_back("slope")
			to_show.push_back("enable_angle")
			to_show.push_back("angle")
			to_show.push_back("angle_picker")
			to_show.push_back("dynamic_angle")
			to_show.push_back("enable_scale")
			to_show.push_back("scale")
			to_show.push_back("scale_picker")

		Terrain3DEditor.COLOR:
			to_show.push_back("brush")
			to_show.push_back("size")
			to_show.push_back("strength")
			to_show.push_back("color")
			to_show.push_back("color_picker")
			to_show.push_back("slope")
			to_show.push_back("texture_filter")
			to_show.push_back("margin")
			to_show.push_back("invert")

		Terrain3DEditor.ROUGHNESS:
			to_show.push_back("brush")
			to_show.push_back("size")
			to_show.push_back("strength")
			to_show.push_back("roughness")
			to_show.push_back("roughness_picker")
			to_show.push_back("slope")
			to_show.push_back("texture_filter")
			to_show.push_back("margin")
			to_show.push_back("invert")

		Terrain3DEditor.AUTOSHADER, Terrain3DEditor.HOLES, Terrain3DEditor.NAVIGATION:
			if not (_selected_tool == Terrain3DEditor.HOLES and _tunnel_selected()):
				to_show.push_back("brush")
			to_show.push_back("size")
			to_show.push_back("invert")
			if _selected_tool == Terrain3DEditor.HOLES and _tunnel_selected():
				to_show.push_back("strength")
				to_show.push_back("carve_rotate")

		Terrain3DEditor.INSTANCER:
			to_show.push_back("size")
			to_show.push_back("strength")
			to_show.push_back("slope")
			to_show.push_back("mesh_picker")
			set_menu_visibility(tool_settings.height_list, true)
			to_show.push_back("height_offset")
			to_show.push_back("random_height")
			set_menu_visibility(tool_settings.scale_list, true)
			to_show.push_back("fixed_scale")
			to_show.push_back("random_scale")
			set_menu_visibility(tool_settings.rotation_list, true)
			to_show.push_back("fixed_spin")
			to_show.push_back("random_spin")
			to_show.push_back("fixed_tilt")
			to_show.push_back("random_tilt")
			to_show.push_back("align_to_normal")
			set_menu_visibility(tool_settings.color_list, true)
			to_show.push_back("vertex_color")
			to_show.push_back("random_darken")
			to_show.push_back("random_hue")
			set_menu_visibility(tool_settings.collision_list, true)
			to_show.push_back("on_collision")
			to_show.push_back("raycast_height")
			to_show.push_back("invert")

		_:
			pass

	# Advanced menu settings
	to_show.push_back("auto_regions")
	to_show.push_back("align_to_view")
	to_show.push_back("show_brush_texture")
	to_show.push_back("gamma")
	to_show.push_back("brush_spin_speed")
	tool_settings.show_settings(to_show)

	if plugin.debug:
		print("Terrain3DUI: _on_tool_changed: calling _on_setting_changed()")
	_on_setting_changed()


func _on_setting_changed(p_setting: Variant = null) -> void:
	if plugin.debug:
		print("Terrain3DUI: _on_setting_changed: ", p_setting if p_setting else "update all")
	if not plugin.asset_dock: # Skip function if not _ready()
		return
	brush_data = tool_settings.get_settings()
	brush_data["mesh_asset_ids"] = plugin.asset_dock.mesh_list.selected_list
	brush_data["texture_asset_ids"] =  plugin.asset_dock.texture_list.selected_list
	apply_tunnel_brush()
	if _tunnel_selected() and plugin.has_method("_tunnel_apply_rotate"):
		plugin._tunnel_apply_rotate()
		
	if plugin.debug:
		print("Terrain3DUI: _on_setting_changed: selected mesh resource IDs: ", brush_data["mesh_asset_ids"])
		print("Terrain3DUI: _on_setting_changed: selected texture resource IDs: ", brush_data["texture_asset_ids"])
	if plugin.editor:
		plugin.editor.set_brush_data(brush_data)
	inverted_input = brush_data.get("invert", false)
	if p_setting is CheckBox and p_setting.name == &"Invert":
		plugin._read_input() # Revalidate keyboard input for modifier_ctrl
	set_active_operation()
	update_decal()


# Change tool/operation based on modifiers. Called from:
# * editor_plugin.gd:_read_input() - when a modifier key is pressed
# * _on_tool_changed() via:
# * _on_setting_changed() eg. Touchscreen Invert
func set_active_operation() -> void:
	var inverted: bool = plugin.modifier_ctrl || inverted_input

	# Toggle toolbar buttons
	toolbar.show_add_buttons(not inverted)
	
	# If Shift, Smoothness
	if plugin.modifier_shift and not inverted:
		match _selected_tool:
			Terrain3DEditor.SCULPT, Terrain3DEditor.HEIGHT, Terrain3DEditor.HOLES, \
			Terrain3DEditor.INSTANCER:
				active_tool = Terrain3DEditor.SCULPT
				active_operation = Terrain3DEditor.AVERAGE
			Terrain3DEditor.TEXTURE:
				active_tool = Terrain3DEditor.TEXTURE
				active_operation = Terrain3DEditor.AVERAGE
			Terrain3DEditor.COLOR:
				active_tool = Terrain3DEditor.COLOR
				active_operation = Terrain3DEditor.AVERAGE
			Terrain3DEditor.ROUGHNESS:
				active_tool = Terrain3DEditor.ROUGHNESS
				active_operation = Terrain3DEditor.AVERAGE
	
	# Else if Ctrl/Invert checked, opposite
	elif _selected_operation == Terrain3DEditor.ADD and inverted:
		active_tool = _selected_tool
		active_operation = Terrain3DEditor.SUBTRACT
	elif _selected_operation == Terrain3DEditor.SUBTRACT and not inverted:
		active_tool = _selected_tool
		active_operation = Terrain3DEditor.ADD

	# Else use default and set
	else:
		active_tool = _selected_tool
		active_operation = _selected_operation

	# Initiate Multipoint operation
	operation_builder = null
	if active_operation == Terrain3DEditor.GRADIENT:
		operation_builder = GradientOperationBuilder.new()
		operation_builder.tool_settings = tool_settings

	# Carve stamps the shape into the heightmap. The button lowers. Ctrl raises it back.
	if _tunnel_selected():
		active_tool = Terrain3DEditor.SCULPT
		if active_operation == Terrain3DEditor.ADD:
			active_operation = Terrain3DEditor.SUBTRACT
		elif active_operation == Terrain3DEditor.SUBTRACT:
			active_operation = Terrain3DEditor.ADD

	if plugin.editor:
		plugin.editor.set_tool(active_tool)
		plugin.editor.set_operation(active_operation)
		# set_tool drops the brush. Put the shape mask back on Raise's strength scale.
		if _tunnel_selected():
			prepare_tunnel_brush()
			plugin.editor.set_brush_data(brush_data)


func update_decal() -> void:
	if not plugin.terrain or not plugin.viewport or brush_data.size() <= 3:
		return
	
	# If not a state that should show the decal, hide everything and return
	mat_rid = plugin.terrain.material.get_material_rid() # Used in hide_decal() and below
	if not visible or \
		plugin._input_mode == -1 or \
		# After moving camera, wait for mouse cursor to update before revealing
		# See https://github.com/godotengine/godot/issues/70098
		Time.get_ticks_msec() - plugin.rmb_release_time <= 100:
			hide_decal()
			return
	
	# Only show decal if in viewport or toolbars
	var main: Control = plugin.get_editor_viewport_container()
	if not main:
		return
	var main_rect := Rect2(main.position, main.size)
	main_rect.size.y += tool_settings.size.y
	if not ( main_rect.has_point(plugin.viewport.get_mouse_position()) && plugin.mouse_in_main ):
		return
	
	reset_decal_arrays()
	editor_decal_position[0] = Vector2(plugin.mouse_global_position.x, plugin.mouse_global_position.z)
	editor_decal_visible = [true, false, false] # Show cursor by default
	editor_decal_part = [true, true] # Show brush and reticle by default
	editor_decal_timer.start()
	
	## Region Operations
	var r_map: PackedInt32Array = plugin.terrain.data.get_region_map()
	if plugin.editor.get_tool() == Terrain3DEditor.REGION:
		var r_size: float = float(plugin.terrain.get_region_size()) * plugin.terrain.get_vertex_spacing()
		var map_size: int = plugin.terrain.data.REGION_MAP_SIZE
		var half_r_size: float = r_size * 0.5
		var pos: Vector2 = (Vector2(plugin.mouse_global_position.x, plugin.mouse_global_position.z) +
			Vector2(half_r_size, half_r_size)).snappedf(r_size) - Vector2(half_r_size, half_r_size)
		editor_brush_texture_rid = region_texture.get_rid()
		editor_decal_position[0] = pos
		editor_decal_size[0] = r_size
		editor_decal_rotation[0] = 0.0
		editor_decal_part[1] = false # Disable reticle
		
		var loc: Vector2i = plugin.terrain.data.get_region_location(plugin.mouse_global_position)
		loc += Vector2i(map_size / 2, map_size / 2)
		if !(loc.x < 0 or loc.x > map_size - 1 or loc.y < 0 or loc.y > map_size - 1):
			var index: int = clampi(loc.y * map_size + loc.x, 0, map_size * map_size - 1)
			if plugin.terrain.material.get_world_background() == Terrain3DMaterial.WorldBackground.NONE:
				if r_map[index] == 0 and active_operation == Terrain3DEditor.ADD:
					r_map[index] = -index - 1

			match active_operation:
				Terrain3DEditor.ADD:
					if r_map[index] <= 0:
						editor_decal_color[0] = Color.WHITE
						editor_decal_color[0].a = 0.25
					else:
						hide_decal()
				
				Terrain3DEditor.SUBTRACT:
					if r_map[index] > 0:
						editor_decal_color[0] = Color.WHITE * .15
						editor_decal_color[0].a = 0.75
					else:
						hide_decal()
		else:
			hide_decal()

	## Picking
	elif picking != Terrain3DEditor.TOOL_MAX:
		editor_decal_part[0] = false # Hide brush
		editor_decal_size[0] = plugin.terrain.get_vertex_spacing()
		editor_decal_color[0] = COLOR_PICK
		editor_decal_color[0].a = 1.0

	## Brushing Operations
	else:
		editor_brush_texture_rid = brush_data["brush"][1].get_rid()
		editor_decal_size[0] = maxf(brush_data["size"], .5)
		if _tunnel_selected():
			editor_decal_rotation[0] = float(plugin._tunnel_yaw)
		elif brush_data["align_to_view"]:
			var cam: Camera3D = plugin.terrain.get_camera();
			if (cam):
				editor_decal_rotation[0] = cam.rotation.y
			else:
				editor_decal_rotation[0] = 0.
		match plugin.editor.get_tool():
			Terrain3DEditor.SCULPT:
				match active_operation:
					Terrain3DEditor.ADD:
						if plugin.modifier_alt:
							editor_decal_color[0] = COLOR_LIFT
							editor_decal_color[0].a = clamp(brush_data["strength"], .2, .5)
						else:
							editor_decal_color[0] = COLOR_RAISE
							editor_decal_color[0].a = clamp(brush_data["strength"], .25, .5)
					Terrain3DEditor.SUBTRACT:
						if plugin.modifier_alt:
							editor_decal_color[0] = COLOR_FLATTEN
							editor_decal_color[0].a = clamp(brush_data["strength"], .25, .5) + .1
						else:
							editor_decal_color[0] = COLOR_LOWER
							editor_decal_color[0].a = clamp(brush_data["strength"], .2, .5) + .25
					Terrain3DEditor.AVERAGE:
						editor_decal_color[0] = COLOR_SMOOTH
						editor_decal_color[0].a = clamp(brush_data["strength"], .2, .5) + .25
					Terrain3DEditor.GRADIENT:
						editor_decal_color[0] = COLOR_SLOPE
						editor_decal_color[0].a = clamp(brush_data["strength"], .2, .4)
			Terrain3DEditor.HEIGHT:
				editor_decal_color[0] = COLOR_HEIGHT
				editor_decal_color[0].a = clamp(brush_data["strength"], .2, .5) + .25
			Terrain3DEditor.TEXTURE:
				if plugin._input_mode == 1:
					editor_decal_part[0] = false # Hide brush
				if plugin.modifier_shift:
					editor_decal_color[0] = COLOR_AVERAGE
					editor_decal_color[0].a = clamp(brush_data["strength"], .2, .5) + .25
				else:
					match active_operation:
						Terrain3DEditor.REPLACE:
							editor_decal_color[0] = COLOR_PAINT
							editor_decal_color[0].a = .6
						Terrain3DEditor.SUBTRACT:
							editor_decal_color[0] = COLOR_UNSPRAY
							editor_decal_color[0].a = clamp(brush_data["strength"], .2, .5) + .1
						Terrain3DEditor.ADD:
							editor_decal_color[0] = COLOR_SPRAY
							editor_decal_color[0].a = clamp(brush_data["strength"], .15, .4)
			Terrain3DEditor.COLOR:
				if plugin.modifier_shift:
					editor_decal_color[0] = COLOR_AVERAGE
					editor_decal_color[0].a = clamp(brush_data["strength"], .2, .5) + .25
				elif plugin.modifier_ctrl:
					editor_decal_color[0] = Color.WHITE
					editor_decal_color[0].a = clamp(brush_data["strength"], .2, .5)
				else:
					editor_decal_color[0] = brush_data["color"].srgb_to_linear()
					editor_decal_color[0].a *= clamp(brush_data["strength"], .3, .5)
			Terrain3DEditor.ROUGHNESS:
				if plugin._input_mode == 1:
					editor_decal_part[0] = false # Hide brush
				if plugin.modifier_shift:
					editor_decal_color[0] = COLOR_AVERAGE
					editor_decal_color[0].a = clamp(brush_data["strength"], .2, .5) + .25
				elif plugin.modifier_ctrl:
					editor_decal_color[0] = COLOR_DRY
					editor_decal_color[0].a = clamp(brush_data["strength"], .2, .5) + .1
				else:
					editor_decal_color[0] = COLOR_WET
					editor_decal_color[0].a = clamp(brush_data["strength"], .2, .5) + .1
			Terrain3DEditor.AUTOSHADER:
				editor_decal_color[0] = COLOR_AUTOSHADER
				editor_decal_color[0].a = .6
			Terrain3DEditor.HOLES:
				editor_decal_color[0] = COLOR_HOLES
				editor_decal_color[0].a = .75
			Terrain3DEditor.NAVIGATION:
				editor_decal_color[0] = COLOR_NAVIGATION
				editor_decal_color[0].a = .80
			Terrain3DEditor.INSTANCER:
				editor_decal_part[0] = false # Hide brush
				if plugin.modifier_ctrl:
					editor_decal_color[0] = COLOR_UNINSTANCE
					editor_decal_color[0].a = .75
				else:
					editor_decal_color[0] = COLOR_INSTANCE
					editor_decal_color[0].a = .75
	
	if plugin.editor.get_tool() != Terrain3DEditor.REGION and not brush_data["show_brush_texture"]:
		editor_decal_part[0] = false # Hide brush
	
	if active_operation == Terrain3DEditor.GRADIENT:
		var point1: Vector3 = brush_data["gradient_points"][0]
		if point1 != Vector3.ZERO:
			editor_decal_color[1] = COLOR_SLOPE
			editor_decal_size[1] = 0.25
			editor_decal_visible[1] = true
			editor_decal_position[1] = Vector2(point1.x, point1.z)
		var point2: Vector3 = brush_data["gradient_points"][1]
		if point2 != Vector3.ZERO:
			editor_decal_color[2] = COLOR_SLOPE
			editor_decal_size[2] = 0.25
			editor_decal_visible[2] = true
			editor_decal_position[2] = Vector2(point2.x, point2.z)
	
	if RenderingServer.get_current_rendering_method().contains("gl_compatibility"):
		for i in editor_decal_color.size():
			editor_decal_color[i].a = maxf(0.1, editor_decal_color[i].a - .25)
	
	editor_decal_fade = editor_decal_color[0].a
	# Update Shader params
	if is_shader_valid():
		RenderingServer.material_set_param(mat_rid, "_editor_brush_texture", editor_brush_texture_rid)
		RenderingServer.material_set_param(mat_rid, "_editor_decal_position", editor_decal_position)
		RenderingServer.material_set_param(mat_rid, "_editor_decal_rotation", editor_decal_rotation)
		RenderingServer.material_set_param(mat_rid, "_editor_decal_size", editor_decal_size)
		RenderingServer.material_set_param(mat_rid, "_editor_decal_color", editor_decal_color)
		RenderingServer.material_set_param(mat_rid, "_editor_decal_visible", editor_decal_visible)
		RenderingServer.material_set_param(mat_rid, "_editor_decal_part", editor_decal_part)
		RenderingServer.material_set_param(mat_rid, "_region_map", r_map)


func is_shader_valid() -> bool:
	# As long as the compiled shader contains at least 1 uniform, we can use it to check
	# if the shader compilation has failed, as this will then return an empty dictionary.
	if not plugin.terrain:
		return false
	var params = RenderingServer.get_shader_parameter_list(plugin.terrain.material.get_shader_rid())
	if params.is_empty():
		return false
	else:
		return true


func hide_decal() -> void:
	editor_decal_visible = [false, false, false]
	if is_shader_valid():
		var r_map: PackedInt32Array = plugin.terrain.data.get_region_map()
		RenderingServer.material_set_param(mat_rid, "_editor_decal_visible", editor_decal_visible)
		RenderingServer.material_set_param(mat_rid, "_region_map", r_map)


# These array sizes are reset to 0 when closing scenes for some unknown reason, so check and reset
func reset_decal_arrays() -> void:
	if editor_decal_color.size() < 3:
		editor_brush_texture_rid = RID()
		editor_decal_position = [Vector2(), Vector2(), Vector2()]
		editor_decal_rotation = [0., 0., 0.]
		editor_decal_size = [0., 0., 0.]
		editor_decal_color = [Color(), Color(), Color()]
		editor_decal_visible = [false, false, false]
		editor_decal_part = [true, true]


func set_decal_rotation(p_rot: float) -> void:
	editor_decal_rotation[0] = p_rot
	if is_shader_valid():
		RenderingServer.material_set_param(mat_rid, "_editor_decal_rotation", editor_decal_rotation)


func _on_picking(p_type: Terrain3DEditor.Tool, p_callback: Callable) -> void:
	picking = p_type
	picking_callback = p_callback
	if picking == Terrain3DEditor.Tool.INSTANCER:
		if not get_tree().process_frame.is_connected(_update_picker_highlight):
			get_tree().process_frame.connect(_update_picker_highlight)
	else:
		if get_tree().process_frame.is_connected(_update_picker_highlight):
			get_tree().process_frame.disconnect(_update_picker_highlight)

		
func _update_picker_highlight() -> void:
	var mesh_asset_id: int = -1
	if plugin.terrain.data.has_regionp(plugin.mouse_global_position):
		mesh_asset_id = plugin.terrain.instancer.get_closest_mesh_id(plugin.mouse_global_position)
	for i: int in plugin.terrain.assets.get_mesh_count():
		var ma: Terrain3DMeshAsset = plugin.terrain.assets.get_mesh_asset(i)
		if ma:
			ma.set_highlighted(i == mesh_asset_id)
		

func clear_picking() -> void:
	picking = Terrain3DEditor.TOOL_MAX
	if get_tree().process_frame.is_connected(_update_picker_highlight):
		get_tree().process_frame.disconnect(_update_picker_highlight)
		for i: int in range(0,  plugin.terrain.assets.get_mesh_count()):
			var ma: Terrain3DMeshAsset = plugin.terrain.assets.get_mesh_asset(i)
			if ma:
				ma.set_highlighted(false)
		plugin.asset_dock.update_dock()


func is_picking() -> bool:
	if picking != Terrain3DEditor.TOOL_MAX:
		return true
	
	if operation_builder and operation_builder.is_picking():
		return true
	
	return false


func pick(p_global_position: Vector3) -> void:
	if picking != Terrain3DEditor.TOOL_MAX:
		var color: Color
		match picking:
			Terrain3DEditor.HEIGHT, Terrain3DEditor.SCULPT:
				color = Color(plugin.terrain.data.get_height(p_global_position), 0., 0., 1.)
			Terrain3DEditor.ROUGHNESS:
				color = plugin.terrain.data.get_pixel(Terrain3DRegion.TYPE_COLOR, p_global_position)
			Terrain3DEditor.COLOR:
				color = plugin.terrain.data.get_color(p_global_position)
			Terrain3DEditor.ANGLE:
				color = Color(plugin.terrain.data.get_control_angle(p_global_position), 0., 0., 1.)
			Terrain3DEditor.SCALE:
				color = Color(plugin.terrain.data.get_control_scale(p_global_position), 0., 0., 1.)
			Terrain3DEditor.INSTANCER:
				var mesh_asset_id: int = plugin.terrain.instancer.get_closest_mesh_id(p_global_position)
				color = Color(mesh_asset_id, 0., 0., 1.)
			Terrain3DEditor.TEXTURE:
				var texture_blend_data: Vector3 = plugin.terrain.data.get_texture_id(p_global_position)
				if not texture_blend_data.is_finite():
					return
				if texture_blend_data.z < 0.65:
					color = Color(texture_blend_data.x, 0., 0., 1.)
				else:
					color = Color(texture_blend_data.y, 0., 0., 1.)
			_:
				push_error("Unsupported picking type: ", picking)
				return
		if picking_callback.is_valid():
			picking_callback.call(picking, color, p_global_position)
			picking_callback = Callable()
		clear_picking()
	
	elif operation_builder and operation_builder.is_picking():
		operation_builder.pick(p_global_position, plugin.terrain)


func set_button_editor_icon(p_button: Button, p_icon_name: String) -> void:
	p_button.icon = EditorInterface.get_base_control().get_theme_icon(p_icon_name, "EditorIcons")


func setup_live_info_panel() -> void:
	live_info_panel = load(LIVE_INFO_PANEL).instantiate()
	live_info_panel.plugin = plugin
	var viewport_container: Node = plugin.get_editor_viewport_container()
	if not viewport_container:
		push_error("Terrain3DUI: setup_live_info_panel(): Failed to get editor viewport container")
		return
	viewport_container.add_child(live_info_panel, true)
	live_info_panel.visible = false

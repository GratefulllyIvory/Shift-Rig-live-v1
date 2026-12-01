extends RefCounted

# Shared long-box and big-box controls. Hover grows from the center.

const GREEN: Texture2D = preload("res://ArtandUI/greenlongbox.png")
const RED: Texture2D = preload("res://ArtandUI/redlongbox.png")
const BLUE: Texture2D = preload("res://ArtandUI/bluelongbox.png")
const BIG: Texture2D = preload("res://ArtandUI/bigboxui.jpg")

const HOVER_SCALE := Vector2(1.15, 1.15)
const INK := Color(0.08, 0.07, 0.06)
const CREAM := Color(0.96, 0.95, 0.9)


static func cycle(index: int) -> Texture2D:
	var spot := posmod(index, 3)
	if spot == 0:
		return GREEN
	if spot == 1:
		return RED
	return BLUE


static func pair(index: int, red_first: bool) -> Texture2D:
	var red := posmod(index, 2) == 0
	if not red_first:
		red = not red
	if red:
		return RED
	return BLUE


static func long_style(texture: Texture2D) -> StyleBoxTexture:
	var box := StyleBoxTexture.new()
	box.texture = texture
	box.content_margin_left = 28.0
	box.content_margin_right = 22.0
	box.content_margin_top = 10.0
	box.content_margin_bottom = 10.0
	return box


static func big_style() -> StyleBoxTexture:
	var box := StyleBoxTexture.new()
	box.texture = BIG
	box.texture_margin_left = 36.0
	box.texture_margin_right = 36.0
	box.texture_margin_top = 36.0
	box.texture_margin_bottom = 36.0
	box.content_margin_left = 36.0
	box.content_margin_right = 36.0
	box.content_margin_top = 28.0
	box.content_margin_bottom = 28.0
	return box


static func dress_button(button: Button, texture: Texture2D, min_size: Vector2 = Vector2.ZERO, font_size: int = 22) -> void:
	if min_size != Vector2.ZERO:
		button.custom_minimum_size = min_size
	button.focus_mode = Control.FOCUS_NONE
	var box := long_style(texture)
	button.add_theme_stylebox_override("normal", box)
	button.add_theme_stylebox_override("hover", box)
	button.add_theme_stylebox_override("pressed", box)
	button.add_theme_stylebox_override("focus", box)
	button.add_theme_stylebox_override("disabled", box)
	button.add_theme_font_size_override("font_size", font_size)
	button.add_theme_color_override("font_color", INK)
	button.add_theme_color_override("font_hover_color", INK)
	button.add_theme_color_override("font_pressed_color", INK)
	button.add_theme_color_override("font_disabled_color", Color(0.15, 0.15, 0.15, 0.55))
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	if not button.resized.is_connected(_center_pivot):
		button.resized.connect(_center_pivot.bind(button))
	if not button.mouse_entered.is_connected(_grow):
		button.mouse_entered.connect(_grow.bind(button))
		button.mouse_exited.connect(_shrink.bind(button))
	_center_pivot(button)


static func dress_line(field: LineEdit, texture: Texture2D, plain: bool = false) -> void:
	var box := long_style(texture)
	field.add_theme_stylebox_override("normal", box)
	field.add_theme_stylebox_override("focus", box)
	field.add_theme_stylebox_override("read_only", box)
	field.custom_minimum_size = Vector2(560, 72)
	field.add_theme_font_size_override("font_size", 22)
	field.add_theme_color_override("font_color", INK)
	field.add_theme_color_override("font_placeholder_color", Color(0.12, 0.12, 0.12, 0.62))
	field.add_theme_color_override("caret_color", INK)
	field.alignment = HORIZONTAL_ALIGNMENT_CENTER
	if plain:
		var readable := _plain_font()
		if readable != null:
			field.add_theme_font_override("font", readable)
			field.add_theme_font_override("font_placeholder", readable)
			field.add_theme_font_size_override("font_placeholder_size", 22)


static func dress_option(picker: OptionButton, texture: Texture2D) -> void:
	var box := long_style(texture)
	picker.add_theme_stylebox_override("normal", box)
	picker.add_theme_stylebox_override("hover", box)
	picker.add_theme_stylebox_override("pressed", box)
	picker.add_theme_stylebox_override("focus", box)
	picker.custom_minimum_size = Vector2(560, 72)
	picker.add_theme_font_size_override("font_size", 20)
	picker.add_theme_color_override("font_color", INK)
	picker.add_theme_color_override("font_hover_color", INK)
	picker.add_theme_color_override("font_pressed_color", INK)


static func full_backdrop() -> TextureRect:
	var backdrop := TextureRect.new()
	backdrop.texture = BIG
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	backdrop.stretch_mode = TextureRect.STRETCH_SCALE
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	return backdrop


static func _plain_font() -> Font:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return null
	var match := tree.root.get_node_or_null("Match")
	if match == null or not match.has_method("plain_font"):
		return null
	return match.call("plain_font") as Font


static func _center_pivot(control: Control) -> void:
	control.pivot_offset = control.size * 0.5


static func _grow(control: Control) -> void:
	_center_pivot(control)
	control.scale = HOVER_SCALE


static func _shrink(control: Control) -> void:
	control.scale = Vector2.ONE

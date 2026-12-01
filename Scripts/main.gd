extends Node2D

const UiSkin = preload("res://Scripts/ui_skin.gd")

const START_POS := Vector2(933, 750)
const OPTIONS_POS := Vector2(915, 966)

var _layer: CanvasLayer
var _error: Label
var _selector: Sprite2D
var _login_pos := Vector2(960, 540)
var _rest := Vector2(960, 540)
var _hovering := false
var _point := 0.0
var _move: Tween
var _field_i := 0
var _capture := ""
var _key_buttons: Dictionary = {}
var _volume: HSlider
var _option_note: Label
var _recovery: Dictionary = {}


func _ready() -> void:
	Music.play_lobby()
	_selector = $Selector as Sprite2D
	_login_pos = _selector.position
	_rest = _login_pos
	_selector.z_index = 20
	var start_button := $Start as Button
	start_button.visible = false
	_cover($login, "login", _login_pos)
	_cover($Startarea, "start", START_POS)
	_cover($options, "options", OPTIONS_POS)
	if Account.present_accounts:
		Account.present_accounts = false
		_open_gate("menu")


func _process(delta: float) -> void:
	if _selector == null:
		return
	var wave := 0.0
	if _hovering:
		_point += delta * 5.0
		wave = sin(_point) * 30.0
	_selector.position = _rest + Vector2(wave, 0.0)


func _unhandled_input(event: InputEvent) -> void:
	if _capture == "":
		return
	if event is InputEventMouseButton:
		return
	if not (event is InputEventKey):
		return
	var key := event as InputEventKey
	if not key.pressed or key.echo:
		return
	if key.keycode == KEY_ESCAPE:
		_capture = ""
		_refresh_keys()
		get_viewport().set_input_as_handled()
		return
	if Controls.assign(_capture, key.keycode):
		_capture = ""
		if _option_note:
			_option_note.text = ""
		_refresh_keys()
	elif _option_note:
		_option_note.text = "That key is already used."
	get_viewport().set_input_as_handled()


func _cover(area: Area2D, which: String, rest: Vector2) -> void:
	var shape_node := area.get_child(0) as CollisionShape2D
	if shape_node == null or not (shape_node.shape is RectangleShape2D):
		return
	var rect := shape_node.shape as RectangleShape2D
	var hit := Control.new()
	hit.mouse_filter = Control.MOUSE_FILTER_STOP
	hit.position = shape_node.global_position - rect.size * 0.5
	hit.size = rect.size
	hit.mouse_entered.connect(_arm.bind(rest))
	hit.mouse_exited.connect(_release)
	hit.gui_input.connect(_on_hit.bind(which))
	add_child(hit)


func _arm(rest: Vector2) -> void:
	_hovering = true
	_point = 0.0
	_move_rest(rest)


func _release() -> void:
	_hovering = false


func _move_rest(target: Vector2) -> void:
	if _rest.distance_to(target) < 1.0:
		_rest = target
		return
	if _move != null and _move.is_valid():
		_move.kill()
	_move = create_tween()
	_move.tween_method(_set_rest, _rest, target, 0.18)


func _set_rest(value: Vector2) -> void:
	_rest = value


func _on_hit(event: InputEvent, which: String) -> void:
	if not (event is InputEventMouseButton):
		return
	var mouse := event as InputEventMouseButton
	if mouse.button_index != MOUSE_BUTTON_LEFT or not mouse.pressed:
		return
	if which == "login":
		_open_gate("login")
	elif which == "start":
		if Account.has_profile():
			_enter_client()
		else:
			_open_gate("menu")
	else:
		_open_options()


func _on_start_pressed() -> void:
	if Account.has_profile():
		_enter_client()
	else:
		_open_gate("menu")


func _open_gate(page: String) -> void:
	_hovering = false
	_close_gate()
	_capture = ""
	_field_i = 0
	_layer = CanvasLayer.new()
	_layer.layer = 20
	add_child(_layer)
	_layer.add_child(UiSkin.full_backdrop())

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(center)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	column.custom_minimum_size = Vector2(620, 0)
	center.add_child(column)

	var title := _title("Login")
	if page == "create":
		title.text = "Create Account"
	elif page == "reset":
		title.text = "Reset Password"
	elif page == "menu":
		title.text = "Start Your Engine"
	column.add_child(title)

	_error = Label.new()
	_error.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_error.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_error.custom_minimum_size = Vector2(560, 0)
	_error.add_theme_font_size_override("font_size", 18)
	_error.add_theme_color_override("font_color", Color(1.0, 0.35, 0.28))

	if page == "login":
		_build_login(column)
	elif page == "create":
		_build_create(column)
	elif page == "reset":
		_build_reset(column)
	else:
		_build_menu(column)
	column.add_child(_error)


func _build_menu(column: VBoxContainer) -> void:
	var blurb := Label.new()
	blurb.text = "Log in, create an account, or continue as a guest."
	blurb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	blurb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	blurb.add_theme_font_size_override("font_size", 20)
	blurb.add_theme_color_override("font_color", UiSkin.CREAM)
	column.add_child(blurb)
	_add_button(column, "Log In", UiSkin.BLUE, func() -> void: _open_gate("login"))
	_add_button(column, "Create Account", UiSkin.RED, func() -> void: _open_gate("create"))
	_add_button(column, "Continue as Guest", UiSkin.GREEN, _enter_as_guest)
	_add_button(column, "Back", UiSkin.BLUE, _close_gate)


func _build_login(column: VBoxContainer) -> void:
	if Account.has_profile():
		var who := Label.new()
		who.text = "Signed in as %s" % Account.display_name()
		who.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		who.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		who.add_theme_font_size_override("font_size", 20)
		who.add_theme_color_override("font_color", UiSkin.CREAM)
		column.add_child(who)
	var username := _field("Username", false, true)
	username.text = Account.last_user
	var password := _field("Password", true, true)
	column.add_child(username)
	column.add_child(password)
	_add_button(column, "Confirm", UiSkin.GREEN, func() -> void: _submit_login(username.text, password.text))
	_add_button(column, "Create Account", UiSkin.BLUE, func() -> void: _open_gate("create"))
	_add_button(column, "Reset Password", UiSkin.RED, func() -> void: _open_gate("reset"))
	if Account.has_profile():
		_add_button(column, "Sign Out", UiSkin.RED, _sign_out_to_menu)
	_add_button(column, "Back", UiSkin.BLUE, _close_gate)
	password.text_submitted.connect(func(_text: String) -> void: _submit_login(username.text, password.text))


func _build_create(column: VBoxContainer) -> void:
	var username := _field("Username", false, true)
	var password := _field("Password", true, true)
	var question := _question_picker(true)
	var custom := _field("Write your recovery question", false, true)
	custom.visible = false
	var answer := _field("Recovery key", false, true)
	question.item_selected.connect(func(index: int) -> void:
		custom.visible = index == Account.questions().size()
	)
	column.add_child(username)
	column.add_child(password)
	column.add_child(question)
	column.add_child(custom)
	column.add_child(answer)
	_add_button(column, "Confirm", UiSkin.GREEN, func() -> void:
		var written := custom.text if question.selected == Account.questions().size() else ""
		_submit_create(username.text, password.text, question.selected, answer.text, written)
	)
	_add_button(column, "Back", UiSkin.BLUE, func() -> void: _open_gate("menu"))


func _build_reset(column: VBoxContainer) -> void:
	var username := _field("Username", false, true)
	username.text = Account.last_user
	var caption := Label.new()
	caption.text = "Recovery question"
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption.add_theme_font_size_override("font_size", 18)
	caption.add_theme_color_override("font_color", UiSkin.CREAM)
	var prompt := Label.new()
	prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	prompt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	prompt.custom_minimum_size = Vector2(560, 40)
	prompt.add_theme_font_size_override("font_size", 20)
	prompt.add_theme_color_override("font_color", UiSkin.CREAM)
	var answer := _field("Recovery key", false, true)
	var password := _field("New password", true, true)
	var show_prompt := func() -> void:
		var wanted := username.text
		var info: Dictionary = Account.recovery_prompt(wanted)
		if bool(info.get("found", false)):
			_recovery = info
			prompt.text = str(info.get("text", ""))
			return
		_recovery = {}
		prompt.text = "Enter your username to see your recovery question."
		var remote: Dictionary = await Account.lookup_recovery(wanted)
		if not is_instance_valid(username) or username.text != wanted:
			return
		if bool(remote.get("found", false)):
			_recovery = remote
			prompt.text = str(remote.get("text", ""))
	username.text_changed.connect(func(_text: String) -> void: show_prompt.call())
	username.focus_exited.connect(show_prompt)
	column.add_child(username)
	column.add_child(caption)
	column.add_child(prompt)
	column.add_child(answer)
	column.add_child(password)
	show_prompt.call()
	_add_button(column, "Confirm", UiSkin.GREEN, func() -> void:
		var info: Dictionary = _recovery
		if not bool(info.get("found", false)):
			info = Account.recovery_prompt(username.text)
		var written := str(info.get("text", "")) if bool(info.get("custom", false)) else ""
		_submit_reset(username.text, int(info.get("question", 0)), answer.text, password.text, written)
	)
	_add_button(column, "Back", UiSkin.BLUE, func() -> void: _open_gate("login"))


func _open_options() -> void:
	_hovering = false
	_close_gate()
	_capture = ""
	_key_buttons.clear()
	_layer = CanvasLayer.new()
	_layer.layer = 20
	add_child(_layer)
	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.02, 0.03, 0.04, 0.45)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_layer.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(860, 920)
	panel.add_theme_stylebox_override("panel", UiSkin.big_style())
	center.add_child(panel)

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(780, 840)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(scroll)

	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 10)
	scroll.add_child(column)
	column.add_child(_title("Options"))

	var volume_row := _band(UiSkin.RED)
	var volume_box := HBoxContainer.new()
	volume_box.add_theme_constant_override("separation", 12)
	volume_row.add_child(volume_box)
	var volume_label := _ink_label("Volume")
	volume_label.custom_minimum_size = Vector2(140, 0)
	volume_box.add_child(volume_label)
	_volume = HSlider.new()
	_volume.min_value = 0.0
	_volume.max_value = 1.0
	_volume.step = 0.01
	_volume.value = Controls.volume()
	_volume.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_volume.custom_minimum_size = Vector2(280, 36)
	_volume.value_changed.connect(func(value: float) -> void: Controls.set_volume(value))
	volume_box.add_child(_volume)
	column.add_child(volume_row)

	var rows: Array[String] = [
		"cam_up", "Camera Up",
		"cam_down", "Camera Down",
		"cam_left", "Camera Left",
		"cam_right", "Camera Right",
		"forward", "Move Forward",
		"back", "Move Back",
		"left", "Move Left",
		"right", "Move Right",
		"action", "Action",
		"whistle", "Whistle",
	]
	for index in 10:
		var id := rows[index * 2]
		var caption := rows[index * 2 + 1]
		column.add_child(_key_row(id, caption, index + 1))

	_option_note = Label.new()
	_option_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_option_note.add_theme_font_size_override("font_size", 18)
	_option_note.add_theme_color_override("font_color", Color(1.0, 0.45, 0.38))
	column.add_child(_option_note)

	var reset := Button.new()
	reset.text = "Reset to Default"
	UiSkin.dress_button(reset, UiSkin.GREEN, Vector2(720, 72), 22)
	reset.pressed.connect(_reset_options)
	column.add_child(reset)
	var back := Button.new()
	back.text = "Back"
	UiSkin.dress_button(back, UiSkin.BLUE, Vector2(720, 72), 22)
	back.pressed.connect(_close_gate)
	column.add_child(back)


func _key_row(id: String, caption: String, index: int) -> PanelContainer:
	var row := _band(UiSkin.pair(index, true))
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	row.add_child(box)
	var label := _ink_label(caption)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(label)
	var key_button := Button.new()
	key_button.focus_mode = Control.FOCUS_NONE
	key_button.custom_minimum_size = Vector2(180, 44)
	key_button.add_theme_font_size_override("font_size", 20)
	key_button.add_theme_color_override("font_color", UiSkin.INK)
	key_button.pressed.connect(_listen_for.bind(id))
	box.add_child(key_button)
	_key_buttons[id] = key_button
	_refresh_key(id)
	return row


func _listen_for(id: String) -> void:
	_capture = id
	if _option_note:
		_option_note.text = "Press a key. Mouse buttons stay as they are."
	_refresh_keys()


func _refresh_keys() -> void:
	for id in _key_buttons.keys():
		_refresh_key(str(id))


func _refresh_key(id: String) -> void:
	var key_button: Button = _key_buttons[id]
	if _capture == id:
		key_button.text = "Press a key"
	else:
		key_button.text = Controls.label_for(id)


func _reset_options() -> void:
	_capture = ""
	Controls.reset_defaults()
	if _volume:
		_volume.set_value_no_signal(Controls.volume())
	if _option_note:
		_option_note.text = ""
	_refresh_keys()


func _band(texture: Texture2D) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiSkin.long_style(texture))
	panel.custom_minimum_size = Vector2(720, 68)
	return panel


func _ink_label(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 20)
	label.add_theme_color_override("font_color", UiSkin.INK)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return label


func _title(text: String) -> Label:
	var title := Label.new()
	title.text = text
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 34)
	title.add_theme_color_override("font_color", UiSkin.CREAM)
	return title


func _submit_login(username: String, password: String) -> void:
	if _error:
		_error.text = "Checking that account..."
	var problem := await Account.login_live(username, password)
	if _error == null:
		return
	if problem != "":
		_error.text = problem
		return
	_enter_client()


func _submit_create(username: String, password: String, question: int, answer: String, custom_question: String) -> void:
	if _error:
		_error.text = "Checking that account..."
	var problem := await Account.create_live(username, password, question, answer, custom_question)
	if _error == null:
		return
	if problem != "":
		_error.text = problem
		return
	_enter_client()


func _submit_reset(username: String, question: int, answer: String, password: String, custom_question: String) -> void:
	if _error:
		_error.text = "Checking that account..."
	var problem := await Account.reset_live(username, question, answer, password, custom_question)
	if _error == null:
		return
	if problem != "":
		_error.text = problem
		return
	_enter_client()


func _sign_out_to_menu() -> void:
	if Match.is_queued():
		Match.cancel_queue()
	Account.sign_out()
	_open_gate("menu")


func _enter_as_guest() -> void:
	Account.continue_as_guest()
	_enter_client()


func _enter_client() -> void:
	_close_gate()
	get_tree().change_scene_to_file("res://client.tscn")


func _close_gate() -> void:
	_capture = ""
	if _layer and is_instance_valid(_layer):
		_layer.queue_free()
	_layer = null
	_error = null
	_option_note = null
	_volume = null
	_key_buttons.clear()


func _field(placeholder: String, secret: bool, plain: bool = false) -> LineEdit:
	var field := LineEdit.new()
	field.placeholder_text = placeholder
	field.secret = secret
	field.caret_blink = true
	UiSkin.dress_line(field, UiSkin.pair(_field_i, false), plain)
	_field_i += 1
	return field


func _question_picker(include_custom: bool = false) -> OptionButton:
	var picker := OptionButton.new()
	for question in Account.questions():
		picker.add_item(question)
	if include_custom:
		picker.add_item("Write my own question")
	UiSkin.dress_option(picker, UiSkin.pair(_field_i, false))
	_field_i += 1
	return picker


func _add_button(column: VBoxContainer, text: String, texture: Texture2D, callback: Callable) -> void:
	var button := Button.new()
	button.text = text
	UiSkin.dress_button(button, texture, Vector2(560, 76), 22)
	button.pressed.connect(callback)
	column.add_child(button)

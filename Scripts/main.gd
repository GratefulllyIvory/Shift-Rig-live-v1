extends Node2D

var _layer: CanvasLayer
var _error: Label


func _ready() -> void:
	pass


func _process(_delta: float) -> void:
	pass


func _on_start_pressed() -> void:
	if _layer and is_instance_valid(_layer):
		return
	_open_gate("menu")


func _open_gate(page: String) -> void:
	_close_gate()
	_layer = CanvasLayer.new()
	_layer.layer = 20
	add_child(_layer)

	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.02, 0.03, 0.04, 0.72)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_layer.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(460, 0)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.1, 0.11, 0.13, 0.96)
	style.corner_radius_top_left = 10
	style.corner_radius_top_right = 10
	style.corner_radius_bottom_left = 10
	style.corner_radius_bottom_right = 10
	style.content_margin_left = 22
	style.content_margin_right = 22
	style.content_margin_top = 18
	style.content_margin_bottom = 18
	panel.add_theme_stylebox_override("panel", style)
	center.add_child(panel)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	panel.add_child(column)

	var title := Label.new()
	title.text = "Start Your Engine"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 28)
	title.add_theme_color_override("font_color", Color(0.95, 0.94, 0.9))
	column.add_child(title)

	_error = Label.new()
	_error.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_error.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_error.custom_minimum_size = Vector2(400, 0)
	_error.add_theme_color_override("font_color", Color(1.0, 0.45, 0.38))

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
	blurb.add_theme_color_override("font_color", Color(0.82, 0.84, 0.8))
	column.add_child(blurb)
	_add_button(column, "Log In", func() -> void: _open_gate("login"))
	_add_button(column, "Create Account", func() -> void: _open_gate("create"))
	_add_button(column, "Continue as Guest", _enter_as_guest)
	_add_button(column, "Back", _close_gate)


func _build_login(column: VBoxContainer) -> void:
	var username := _field("Username", false)
	username.text = Account.last_user
	var password := _field("Password", true)
	column.add_child(username)
	column.add_child(password)
	_add_button(column, "Log In", func() -> void: _submit_login(username.text, password.text))
	_add_button(column, "Reset Password", func() -> void: _open_gate("reset"))
	_add_button(column, "Back", func() -> void: _open_gate("menu"))
	password.text_submitted.connect(func(_text: String) -> void: _submit_login(username.text, password.text))


func _build_create(column: VBoxContainer) -> void:
	var username := _field("Username", false)
	var password := _field("Password", true)
	var question := _question_picker(true)
	var custom := _field("Write your recovery question", false)
	custom.visible = false
	var answer := _field("Recovery key", false)
	question.item_selected.connect(func(index: int) -> void:
		custom.visible = index == Account.questions().size()
	)
	column.add_child(username)
	column.add_child(password)
	column.add_child(question)
	column.add_child(custom)
	column.add_child(answer)
	_add_button(column, "Create Account", func() -> void:
		var written := custom.text if question.selected == Account.questions().size() else ""
		_submit_create(username.text, password.text, question.selected, answer.text, written)
	)
	_add_button(column, "Back", func() -> void: _open_gate("menu"))


func _build_reset(column: VBoxContainer) -> void:
	var username := _field("Username", false)
	username.text = Account.last_user
	var caption := Label.new()
	caption.text = "Recovery question"
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption.add_theme_color_override("font_color", Color(0.72, 0.74, 0.7))
	var prompt := Label.new()
	prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	prompt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	prompt.custom_minimum_size = Vector2(400, 36)
	prompt.add_theme_font_size_override("font_size", 18)
	prompt.add_theme_color_override("font_color", Color(0.95, 0.94, 0.9))
	var answer := _field("Recovery key", false)
	var password := _field("New password", true)
	var show_prompt := func() -> void:
		var info: Dictionary = Account.recovery_prompt(username.text)
		if not bool(info.get("found", false)):
			prompt.text = "Enter your username to see your recovery question."
			return
		prompt.text = str(info.get("text", ""))
	username.text_changed.connect(func(_text: String) -> void: show_prompt.call())
	username.focus_exited.connect(show_prompt)
	column.add_child(username)
	column.add_child(caption)
	column.add_child(prompt)
	column.add_child(answer)
	column.add_child(password)
	show_prompt.call()
	_add_button(column, "Reset Password", func() -> void:
		var info: Dictionary = Account.recovery_prompt(username.text)
		var written := str(info.get("text", "")) if bool(info.get("custom", false)) else ""
		_submit_reset(username.text, int(info.get("question", 0)), answer.text, password.text, written)
	)
	_add_button(column, "Back", func() -> void: _open_gate("login"))


func _submit_login(username: String, password: String) -> void:
	var problem := Account.login(username, password)
	if problem != "":
		_error.text = problem
		return
	_enter_client()


func _submit_create(username: String, password: String, question: int, answer: String, custom_question: String) -> void:
	var problem := Account.create_account(username, password, question, answer, custom_question)
	if problem != "":
		_error.text = problem
		return
	_enter_client()


func _submit_reset(username: String, question: int, answer: String, password: String, custom_question: String) -> void:
	var problem := Account.reset_password(username, question, answer, password, custom_question)
	if problem != "":
		_error.text = problem
		return
	_enter_client()


func _enter_as_guest() -> void:
	Account.continue_as_guest()
	_enter_client()


func _enter_client() -> void:
	_close_gate()
	get_tree().change_scene_to_file("res://client.tscn")


func _close_gate() -> void:
	if _layer and is_instance_valid(_layer):
		_layer.queue_free()
	_layer = null
	_error = null


func _field(placeholder: String, secret: bool) -> LineEdit:
	var field := LineEdit.new()
	field.placeholder_text = placeholder
	field.secret = secret
	field.custom_minimum_size = Vector2(400, 40)
	field.caret_blink = true
	return field


func _question_picker(include_custom: bool = false) -> OptionButton:
	var picker := OptionButton.new()
	picker.custom_minimum_size = Vector2(400, 40)
	for question in Account.questions():
		picker.add_item(question)
	if include_custom:
		picker.add_item("Write my own question")
	return picker


func _add_button(column: VBoxContainer, text: String, callback: Callable) -> void:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(400, 42)
	button.pressed.connect(callback)
	column.add_child(button)

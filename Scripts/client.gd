extends Node2D

const UiSkin = preload("res://Scripts/ui_skin.gd")

const HELP_TEXT := "Queue For Normal Match counts for two minutes. When that time is up, bots fill the open seats and the round starts.\n\nCreate A Lobby when you want a match with friends. Pick the map and your team, then press Start Match. Each team holds three players. You can send bots to fill the seats that are still open. Invite friends by player name. Invites show under their name, newest at the bottom. Joining a normal or ranked queue leaves the custom lobby.\n\nRanked play needs an account. Results move you through the divisions: Junker, Rigger, Mechy, Former, and Tuner. Each division has tiers 3, 2, and 1.\n\nHiders win when at least one hider is still up at the end of the hunt. Hunters win when every hider is down. Ghosts win when every hunter is down.\n\nRanked matches also pay bonus Wrench Points, up to 3 for each player. Hiders earn 1 bonus point for every 2 whistles that count while they are planted during the hunt and a living hunter on the same floor is in range. Ghosts earn 1 bonus point for each heart they still have when the round ends, up to 3. A ghost who is down earns none. Hunters earn 1 bonus point for every ghost they kill.\n\nMost of all, have fun building and battling with your friends.\n— Team Ven"

const MAP_LABELS: Array[String] = ["The Caldera", "Silicon", "Nitro City"]
const TEAM_LABELS: Array[String] = ["Hunter", "Hider", "Ghost"]

var _board_list: VBoxContainer
var _search: LineEdit
var _note_time := 0.0
var _note_text := ""
var _popup: CanvasLayer
var _invite_list: VBoxContainer
var _invite_scroll: ScrollContainer
var _invite_empty: Label
var _lobby_note: Label
var _map_buttons: Array[Button] = []
var _team_buttons: Array[Button] = []
var _fill_button: Button
var _empty_button: Button


func _ready() -> void:
	Music.play_lobby()
	_layout()
	_fill_board()
	_fill_invites()
	$NormalMatch.pressed.connect(_on_normal)
	$Button2.pressed.connect(_on_ranked)
	$Button3.pressed.connect(_on_lobby)
	$Button4.pressed.connect(_on_main)

	var pending := Match.take_notice()
	if pending != "":
		_show_note(pending)


func _process(delta: float) -> void:
	_refresh_buttons()
	var label := $Queuetimerandcurnumplayerin as Label
	if _note_time > 0.0:
		_note_time -= delta
		label.text = _note_text
		return
	if Match.queue_mode() == "lobby":
		label.text = "Custom lobby"
	elif Match.is_queued():
		var whole := int(Match.queue_seconds())
		label.text = "%d:%02d  :  %d/9 players ready to rumble" % [int(whole / 60.0), whole % 60, Match.queue_players()]
	else:
		label.text = "QueueTimer : 0/9 players ready to rumble"


func _on_debug_start() -> void:
	_close_popup()
	Match.debug_start_now()


func _on_normal() -> void:
	if Match.queue_mode() == "normal":
		Match.cancel_queue()
		return
	_leave_custom_lobby()
	Match.start_queue("normal")


func _on_ranked() -> void:
	if Match.queue_mode() == "ranked":
		Match.cancel_queue()
		return
	if not Account.has_profile():
		_show_note("Ranked matches need an account")
		return
	_leave_custom_lobby()
	Match.start_queue("ranked")


func _leave_custom_lobby() -> void:
	if Match.queue_mode() != "lobby":
		return
	Match.cancel_queue()
	_close_popup()


func _on_lobby_start() -> void:
	_close_popup()
	Match.start_lobby_match()


func _on_lobby() -> void:
	if Match.queue_mode() == "lobby":
		Match.cancel_queue()
		_close_popup()
		return
	_begin_lobby()


func _on_main() -> void:
	_close_popup()
	Match.cancel_queue()
	get_tree().change_scene_to_file("res://main.tscn")


func _show_note(text: String) -> void:
	_note_text = text
	_note_time = 2.4


func _refresh_buttons() -> void:
	var mode := Match.queue_mode()
	$NormalMatch.text = "Cancel Queue" if mode == "normal" else "Queue For Normal Match"
	$Button2.text = "Cancel Queue" if mode == "ranked" else "Queue for Ranked"
	$Button3.text = "Cancel Queue" if mode == "lobby" else "Create A Lobby"
	$Button4.text = "Back to Main Menu"


func _fill_board() -> void:
	if _board_list == null:
		return
	var previous := _board_list.get_children()
	for child in previous:
		_board_list.remove_child(child)
		child.free()
	var filter := ""
	if _search:
		filter = _search.text
	var rows: Array = Account.leaderboard(filter)
	if rows.is_empty():
		var empty := Label.new()
		empty.text = "No drivers yet"
		empty.add_theme_color_override("font_color", UiSkin.CREAM)
		_board_list.add_child(empty)
		return
	var row_index := 0
	for row in rows:
		_board_list.add_child(_board_row(row_index, int(row.get("place", 0)), str(row.get("name", "")), str(row.get("rank", ""))))
		row_index += 1


func _layout() -> void:
	# A Control under this Node2D keeps a zero rect from anchors alone.
	# The big box sits on its own layer so it fills the viewport behind the lobby.
	var backdrop := CanvasLayer.new()
	backdrop.layer = -1
	add_child(backdrop)
	var splash := UiSkin.full_backdrop()
	splash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	backdrop.add_child(splash)
	splash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	($Leaderboardgray as ColorRect).visible = false
	($Garagegray as ColorRect).visible = false
	($leaderboard as Label).visible = false

	var info := TextureRect.new()
	info.texture = UiSkin.BLUE
	info.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	info.stretch_mode = TextureRect.STRETCH_SCALE
	info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.position = Vector2(40, 36)
	info.size = Vector2(520, 140)
	add_child(info)
	var name_label := $playername as Label
	name_label.reparent(info)
	name_label.position = Vector2(36, 28)
	name_label.size = Vector2(448, 42)
	name_label.add_theme_font_size_override("font_size", 26)
	name_label.add_theme_color_override("font_color", UiSkin.INK)
	var rank_label := $playerrank as Label
	rank_label.reparent(info)
	rank_label.position = Vector2(36, 76)
	rank_label.size = Vector2(448, 36)
	rank_label.add_theme_font_size_override("font_size", 20)
	rank_label.add_theme_color_override("font_color", UiSkin.INK)
	if Account.has_profile():
		name_label.text = Account.display_name()
		rank_label.text = Account.rank_text()
	else:
		name_label.text = "guest"
		rank_label.text = "unranked"

	_build_invite_log()

	var garage := TextureRect.new()
	garage.texture = UiSkin.BIG
	garage.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	garage.stretch_mode = TextureRect.STRETCH_SCALE
	garage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	garage.position = Vector2(40, 400)
	garage.size = Vector2(520, 640)
	add_child(garage)
	var soon := $Label as Label
	soon.reparent(garage)
	soon.set_anchors_preset(Control.PRESET_FULL_RECT)
	soon.offset_left = 24.0
	soon.offset_top = 24.0
	soon.offset_right = -24.0
	soon.offset_bottom = -24.0
	soon.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	soon.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	soon.add_theme_font_size_override("font_size", 28)
	soon.add_theme_color_override("font_color", UiSkin.CREAM)

	var timer_label := $Queuetimerandcurnumplayerin as Label
	timer_label.position = Vector2(620, 40)
	timer_label.size = Vector2(640, 44)
	timer_label.add_theme_font_size_override("font_size", 22)
	timer_label.add_theme_color_override("font_color", UiSkin.CREAM)

	var start_now := Button.new()
	start_now.text = "Start Match"
	UiSkin.dress_button(start_now, UiSkin.GREEN, Vector2(300, 64), 18)
	start_now.position = Vector2(620, 96)
	start_now.pressed.connect(_on_debug_start)
	add_child(start_now)

	_place_queue($NormalMatch, UiSkin.GREEN, 190.0)
	_place_queue($Button2, UiSkin.RED, 328.0)
	_place_queue($Button3, UiSkin.BLUE, 466.0)
	var help := Button.new()
	help.text = "Help"
	help.pressed.connect(_open_help)
	_place_queue(help, UiSkin.GREEN, 604.0)
	add_child(help)
	_place_queue($Button4, UiSkin.BLUE, 742.0)

	var board := TextureRect.new()
	board.texture = UiSkin.BIG
	board.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	board.stretch_mode = TextureRect.STRETCH_SCALE
	board.position = Vector2(1320, 36)
	board.size = Vector2(560, 980)
	add_child(board)
	var board_title := $leaderboardtitle as Label
	board_title.reparent(board)
	board_title.position = Vector2(40, 28)
	board_title.size = Vector2(480, 40)
	board_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	board_title.add_theme_font_size_override("font_size", 26)
	board_title.add_theme_color_override("font_color", UiSkin.CREAM)

	_search = LineEdit.new()
	_search.placeholder_text = "Search player name"
	_search.position = Vector2(36, 84)
	_search.size = Vector2(488, 56)
	UiSkin.dress_line(_search, UiSkin.BLUE)
	_search.custom_minimum_size = Vector2(488, 56)
	_search.size = Vector2(488, 56)
	_search.text_changed.connect(func(_text: String) -> void: _fill_board())
	board.add_child(_search)

	var scroll := ScrollContainer.new()
	scroll.position = Vector2(30, 160)
	scroll.size = Vector2(500, 780)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	board.add_child(scroll)
	_board_list = VBoxContainer.new()
	_board_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_board_list.custom_minimum_size = Vector2(480, 0)
	_board_list.add_theme_constant_override("separation", 14)
	scroll.add_child(_board_list)


func _place_queue(button: Button, texture: Texture2D, top: float) -> void:
	button.position = Vector2(620, top)
	button.size = Vector2(640, 120)
	UiSkin.dress_button(button, texture, Vector2(640, 120), 24)


func _board_row(index: int, place: int, driver: String, rank: String) -> Control:
	var box := PanelContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.custom_minimum_size = Vector2(460, 72)
	box.add_theme_stylebox_override("panel", UiSkin.long_style(UiSkin.cycle(index)))
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 10)
	var position_label := Label.new()
	position_label.text = str(place)
	position_label.custom_minimum_size = Vector2(36, 0)
	position_label.add_theme_font_size_override("font_size", 18)
	position_label.add_theme_color_override("font_color", UiSkin.INK)
	var name_label := Label.new()
	name_label.text = driver
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.clip_text = true
	name_label.add_theme_font_size_override("font_size", 18)
	name_label.add_theme_color_override("font_color", UiSkin.INK)
	var rank_label := Label.new()
	rank_label.text = rank
	rank_label.custom_minimum_size = Vector2(170, 0)
	rank_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	rank_label.add_theme_font_size_override("font_size", 16)
	rank_label.add_theme_color_override("font_color", UiSkin.INK)
	line.add_child(position_label)
	line.add_child(name_label)
	line.add_child(rank_label)
	box.add_child(line)
	return box


func _build_invite_log() -> void:
	var panel := TextureRect.new()
	panel.texture = UiSkin.BIG
	panel.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	panel.stretch_mode = TextureRect.STRETCH_SCALE
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.position = Vector2(40, 188)
	panel.size = Vector2(520, 200)
	add_child(panel)
	var title := Label.new()
	title.text = "Invites"
	title.position = Vector2(28, 10)
	title.size = Vector2(464, 30)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 20)
	title.add_theme_color_override("font_color", UiSkin.CREAM)
	panel.add_child(title)
	_invite_scroll = ScrollContainer.new()
	_invite_scroll.position = Vector2(24, 46)
	_invite_scroll.size = Vector2(472, 136)
	_invite_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(_invite_scroll)
	_invite_list = VBoxContainer.new()
	_invite_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_invite_list.add_theme_constant_override("separation", 10)
	_invite_scroll.add_child(_invite_list)
	_invite_empty = Label.new()
	_invite_empty.text = "No invites"
	_invite_empty.position = Vector2(24, 88)
	_invite_empty.size = Vector2(472, 40)
	_invite_empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_invite_empty.add_theme_font_size_override("font_size", 18)
	_invite_empty.add_theme_color_override("font_color", UiSkin.CREAM)
	panel.add_child(_invite_empty)


func _fill_invites() -> void:
	if _invite_list == null:
		return
	var previous := _invite_list.get_children()
	for child in previous:
		_invite_list.remove_child(child)
		child.free()
	var names := Account.invites_for_me()
	if _invite_empty:
		_invite_empty.visible = names.is_empty()
	var index := 0
	for from_name in names:
		_invite_list.add_child(_invite_row(index, from_name))
		index += 1
	call_deferred("_scroll_invites_down")


func _scroll_invites_down() -> void:
	if _invite_scroll == null:
		return
	var bar := _invite_scroll.get_v_scroll_bar()
	_invite_scroll.scroll_vertical = int(bar.max_value)


func _invite_row(index: int, from_name: String) -> Control:
	var box := PanelContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.custom_minimum_size = Vector2(440, 62)
	box.add_theme_stylebox_override("panel", UiSkin.long_style(UiSkin.cycle(index)))
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 8)
	var label := Label.new()
	label.text = "%s invited you" % from_name
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.clip_text = true
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 16)
	label.add_theme_color_override("font_color", UiSkin.INK)
	var accept := Button.new()
	accept.text = "Accept"
	UiSkin.dress_button(accept, UiSkin.GREEN, Vector2(112, 44), 16)
	accept.pressed.connect(_accept_invite.bind(from_name))
	var decline := Button.new()
	decline.text = "Decline"
	UiSkin.dress_button(decline, UiSkin.RED, Vector2(112, 44), 16)
	decline.pressed.connect(_decline_invite.bind(from_name))
	line.add_child(label)
	line.add_child(accept)
	line.add_child(decline)
	box.add_child(line)
	return box


func _accept_invite(from_name: String) -> void:
	Account.drop_invite(from_name)
	_fill_invites()
	_begin_lobby()


func _decline_invite(from_name: String) -> void:
	Account.drop_invite(from_name)
	_fill_invites()


func _open_help() -> void:
	_close_popup()
	_popup = _dim_layer()
	var panel := _popup_panel(Vector2(860, 780))
	var column := panel.get_child(0) as VBoxContainer
	column.add_child(_popup_title("Help"))
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(760, 560)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(scroll)
	var body := Label.new()
	body.text = HELP_TEXT
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.custom_minimum_size = Vector2(720, 0)
	body.add_theme_font_size_override("font_size", 20)
	body.add_theme_color_override("font_color", UiSkin.CREAM)
	scroll.add_child(body)
	column.add_child(_popup_button("Back", UiSkin.GREEN, _close_popup))


func _begin_lobby() -> void:
	if Match.lobby_map() == "":
		Match.set_lobby_map(str(Match.MAP_PATHS[0]))
	if Match.queue_mode() != "lobby":
		if Match.is_queued():
			Match.cancel_queue()
		Match.start_queue("lobby")
	_open_lobby_popup()


func _open_lobby_popup() -> void:
	_close_popup()
	_map_buttons.clear()
	_team_buttons.clear()
	_fill_button = null
	_empty_button = null
	_popup = _dim_layer()
	var panel := _popup_panel(Vector2(820, 1040))
	var column := panel.get_child(0) as VBoxContainer
	column.add_child(_popup_title("Custom Lobby"))
	var blurb := Label.new()
	blurb.text = "Pick the map and your team. Each team holds three. Invite a friend by player name, then press Start Match."
	blurb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	blurb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	blurb.custom_minimum_size = Vector2(680, 0)
	blurb.add_theme_font_size_override("font_size", 20)
	blurb.add_theme_color_override("font_color", UiSkin.CREAM)
	column.add_child(blurb)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(680, 500)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(scroll)
	var options := VBoxContainer.new()
	options.add_theme_constant_override("separation", 10)
	options.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(options)
	var paths: PackedStringArray = Match.MAP_PATHS
	var option := 0
	for index in MAP_LABELS.size():
		var path := ""
		if index < paths.size():
			path = str(paths[index])
		var map_button := _popup_button(MAP_LABELS[index], UiSkin.cycle(option), _pick_lobby_map.bind(path), Vector2(640, 56), 18)
		options.add_child(map_button)
		_map_buttons.append(map_button)
		option += 1
	for index in TEAM_LABELS.size():
		var team_button := _popup_button(TEAM_LABELS[index], UiSkin.cycle(option), _pick_lobby_team.bind(index), Vector2(640, 56), 18)
		options.add_child(team_button)
		_team_buttons.append(team_button)
		option += 1
	_fill_button = _popup_button("Bots Fill Open Seats", UiSkin.cycle(option), _set_lobby_bots.bind(true), Vector2(640, 56), 18)
	options.add_child(_fill_button)
	option += 1
	_empty_button = _popup_button("Leave Open Seats Empty", UiSkin.cycle(option), _set_lobby_bots.bind(false), Vector2(640, 56), 18)
	options.add_child(_empty_button)
	_paint_lobby_options()
	var field := LineEdit.new()
	field.placeholder_text = "Player name"
	UiSkin.dress_line(field, UiSkin.BLUE)
	field.custom_minimum_size = Vector2(640, 64)
	column.add_child(field)
	column.add_child(_popup_button("Invite", UiSkin.GREEN, func() -> void: _send_invite(field.text)))
	_lobby_note = Label.new()
	_lobby_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lobby_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_lobby_note.custom_minimum_size = Vector2(640, 28)
	_lobby_note.add_theme_font_size_override("font_size", 18)
	_lobby_note.add_theme_color_override("font_color", Color(1.0, 0.45, 0.38))
	column.add_child(_lobby_note)
	column.add_child(_popup_button("Start Match", UiSkin.RED, _on_lobby_start))
	column.add_child(_popup_button("Close", UiSkin.BLUE, _close_popup))


func _pick_lobby_map(path: String) -> void:
	if path == "":
		return
	Match.set_lobby_map(path)
	_paint_lobby_options()


func _pick_lobby_team(team: int) -> void:
	if not Match.set_lobby_team(team):
		if _lobby_note != null:
			_lobby_note.add_theme_color_override("font_color", Color(1.0, 0.45, 0.38))
			_lobby_note.text = "That team already has 3 players."
		return
	_paint_lobby_options()


func _set_lobby_bots(on: bool) -> void:
	Match.set_lobby_bots(on)
	_paint_lobby_options()


func _paint_lobby_options() -> void:
	var chosen := Match.lobby_map()
	var paths: PackedStringArray = Match.MAP_PATHS
	for index in _map_buttons.size():
		var title: String = MAP_LABELS[index]
		if index < paths.size() and str(paths[index]) == chosen:
			title += "  •"
		_map_buttons[index].text = title
	var mine := Match.lobby_team()
	for index in _team_buttons.size():
		var count := Match.lobby_seat_count(index)
		var title: String = "%s  %d/3" % [str(TEAM_LABELS[index]), count]
		if index == mine:
			title += "  •"
		_team_buttons[index].text = title
		var humans := Match.lobby_team_count(index)
		var full: bool = humans >= 3 and index != mine
		_team_buttons[index].disabled = full
	if _fill_button != null:
		var fill_title := "Bots Fill Open Seats"
		if Match.lobby_bots():
			fill_title += "  •"
		_fill_button.text = fill_title
	if _empty_button != null:
		var empty_title := "Leave Open Seats Empty"
		if not Match.lobby_bots():
			empty_title += "  •"
		_empty_button.text = empty_title


func _send_invite(raw: String) -> void:
	var problem := Account.send_invite(raw)
	if _lobby_note == null:
		return
	if problem == "":
		_lobby_note.add_theme_color_override("font_color", UiSkin.CREAM)
		_lobby_note.text = "Invite sent."
		return
	_lobby_note.add_theme_color_override("font_color", Color(1.0, 0.45, 0.38))
	_lobby_note.text = problem


func _dim_layer() -> CanvasLayer:
	var layer := CanvasLayer.new()
	layer.layer = 20
	add_child(layer)
	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.02, 0.03, 0.04, 0.45)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(center)
	return layer


func _popup_panel(min_size: Vector2) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.custom_minimum_size = min_size
	panel.add_theme_stylebox_override("panel", UiSkin.big_style())
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	panel.add_child(column)
	var center := _popup.get_child(1) as CenterContainer
	center.add_child(panel)
	return panel


func _popup_title(text: String) -> Label:
	var title := Label.new()
	title.text = text
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 32)
	title.add_theme_color_override("font_color", UiSkin.CREAM)
	return title


func _popup_button(text: String, texture: Texture2D, callback: Callable, min_size: Vector2 = Vector2(640, 72), font_size: int = 22) -> Button:
	var button := Button.new()
	button.text = text
	UiSkin.dress_button(button, texture, min_size, font_size)
	button.pressed.connect(callback)
	return button


func _close_popup() -> void:
	_lobby_note = null
	_map_buttons.clear()
	_team_buttons.clear()
	_fill_button = null
	_empty_button = null
	if _popup != null and is_instance_valid(_popup):
		_popup.queue_free()
	_popup = null

extends Node2D

const UiSkin = preload("res://Scripts/ui_skin.gd")

const HELP_TEXT := "Queue For Normal Match counts for two minutes. When that time is up, bots fill the open seats and the round starts. The map is an even roll between The Caldera, Silicon, and Nitro City.\n\nCreate A Lobby when you want a match with friends. A custom lobby needs an account, so friends can join you by your player name. Pick the map and your team, then press Start Match. A friend who accepts an invite takes the next open team, spread across Hunter, Hider, and Ghost. Each team holds three players. Bots stay off until you send them to fill the open seats. Invite friends by player name. Invites show under their name, newest at the bottom. Joining a normal or ranked queue leaves the custom lobby.\n\nRanked play needs an account. Results move you through the divisions: Junker, Rigger, Mechy, Former, and Tuner. Each division has tiers 3, 2, and 1.\n\nHiders win when at least one hider is still up at the end of the hunt. Hunters win when every hider is down. Ghosts win when every hunter is down.\n\nRanked matches also pay bonus Wrench Points, up to 3 for each player. Hiders earn 1 bonus point for every 2 whistles that count while they are planted during the hunt and a living hunter on the same floor is in range. Ghosts earn 1 bonus point for each heart they still have when the round ends, up to 3. A ghost who is down earns none. Hunters earn 1 bonus point for every ghost they kill.\n\nControls. W moves forward, S moves back, A steers left, and D steers right. The arrow keys orbit the camera, and the mouse wheel zooms it. Space is the action, and the center button does the same job. Hunters can turn during planning and stay parked until the hunt begins. They shoot with it during the hunt. Hiders plant with it, then panic once the plant sticks. Ghosts plant during planning and panic to come back out. After that first panic in the hunt, or if they never planted, they shoot. While you are down, Space cycles Swap Cam through your own team. T is Whistle, and the Whistle button does the same job. While planted during the hunt you can whistle for the sound. It counts toward bonus points when a living hunter on the same floor is in range. B opens Build. Keys 1 through 9 pick Place, Shape, Copy, Paint, Erase, Delete, Resize, Move, and Body. Left click uses the selected tool. Delete or Backspace removes the selected shape, and Ctrl+Z undoes the last build. Drive, camera, action, and whistle can be changed in Options. Mouse buttons stay on the mouse, and two actions cannot share one key.\n\nMost of all, have fun building and battling with your friends.\n— Team Ven"

const MAP_LABELS: Array[String] = ["The Caldera", "Silicon", "Nitro City"]
const TEAM_LABELS: Array[String] = ["Hunter", "Hider", "Ghost"]

var _board_list: VBoxContainer
var _search: LineEdit
var _note_time := 0.0
var _note_text := ""
var _popup: CanvasLayer
var _lobby_open := false
var _invite_list: VBoxContainer
var _invite_scroll: ScrollContainer
var _invite_empty: Label
var _lobby_note: Label
var _map_buttons: Array[Button] = []
var _team_buttons: Array[Button] = []
var _fill_button: Button
var _empty_button: Button
var _start_button: Button
var _invite_button: Button
var _invite_field: LineEdit
var _lobby_blurb: Label
var _status: Label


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
	var pending := Match.take_notice()
	if pending != "":
		_show_note(pending)
	_refresh_buttons()
	if Account.consume_menu_dirty() or Account.poll_menu(delta):
		_fill_invites()
		_fill_board()
	var label := $Queuetimerandcurnumplayerin as Label
	if _lobby_open:
		_paint_lobby_options()
	if Match.queue_mode() == "lobby":
		label.text = "Custom lobby"
	elif Match.is_queued():
		var whole := int(Match.queue_seconds())
		label.text = "%d:%02d  :  %d/9 players ready to rumble" % [int(whole / 60.0), whole % 60, Match.queue_players()]
	else:
		label.text = "QueueTimer : 0/9 players ready to rumble"
	_paint_status(delta)


func _paint_status(delta: float) -> void:
	if _status == null:
		return
	if _note_time > 0.0:
		_note_time -= delta
		_status.text = _note_text
		return
	var lead := ""
	if Match.is_queued():
		lead = str(Match.queue_leader())
	var map_name := ""
	if Match.has_method("queue_map_name"):
		map_name = str(Match.queue_map_name())
	var team_note := ""
	if Match.queue_mode() == "lobby":
		team_note = _team_note()
	if lead != "" and (Match.queue_players() > 1 or lead != Account.display_name()):
		_status.text = lead + " leads"
		if map_name != "":
			_status.text += "  :  " + map_name
		if team_note != "":
			_status.text += "  :  " + team_note
	elif map_name != "":
		_status.text = map_name
		if team_note != "":
			_status.text += "  :  " + team_note
	elif team_note != "":
		_status.text = team_note
	else:
		_status.text = ""


func _team_note() -> String:
	var team := Match.assigned_team()
	if team < 0 or team >= TEAM_LABELS.size():
		return ""
	return "You are a %s" % TEAM_LABELS[team]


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


func _lobby_bound() -> bool:
	if Match.queue_mode() == "lobby":
		return true
	return Account.has_method("in_party") and bool(Account.in_party())


func _leave_custom_lobby() -> void:
	var close_after := _lobby_open
	_lobby_open = false
	if Match.queue_mode() == "lobby":
		Match.cancel_queue()
	if Account.has_method("release_party") and bool(Account.in_party()):
		Account.release_party()
	if close_after:
		_close_popup()


func _on_lobby_start() -> void:
	if not Account.has_profile():
		_show_note("Custom lobbies need an account")
		_close_popup()
		return
	# The popup is closing because the match is starting. That is not a kick.
	_lobby_open = false
	_close_popup()
	Match.start_lobby_match()


func _on_lobby() -> void:
	if _lobby_bound():
		_leave_custom_lobby()
		return
	_begin_lobby()


func _on_main() -> void:
	_close_popup()
	Match.cancel_queue()
	if Account.has_method("release_party"):
		Account.release_party()
	get_tree().change_scene_to_file("res://main.tscn")


func _on_sign_out() -> void:
	_close_popup()
	Match.cancel_queue()
	Account.sign_out()
	Account.present_accounts = true
	get_tree().change_scene_to_file("res://main.tscn")


func _show_note(text: String) -> void:
	_note_text = text
	_note_time = 2.4


func _refresh_buttons() -> void:
	var mode := Match.queue_mode()
	$NormalMatch.text = "Cancel Queue" if mode == "normal" else "Queue For Normal Match"
	$Button2.text = "Cancel Queue" if mode == "ranked" else "Queue for Ranked"
	$Button3.text = "Leave Lobby" if _lobby_bound() else "Create A Lobby"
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
	name_label.position = Vector2(36, 43)
	name_label.size = Vector2(448, 42)
	name_label.add_theme_font_size_override("font_size", 26)
	name_label.add_theme_color_override("font_color", UiSkin.INK)
	var rank_label := $playerrank as Label
	rank_label.reparent(info)
	rank_label.position = Vector2(36, 91)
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

	var garage_top := 400.0
	var garage_height := 640.0
	if Account.has_profile():
		var sign_out := Button.new()
		sign_out.text = "Sign Out"
		sign_out.position = Vector2(40, 400)
		sign_out.size = Vector2(520, 76)
		UiSkin.dress_button(sign_out, UiSkin.RED, Vector2(520, 76), 22)
		sign_out.pressed.connect(_on_sign_out)
		add_child(sign_out)
		garage_top = 488.0
		garage_height = 552.0
	var garage := TextureRect.new()
	garage.texture = UiSkin.BIG
	garage.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	garage.stretch_mode = TextureRect.STRETCH_SCALE
	garage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	garage.position = Vector2(40, garage_top)
	garage.size = Vector2(520, garage_height)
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
	timer_label.clip_text = true
	timer_label.add_theme_font_size_override("font_size", 22)
	timer_label.add_theme_color_override("font_color", UiSkin.CREAM)
	# Notices sit in the old debug Start Match slot, two lines under the timer.
	_status = Label.new()
	_status.position = Vector2(620, 96)
	_status.size = Vector2(640, 64)
	_status.clip_text = true
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_status.add_theme_font_size_override("font_size", 20)
	_status.add_theme_color_override("font_color", UiSkin.CREAM)
	add_child(_status)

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
	var note := Account.join_party(from_name)
	if note != "":
		_show_note(note)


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


func _open_account_note() -> void:
	_close_popup()
	_popup = _dim_layer()
	var panel := _popup_panel(Vector2(760, 320))
	var column := panel.get_child(0) as VBoxContainer
	column.add_child(_popup_title("Custom Lobby"))
	var body := Label.new()
	body.text = "Custom lobbies need an account so friends can join you by player name."
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	body.custom_minimum_size = Vector2(640, 0)
	body.add_theme_font_size_override("font_size", 22)
	body.add_theme_color_override("font_color", UiSkin.CREAM)
	column.add_child(body)
	column.add_child(_popup_button("Back", UiSkin.GREEN, _close_popup))


func _begin_lobby() -> void:
	if not Account.has_profile():
		_show_note("Custom lobbies need an account")
		_open_account_note()
		return
	if Match.lobby_map() == "":
		Match.set_lobby_map(str(Match.MAP_PATHS[0]))
	if Match.queue_mode() != "lobby":
		if Match.is_queued():
			Match.cancel_queue()
		Match.start_queue("lobby")
	if Match.queue_mode() != "lobby":
		if Match.is_queued():
			_show_note("The party leader already started a queue.")
		return
	_open_lobby_popup()


func _open_lobby_popup() -> void:
	_lobby_open = false
	_close_popup()
	_map_buttons.clear()
	_team_buttons.clear()
	_fill_button = null
	_empty_button = null
	_start_button = null
	_invite_button = null
	_invite_field = null
	_lobby_blurb = null
	_popup = _dim_layer()
	var panel := _popup_panel(Vector2(820, 1040))
	var column := panel.get_child(0) as VBoxContainer
	column.add_child(_popup_title("Custom Lobby"))
	_lobby_blurb = Label.new()
	_lobby_blurb.text = "Pick the map and your team. Friends who accept an invite take the next open team, spread across the three teams. Bots stay off until you turn them on."
	_lobby_blurb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_lobby_blurb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lobby_blurb.custom_minimum_size = Vector2(680, 0)
	_lobby_blurb.add_theme_font_size_override("font_size", 20)
	_lobby_blurb.add_theme_color_override("font_color", UiSkin.CREAM)
	column.add_child(_lobby_blurb)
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
	_invite_field = LineEdit.new()
	_invite_field.placeholder_text = "Player name"
	UiSkin.dress_line(_invite_field, UiSkin.BLUE, true)
	_invite_field.custom_minimum_size = Vector2(640, 64)
	column.add_child(_invite_field)
	_invite_button = _popup_button("Invite", UiSkin.GREEN, func() -> void: _send_invite(_invite_field.text))
	column.add_child(_invite_button)
	_lobby_note = Label.new()
	_lobby_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lobby_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_lobby_note.custom_minimum_size = Vector2(640, 28)
	_lobby_note.add_theme_font_size_override("font_size", 18)
	_lobby_note.add_theme_color_override("font_color", Color(1.0, 0.45, 0.38))
	column.add_child(_lobby_note)
	_start_button = _popup_button("Start Match", UiSkin.RED, _on_lobby_start)
	column.add_child(_start_button)
	column.add_child(_popup_button("Close", UiSkin.BLUE, _close_popup))
	_paint_lobby_options()
	_lobby_open = true


func _pick_lobby_map(path: String) -> void:
	if path == "":
		return
	Match.set_lobby_map(path)
	_paint_lobby_options()


func _pick_lobby_team(team: int) -> void:
	if not Match.i_choose_lobby():
		if _lobby_note != null:
			_lobby_note.add_theme_color_override("font_color", Color(1.0, 0.45, 0.38))
			_lobby_note.text = "The party leader assigns teams."
		return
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
	var choosing := Match.i_choose_lobby()
	var chosen := Match.lobby_map()
	var paths: PackedStringArray = Match.MAP_PATHS
	for index in _map_buttons.size():
		var title: String = MAP_LABELS[index]
		if index < paths.size() and str(paths[index]) == chosen:
			title += "  •"
		_map_buttons[index].text = title
		_map_buttons[index].disabled = not choosing
	var mine := Match.assigned_team()
	if mine < 0:
		mine = Match.lobby_team()
	for index in _team_buttons.size():
		var count := Match.lobby_seat_count(index)
		var title: String = "%s  %d/3" % [str(TEAM_LABELS[index]), count]
		if index == mine:
			title += "  •"
		_team_buttons[index].text = title
		var humans := Match.lobby_team_count(index)
		var full: bool = humans >= 3 and index != mine
		_team_buttons[index].disabled = not choosing or full
	if _fill_button != null:
		var fill_title := "Bots Fill Open Seats"
		if Match.lobby_bots():
			fill_title += "  •"
		_fill_button.text = fill_title
		_fill_button.disabled = not choosing
	if _empty_button != null:
		var empty_title := "Leave Open Seats Empty"
		if not Match.lobby_bots():
			empty_title += "  •"
		_empty_button.text = empty_title
		_empty_button.disabled = not choosing
	if _start_button != null:
		_start_button.disabled = not choosing
	if _invite_button != null:
		_invite_button.disabled = not choosing
	if _invite_field != null:
		_invite_field.editable = choosing
	if _lobby_blurb != null and not choosing:
		var team := Match.assigned_team()
		if team >= 0 and team < TEAM_LABELS.size():
			_lobby_blurb.text = "You are a %s. The party leader starts the match." % TEAM_LABELS[team]
		else:
			_lobby_blurb.text = "Waiting for a team. The party leader starts the match."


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
	var kick_lobby := _lobby_open
	_lobby_open = false
	_lobby_note = null
	_map_buttons.clear()
	_team_buttons.clear()
	_fill_button = null
	_empty_button = null
	_start_button = null
	_invite_button = null
	_invite_field = null
	_lobby_blurb = null
	if _popup != null and is_instance_valid(_popup):
		_popup.queue_free()
	_popup = null
	if kick_lobby and Match.queue_mode() == "lobby":
		Match.cancel_queue()

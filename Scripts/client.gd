extends Node2D

var _board_list: VBoxContainer
var _search: LineEdit
var _note_time := 0.0
var _note_text := ""


func _ready() -> void:
	var name_label := $playername as Label
	name_label.text = Account.display_name()
	name_label.offset_right = 340.0
	var rank_label := $playerrank as Label
	rank_label.text = Account.rank_text()
	rank_label.offset_right = 340.0
	var timer_label := $Queuetimerandcurnumplayerin as Label
	timer_label.offset_right = 800.0
	timer_label.add_theme_font_size_override("font_size", 18)
	($leaderboard as Label).visible = false

	_search = LineEdit.new()
	_search.placeholder_text = "Search player name"
	_search.position = Vector2(832, 102)
	_search.size = Vector2(276, 34)
	_search.text_changed.connect(func(_text: String) -> void: _fill_board())
	add_child(_search)

	var scroll := ScrollContainer.new()
	scroll.position = Vector2(832, 144)
	scroll.size = Vector2(276, 416)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	_board_list = VBoxContainer.new()
	_board_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_board_list.add_theme_constant_override("separation", 4)
	scroll.add_child(_board_list)
	_fill_board()

	var start_now := Button.new()
	start_now.text = "Start Match"
	start_now.focus_mode = Control.FOCUS_NONE
	start_now.position = Vector2(530, 54)
	start_now.size = Vector2(150, 32)
	start_now.add_theme_font_size_override("font_size", 14)
	start_now.pressed.connect(_on_debug_start)
	add_child(start_now)

	$NormalMatch.pressed.connect(_on_normal)
	$Button2.pressed.connect(_on_ranked)
	$Button3.pressed.connect(_on_lobby)
	$Button4.pressed.connect(_on_race)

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
	if Match.is_queued():
		var whole := int(Match.queue_seconds())
		label.text = "%d:%02d  :  %d/9 players ready to rumble" % [int(whole / 60.0), whole % 60, Match.queue_players()]
	else:
		label.text = "QueueTimer : 0/9 players ready to rumble"


func _on_debug_start() -> void:
	Match.debug_start_now()


func _on_normal() -> void:
	if Match.queue_mode() == "normal":
		Match.cancel_queue()
		return
	Match.start_queue("normal")


func _on_ranked() -> void:
	if Match.queue_mode() == "ranked":
		Match.cancel_queue()
		return
	if not Account.has_profile():
		_show_note("Ranked matches need an account")
		return
	Match.start_queue("ranked")


func _on_lobby() -> void:
	if Match.queue_mode() == "lobby":
		Match.cancel_queue()
		return
	Match.start_queue("lobby")


func _on_race() -> void:
	_show_note("Coming soon")


func _show_note(text: String) -> void:
	_note_text = text
	_note_time = 2.4


func _refresh_buttons() -> void:
	var mode := Match.queue_mode()
	$NormalMatch.text = "Cancel Queue" if mode == "normal" else "Queue For Normal Match"
	$Button2.text = "Cancel Queue" if mode == "ranked" else "Queue for Ranked"
	$Button3.text = "Cancel Queue" if mode == "lobby" else "Create A Lobby"
	$Button4.text = "Join a Race"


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
		empty.add_theme_color_override("font_color", Color(0.1, 0.1, 0.1))
		_board_list.add_child(empty)
		return
	for row in rows:
		_board_list.add_child(_board_row(int(row.get("place", 0)), str(row.get("name", "")), str(row.get("rank", ""))))


func _board_row(place: int, driver: String, rank: String) -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 3)
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 8)
	var position_label := Label.new()
	position_label.text = str(place)
	position_label.custom_minimum_size = Vector2(28, 0)
	position_label.add_theme_color_override("font_color", Color(0.08, 0.08, 0.08))
	var name_label := Label.new()
	name_label.text = driver
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.clip_text = true
	name_label.add_theme_color_override("font_color", Color(0.08, 0.08, 0.08))
	var rank_label := Label.new()
	rank_label.text = rank
	rank_label.custom_minimum_size = Vector2(148, 0)
	rank_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	rank_label.add_theme_color_override("font_color", Color(0.08, 0.08, 0.08))
	line.add_child(position_label)
	line.add_child(name_label)
	line.add_child(rank_label)
	var bar := ColorRect.new()
	bar.custom_minimum_size = Vector2(260, 2)
	bar.color = Color(0.12, 0.12, 0.12, 0.85)
	box.add_child(line)
	box.add_child(bar)
	return box

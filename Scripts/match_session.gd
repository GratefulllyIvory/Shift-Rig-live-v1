extends Node

## Local queue and round. Editor Play and a web export keep Network inactive,
## so a normal queue fills bots here and loads one of the three maps without
## starting the dedicated server.

const NORMAL_FILL_SECONDS := 120.0
const PLAN_SECONDS := 120.0
const HUNT_SECONDS := 300.0
const HUNTER_GUARD := 3.0
const COUNT_SECONDS := 5.0
# Editor viewport on The Caldera of Chicken Little, aimed at the hieroglyph.
const _GLYPH_FOCUS := Vector3(170.99893, 175.55089, 199.60808)
const _GLYPH_X_ROT := 0.28619838
const _GLYPH_Y_ROT := -5.7752566
const _GLYPH_DISTANCE := 117.89876
const _GLYPH_FOV := 70.01
# Wide chamber frame for the Caldera intro. The glyph eye is only a fallback.
const _CHAMBER_FOV := 72.0
const _CHAMBER_HOLD := 0.38
const _LAVA_BASE := 31
# The old 8 m pad sat on the lip, and the cart fell back into the pit.
const _LAVA_SETBACK := 22.0
const _LAVA_INNER := 12.0
const SLOTS := 9
const LASER_RANGE := 48.0
# A hider plants after reaching the pocket. The fallback is for a crowded map
# that never opens a full laser-length of ground.
const HIDE_ARRIVE := 4.5
const HIDE_FALLBACK_TIME := 20.0
const HIDE_FALLBACK_GAP := 36.0
const LASER_RADIUS := 0.42
# Fallback curtain when the column under the beam finds no floor.
# The drawn beam stays the straight segment.
const LASER_UNDER := 4.5
const LASER_GAP := 0.12
const BOT_LASER_GAP := 1.0
const _LaserShader := preload("res://Scripts/laser_beam.gdshader")
const _LavaGlow := preload("res://Scripts/lava_glow.gd")
const _CalderaDress := preload("res://Scripts/caldera_props.gd")
const WHISTLE_GAP := 2.0
const BONUS_WP_CAP := 3
# Clipmap rings at mesh size 48: lods 5 reach about 1.6 km, lods 4 about 770 m,
# lods 3 about 380 m. The cave roof and the floor under the ramp stay at 5.
# A 380 m ceiling ended in the cave, and a 770 m one still dropped the far roof.
const _FULL_LODS := 5
const _CEILING_LODS := 5
const _HOLE_REACH := 180.0

const PHASE_NONE := 0
const PHASE_INTRO := 1
const PHASE_PLAN := 2
const PHASE_TO_HUNT := 3
const PHASE_HUNT := 4
const PHASE_TO_END := 5
const PHASE_TALLY := 6

const ROLE: PackedStringArray = ["Hunter", "Hider", "Ghost"]
const OBJECTIVE: PackedStringArray = [
	"Find and defeat all the Hiders During the Hunt!\nTip* During planning you can turn in place, and you'll stay parked until The Hunt Begins. You'll start the hunt with 3 seconds of invincibility.\nCustomize your Stat distributions, and Use the Build tools to intimidate or deceive your opponents!",
	"Survive till the end of the Hunt!\nTip* Plant to blend in, then Whistle while a hunter is in range.",
	"Survive and Defeat all the Hunters during the Hunt.\nTip* Blend into your environment with the Build Tools and strike the Hunters when they go for the kill on the Hiders!\nHunters are extra dangerous for 3 seconds at the start of the hunt.",
]
const TEAM_TITLE: PackedStringArray = ["Hunters", "Hiders", "Ghosts"]
const BOT_NAMES: PackedStringArray = ["Axle", "Sprocket", "Lugnut", "Cam", "Piston", "Rivet", "Tappet", "Gasket"]
const _SPIKE_COLORS: Array[Color] = [
	Color(0.95, 0.22, 0.16),
	Color(0.98, 0.74, 0.12),
	Color(0.18, 0.82, 0.36),
	Color(0.22, 0.52, 0.98),
	Color(0.74, 0.28, 0.96),
	Color(0.98, 0.46, 0.12),
	Color(0.12, 0.86, 0.82),
	Color(0.96, 0.9, 0.94),
]
var TEAM_COLOR: Array[Color] = [
	Color(0.92, 0.28, 0.24),
	Color(0.30, 0.78, 0.42),
	Color(0.35, 0.62, 0.95),
]

const _CartScene := preload("res://RigBases/basecart.tscn")
const UiSkin = preload("res://Scripts/ui_skin.gd")
const _BotBrain := preload("res://network/bot_brain.gd")
const _Tools := preload("res://ugc/ugc_tool_controller.gd")
const _SiliconSwatch := preload("res://ugc/silicon_swatch.gd")
const _CartPaint := preload("res://ugc/cart_paint.gd")
const MAP_PATHS: PackedStringArray = [
	"res://maps/thecalderaofchickenlittle.tscn",
	"res://the_silicon_underground.tscn",
	"res://nitro_city.tscn",
]

var _queued := false
var _queue_mode := ""
var _queue_time := 0.0
var _queue_players := 0
var _queue_id := ""
var _queue_self := ""
var _queue_leader := ""
var _queue_opened := 0.0
var _queue_poll := 0.0
var _lobby_publish := 0.0
var _guest_queue_name := ""
var _party_plan: Array = []
var _party_go := false
var _pose_send := 0.0
var _party_watch := 0.0
var _paint_sent: Dictionary = {}
var _body_sent: Dictionary = {}
var _puppet_follow := false
var _paint_resend := 0
var _paint_force := false
var _paint_bot_cursor := 0
var _pending_paints: Array = []
var _pending_paint_keep: Array = []
var _pending_shell: Array = []
var _pending_shell_keep: Array = []
var _match_round := ""
var _boot_at := 0.0
var _seen_hits: Dictionary = {}
var _seen_loads: Dictionary = {}
var _clock_at := 0.0
var _clock_heard := 0.0
var _clock_send := 0.0
var _load_send := 0.0
var _hit_serial := 0
var _beam_serial := 0
var _seen_beams: Dictionary = {}
var _applying_remote := false
const QUEUE_PATH := "user://shift_rig_queues.json"
const QUEUE_STALE := 20.0
var _launch_when_ready := false
var _round_mode := ""
var _wait_map := false
var _map_path := ""
var _notice := ""
# The first player to queue picks the room map. Later joins preload that same scene.
var _room_map := ""
# Custom lobby picks. They stay put when the queue is cancelled.
var _lobby_map := ""
var _lobby_team := 0
var _lobby_bots := false
var _room_bots := false
var _planned_seats: Array[int] = []
var _inflight: PackedStringArray = PackedStringArray()
var _web_hold := 0
var _packed_cache: Dictionary = {}
var _preload_failed: Dictionary = {}
var _peer_loads: Dictionary = {}

var _phase := PHASE_NONE
var _time_left := 0.0
var _hunter_guard := 0.0
var _winner_team := -1
var _wp_done := false
var _fighters: Array = []
var _tracers: Array = []
var _beam_pool: Array = []
var _beam_core: CylinderMesh
var _beam_glow: CylinderMesh
var _beam_flash: SphereMesh
var _beam_spark: CylinderMesh
var _shot_light: OmniLight3D
var _shot_energy := 0.0
var _bound_frame := -1
var _bound_cache: Dictionary = {}
var _lava_memo: Dictionary = {}
var _lava_memo_at := 0
var _bot_bound := false
var _bot_caldera := false
var _bot_scene: Node = null
var _bot_top_data = null
var _bot_lower_data = null
var _ground_swatches: Dictionary = {}
var _tinted_swatches: Dictionary = {}
var _solid_cache: Dictionary = {}
var _prop_nodes: Array = []
var _prop_spots := PackedVector3Array()
var _props_ready := false
var _dressing: Node = null
var _layer_key := -1
var _layer_pending := -1
var _layer_wait := 0.0
var _grass_on := true
var _lava_open := -1.0
var _lava_viewer_y := -100000.0
var _intro_cam: Camera3D
var _intro_spin := 0.4
var _focus := Vector3.ZERO
var _chamber_ready := false
var _chamber_ok := false
var _ridge_ready := false
var _ridge_reach := 280.0
var _chamber_eye := Vector3.ZERO
var _chamber_look := Vector3.ZERO
var _chamber_rise := Vector3.ZERO
var _chamber_exit := Vector3.ZERO
var _chamber_drift := 0.0
var _action_held := false
var _spectate = null
var _dead_cam_on := false

var _hud: CanvasLayer
var _clock: Label
var _objective: Label
var _crosshair: Control
var _role_tag: Label
var _game_font: Font
var _plain_font: Font
var _subtitle: Label
var _countdown: Label
var _role_callout: Label
var _action: Button
var _whistle: Button
var _roster: PanelContainer
var _stats: PanelContainer
var _stats_body: VBoxContainer
var _stats_toggle: Button
var _stats_open := true
var _stats_fold_phase := -1
var _stat_labels: Array = []
var _stat_buttons: Array = []
var _lock_button: Button
var _own_hearts: Array = []
var _map_label: Label
var _song_label: Label
var _dim: ColorRect
var _tally: PanelContainer
var _tally_title: Label
var _tally_wp: Label
var _tally_lines: Array = []
var _loading: CanvasLayer
var _load_label: Label
var _dot_time := 0.0
var _dot_count := 0


func start_queue(mode: String) -> void:
	if _phase != PHASE_NONE or _wait_map:
		return
	if _queued and _queue_mode != mode:
		cancel_queue()
	_launch_when_ready = false
	_queued = true
	_queue_mode = mode
	_queue_time = 0.0
	_queue_players = 1
	_queue_self = _queue_identity()
	# A fresh queue rolls its own map. The last match must not stick on Silicon.
	_room_map = ""
	if _follow_party_leader():
		return
	if mode == "lobby":
		# The match that just ended keeps its queue leader. A new lobby has to
		# be this player's own room, or the invite has nowhere to land.
		_queue_leader = _queue_self
		_queue_id = ""
		if _lobby_map == "":
			_lobby_map = MAP_PATHS[0]
		_room_map = _lobby_map
		_claim_room_map()
		_publish_lobby_room()
		_request_preload(_room_map)
		return
	_enter_shared_queue()
	# The custom lobby popup sits under this box. Preload in the background
	# until its own Start Match asks for the loading box.
	if not _packed_cache.has(_room_map):
		show_loading()


# The custom lobby waits on this. It does not count the two-minute fill.
func start_lobby_match() -> void:
	if _phase != PHASE_NONE or _wait_map:
		return
	if _lobby_map == "":
		_lobby_map = MAP_PATHS[0]
	if not _queued or _queue_mode != "lobby":
		start_queue("lobby")
	if _queue_mode != "lobby":
		return
	_room_map = _lobby_map
	_planned_seats.clear()
	if _i_am_queue_leader():
		_publish_lobby_room()
	var ready: bool = _packed_cache.has(_room_map) or _preload_failed.has(_room_map)
	_peer_loads["local"] = ready
	_launch_when_ready = true
	_request_preload(_room_map)
	show_loading()
	_launch()


func cancel_queue() -> void:
	var mode := _queue_mode
	var was_leader := _i_am_queue_leader()
	if was_leader and _queue_id != "" and (mode == "normal" or mode == "ranked"):
		var next := _hand_off_queue()
		if Account.has_method("i_lead_party") and bool(Account.i_lead_party()) and Account.has_method("hand_party_to"):
			Account.hand_party_to(next)
	elif was_leader and _queue_id != "":
		_store_rooms(_fresh_rooms(_read_queue_rooms()), _queue_id, "*", true)
		_queue_id = ""
		if mode == "lobby" and Account.has_method("release_party"):
			Account.release_party()
	else:
		if _queue_id != "" and Account.has_method("release_party") and not _i_am_queue_leader():
			Account.release_party()
		_leave_shared_queue()
	_queued = false
	_queue_mode = ""
	_queue_time = 0.0
	_queue_opened = 0.0
	_queue_leader = ""
	_party_plan = []
	_party_go = false
	_queue_players = 0
	_launch_when_ready = false
	_room_map = ""
	_peer_loads.clear()
	_planned_seats.clear()
	# A map that has not booted yet must not keep loading after the player leaves.
	if _phase == PHASE_NONE:
		_wait_map = false
		_map_path = ""
		_round_mode = ""
	hide_loading()


func room_map() -> String:
	return _room_map


func _queue_identity() -> String:
	if Account.has_profile():
		return Account.profile_name
	if _guest_queue_name == "":
		_guest_queue_name = "Guest %d" % (randi() % 9000 + 1000)
	return _guest_queue_name


# A party member waits for the leader's room instead of opening a second match.
func _follow_party_leader() -> bool:
	if Account.has_method("in_party") and not bool(Account.in_party()):
		return false
	if not Account.has_method("party_leader_name"):
		return false
	var lead := str(Account.party_leader_name())
	if lead == "" or _queue_name_key(lead) == _queue_name_key(_queue_self):
		return false
	if _join_open_leader_room(lead):
		if _queue_mode != "lobby" and not _packed_cache.has(_room_map):
			show_loading()
		return true
	_queued = false
	_queue_mode = ""
	_notice = "%s leads the party and starts the match." % lead
	return true


func _join_open_leader_room(lead: String) -> bool:
	var rooms := _fresh_rooms(_read_queue_rooms())
	var open_room: Dictionary = {}
	var started_room: Dictionary = {}
	for room in rooms:
		if typeof(room) != TYPE_DICTIONARY:
			continue
		if _queue_name_key(str(room.get("leader", ""))) != _queue_name_key(lead):
			continue
		var started := bool(room.get("closed", false)) or bool(room.get("go", false))
		if not started and open_room.is_empty():
			open_room = room
		elif started and started_room.is_empty():
			started_room = room
	# A new lobby is open. The match that just started is only the fallback,
	# so accepting an invite does not climb back into the finished room.
	var picked: Dictionary = open_room if not open_room.is_empty() else started_room
	if picked.is_empty():
		return false
	_queue_mode = str(picked.get("mode", _queue_mode))
	_queue_id = str(picked.get("id", ""))
	_queue_leader = str(picked.get("leader", lead))
	_queue_opened = float(picked.get("opened", float(Time.get_unix_time_from_system())))
	var map := str(picked.get("map", ""))
	if map != "":
		_room_map = map
	# The web map read waits for this flag, so it has to be set before the plan is adopted.
	if bool(picked.get("go", false)):
		_party_go = true
		_launch_when_ready = true
	_adopt_plan(picked)
	_queue_players = maxi(_name_count(picked.get("names", [])), 1)
	_claim_room_map()
	_request_preload(_room_map)
	return true


func _opening_names() -> Array:
	var names: Array = []
	if Account.has_method("i_lead_party") and bool(Account.i_lead_party()):
		var roster = Account.party_roster()
		if roster is Array:
			for raw in roster:
				var who := str(raw)
				if who != "" and not _queue_has_name(names, who):
					names.append(who)
	if not _queue_has_name(names, _queue_self):
		names.push_front(_queue_self)
	return names


# Join the fullest open room of this mode. A new room is only opened when none is waiting.
func _enter_shared_queue() -> void:
	var rooms := _fresh_rooms(_read_queue_rooms())
	var picked := _fullest_room(rooms, _queue_mode)
	var now := float(Time.get_unix_time_from_system())
	if picked.is_empty():
		_queue_id = "%d-%d" % [Time.get_ticks_msec(), randi() % 10000]
		_queue_opened = now
		_queue_leader = _queue_self
		var names := _opening_names()
		picked = {
			"id": _queue_id,
			"mode": _queue_mode,
			"names": names,
			"map": "",
			"opened": now,
			"touch": now,
			"closed": false,
			"leader": _queue_self,
			"go": false,
		}
		_stamp_party_plan(picked)
		rooms.append(picked)
	else:
		_queue_id = str(picked.get("id", ""))
		_queue_leader = str(picked.get("leader", ""))
		if _queue_leader == "":
			_queue_leader = _queue_self
			picked["leader"] = _queue_self
		_queue_opened = float(picked.get("opened", now))
		var names: Array = []
		var raw_names = picked.get("names", [])
		if raw_names is Array:
			names = raw_names
		if not _queue_has_name(names, _queue_self):
			names.append(_queue_self)
		picked["names"] = names
		picked["touch"] = now
		if _i_am_queue_leader():
			_stamp_party_plan(picked)
		_replace_room(rooms, picked)
	# The leader rolls when they press queue. A leftover room must not keep Silicon.
	# Someone joining a room that already has a leader keeps that roll.
	if _i_am_queue_leader():
		_room_map = ""
		_claim_room_map()
		picked["map"] = _room_map
	else:
		var map := str(picked.get("map", ""))
		if _map_is_known(map):
			_room_map = map
		else:
			_room_map = ""
			_claim_room_map()
	_mark_returned(picked, _queue_self)
	_adopt_plan(picked)
	if not picked.is_empty() and not _i_am_queue_leader():
		picked.erase("plan")
		picked.erase("rolls")
		picked.erase("bots")
		picked.erase("map")
	_queue_players = maxi(_name_count(picked.get("names", [])), 1)
	_store_rooms(rooms, "", "", true)
	_claim_room_map()
	_request_preload(_room_map)


# The custom lobby is a private room. Friends join it by the leader's name.
func _publish_lobby_room() -> void:
	if not _queued or _queue_mode != "lobby":
		return
	# No room yet means this player is opening the lobby. A leftover leader
	# name from the last match must not throw the publish away.
	if _queue_id == "" or _queue_leader == "":
		_queue_leader = _queue_self
	elif not _i_am_queue_leader():
		return
	if Account.has_method("refresh_party"):
		Account.refresh_party()
	var rooms := _fresh_rooms(_read_queue_rooms())
	var now := float(Time.get_unix_time_from_system())
	var mine: Dictionary = {}
	if _queue_id != "":
		mine = _room_by_id(rooms, _queue_id)
	if mine.is_empty():
		_queue_id = "%d-%d" % [Time.get_ticks_msec(), randi() % 10000]
		_queue_opened = now
		_queue_leader = _queue_self
		if _room_map == "":
			_room_map = _lobby_map if _lobby_map != "" else MAP_PATHS[0]
		mine = {
			"id": _queue_id,
			"mode": "lobby",
			"names": _opening_names(),
			"map": _room_map,
			"opened": now,
			"touch": now,
			"closed": false,
			"leader": _queue_self,
			"go": false,
			"bots": _lobby_bots,
		}
	else:
		var names: Array = []
		var raw_names = mine.get("names", [])
		if raw_names is Array:
			names = raw_names.duplicate()
		if not _queue_has_name(names, _queue_self):
			names.push_front(_queue_self)
		mine["names"] = names
		mine["touch"] = now
		mine["mode"] = "lobby"
		mine["leader"] = _queue_self
		mine["bots"] = _lobby_bots
		if _room_map != "":
			mine["map"] = _room_map
	_stamp_party_plan(mine)
	_adopt_plan(mine)
	_replace_room(rooms, mine)
	_queue_players = maxi(_name_count(mine.get("names", [])), 1)
	_store_rooms(rooms, "", "", true)


func _poll_shared_queue(delta: float) -> void:
	_queue_poll -= delta
	if _queue_poll > 0.0 or _queue_id == "":
		return
	_queue_poll = 1.0
	var rooms := _fresh_rooms(_read_queue_rooms())
	var mine := _room_by_id(rooms, _queue_id)
	var fullest := _fullest_room(rooms, _queue_mode)
	var old_id := _queue_id
	# A custom lobby stays on the leader's room. It does not hop to a stranger's lobby.
	# Two browsers can each open a room before either document arrives.
	# The smaller, or the newer of two equal rooms, moves into the other.
	if _queue_mode != "lobby" and not fullest.is_empty() and str(fullest.get("id", "")) != _queue_id:
		var their_count := _name_count(fullest.get("names", []))
		var our_count := 0 if mine.is_empty() else _name_count(mine.get("names", []))
		var their_opened := float(fullest.get("opened", 0.0))
		var our_opened := float(mine.get("opened", 0.0))
		var theirs_first := their_count > our_count
		if their_count == our_count and (their_opened < our_opened or (their_opened == our_opened and str(fullest.get("id", "")) < _queue_id)):
			theirs_first = true
		if theirs_first:
			_queue_id = str(fullest.get("id", ""))
			mine = fullest
			_queue_opened = float(mine.get("opened", _queue_opened))
			var map := str(mine.get("map", ""))
			if map != "" and map != _room_map:
				_room_map = map
				_request_preload(_room_map)
	if mine.is_empty():
		if not _i_am_queue_leader():
			_queued = false
			_queue_id = ""
			_queue_leader = ""
			_party_go = false
			_party_plan = []
			_notice = "The party leader left the queue."
			hide_loading()
			return
		var again := _fullest_room(rooms, _queue_mode)
		if again.is_empty():
			var opened_now := float(Time.get_unix_time_from_system())
			_queue_id = "%d-%d" % [Time.get_ticks_msec(), randi() % 10000]
			_queue_opened = opened_now
			_queue_leader = _queue_self
			if _room_map == "":
				_claim_room_map()
			var names := _opening_names()
			mine = {
				"id": _queue_id,
				"mode": _queue_mode,
				"names": names,
				"map": _room_map,
				"opened": opened_now,
				"touch": opened_now,
				"closed": false,
				"leader": _queue_self,
				"go": false,
			}
			_stamp_party_plan(mine)
			rooms.append(mine)
			_adopt_plan(mine)
			_queue_players = maxi(_name_count(names), 1)
			_store_rooms(rooms, "", "", true)
			_request_preload(_room_map)
			return
		_queue_id = str(again.get("id", ""))
		mine = again
		_queue_opened = float(mine.get("opened", _queue_opened))
		var again_map := str(mine.get("map", ""))
		if again_map != "" and again_map != _room_map:
			_room_map = again_map
			_request_preload(_room_map)
	if bool(mine.get("go", false)) or bool(mine.get("closed", false)):
		# The web map read waits for this flag, so it has to be set before the plan is adopted.
		_party_go = true
		_launch_when_ready = true
		_adopt_plan(mine)
		_request_preload(_room_map)
		return
	var names: Array = []
	var raw_names = mine.get("names", [])
	if raw_names is Array:
		names = raw_names
	var grew := false
	if not _queue_has_name(names, _queue_self):
		names.append(_queue_self)
		grew = true
	if _i_am_queue_leader() and Account.has_method("refresh_party"):
		Account.refresh_party()
	if _i_am_queue_leader() and Account.has_method("party_roster"):
		var roster = Account.party_roster()
		if roster is Array:
			for raw in roster:
				if _name_is_left(mine, str(raw)):
					continue
				if not _queue_has_name(names, str(raw)):
					names.append(str(raw))
					grew = true
	names = _drop_left(names, mine)
	mine["names"] = names
	mine["touch"] = float(Time.get_unix_time_from_system())
	if _room_map != "" and (_i_am_queue_leader() or str(mine.get("map", "")) == ""):
		if str(mine.get("map", "")) == "" or (_i_am_queue_leader() and not _map_is_known(str(mine.get("map", "")))):
			mine["map"] = _room_map
	if str(mine.get("leader", "")) != "":
		_queue_leader = str(mine.get("leader", ""))
	if _i_am_queue_leader():
		_stamp_party_plan(mine)
	_adopt_plan(mine)
	# A member's copy of the plan, map, and bot switch must not overwrite the leader's.
	if not _i_am_queue_leader():
		mine.erase("plan")
		mine.erase("rolls")
		mine.erase("bots")
		mine.erase("map")
	_replace_room(rooms, mine)
	_queue_players = maxi(_name_count(names), 1)
	if old_id != _queue_id:
		_store_rooms(rooms, old_id, _queue_self, true)
	else:
		_store_rooms(rooms, "", "", grew)


func _leave_shared_queue() -> void:
	if _queue_id == "":
		return
	_store_rooms(_fresh_rooms(_read_queue_rooms()), _queue_id, _queue_self, true)
	_queue_id = ""


func _close_shared_room() -> void:
	if _queue_id == "":
		return
	var rooms := _fresh_rooms(_read_queue_rooms())
	var mine := _room_by_id(rooms, _queue_id)
	if not mine.is_empty():
		if _i_am_queue_leader() or str(mine.get("leader", "")) == "":
			_stamp_party_plan(mine)
		mine["go"] = true
		mine["closed"] = true
		mine["touch"] = float(Time.get_unix_time_from_system())
		_adopt_plan(mine)
		_party_go = true
		_replace_room(rooms, mine)
		_store_rooms(rooms, "", "", true)
	_queue_id = ""


func _i_am_queue_leader() -> bool:
	if _queue_leader == "":
		return _queue_id != ""
	return _queue_name_key(_queue_leader) == _queue_name_key(_queue_self)


func _adopt_plan(room: Dictionary) -> void:
	var raw = room.get("plan", [])
	if raw is Array and not (raw as Array).is_empty():
		_party_plan = raw
	var lead := str(room.get("leader", ""))
	if lead != "":
		_queue_leader = lead
	var map := str(room.get("map", ""))
	if map != "" and not _map_is_known(map):
		map = ""
	if map != "" and map != _room_map:
		_room_map = map
		_peer_loads["local"] = _packed_cache.has(map) or _preload_failed.has(map)
		_request_preload(map)
	elif map != "":
		_room_map = map
	if str(room.get("mode", "")) == "lobby" and room.has("bots"):
		_room_bots = bool(room.get("bots", false))
		if not _i_am_queue_leader():
			_lobby_bots = _room_bots


# Leader first, then everyone else in the order they joined. The leader's lobby
# team stays put. Each new layer of the three teams starts with one roll, then
# the teams that did not get that roll follow in cycle order. That is the coin
# flip between the two open teams after the leader, and the single roll for the
# 4th player and the 7th player.
func _plan_from_names(names: Array, leader: String, leader_team: int, prior_rolls: Array, seated: Dictionary = {}) -> Dictionary:
	var ordered: Array = []
	if leader != "":
		ordered.append(leader)
	for raw in names:
		var who := str(raw)
		if who == "" or _queue_has_name(ordered, who):
			continue
		if ordered.size() >= SLOTS:
			break
		ordered.append(who)
	var counts: Array = [0, 0, 0]
	var waiting: Array = []
	var waiting_floor := -1
	var rolls: Array = []
	for item in prior_rolls:
		rolls.append(int(item))
	var cursor := 0
	var plan: Array = []
	for index in ordered.size():
		var who := str(ordered[index])
		var floor := _lowest_open_count(counts)
		if waiting_floor != floor:
			waiting.clear()
			waiting_floor = floor
		var team := 0
		var kept := seated.has(_queue_name_key(who))
		var fixed := leader_team >= 0 and leader_team <= 2 and _queue_name_key(who) == _queue_name_key(leader) and int(counts[leader_team]) == floor
		if kept:
			team = clampi(int(seated[_queue_name_key(who)]), 0, 2)
			waiting.clear()
		elif fixed:
			team = leader_team
		elif not waiting.is_empty():
			team = int(waiting.pop_front())
		else:
			var options := _teams_at_count(counts, floor)
			if options.is_empty():
				team = 0
			elif options.size() == 1:
				team = int(options[0])
			else:
				var roll := 0
				if cursor < rolls.size():
					roll = int(rolls[cursor])
				else:
					roll = randi()
					rolls.append(roll)
				cursor += 1
				team = int(options[roll % options.size()])
				_queue_rest_of_layer(counts, waiting, team, floor)
		counts[team] = int(counts[team]) + 1
		plan.append({
			"name": who,
			"team": team,
			"slot": index,
		})
	return {"plan": plan, "rolls": rolls, "names": ordered}


func _lowest_open_count(counts: Array) -> int:
	var best := 3
	for team in 3:
		var count := int(counts[team])
		if count < 3 and count < best:
			best = count
	if best > 2:
		return 0
	return best


func _teams_at_count(counts: Array, floor: int) -> Array:
	var options: Array = []
	for team in 3:
		if int(counts[team]) == floor and int(counts[team]) < 3:
			options.append(team)
	return options


func _queue_rest_of_layer(counts: Array, waiting: Array, chosen: int, floor: int) -> void:
	waiting.clear()
	for step in range(1, 3):
		var team := (chosen + step) % 3
		if int(counts[team]) == floor and int(counts[team]) < 3:
			waiting.append(team)


func _stamp_party_plan(room: Dictionary) -> void:
	if Account.has_method("refresh_party"):
		Account.refresh_party()
	if str(room.get("leader", "")) == "":
		room["leader"] = _queue_self
	var names: Array = []
	var raw_names = room.get("names", [])
	if raw_names is Array:
		names = raw_names.duplicate()
	if Account.has_method("party_roster"):
		var roster = Account.party_roster()
		if roster is Array:
			for raw in roster:
				var who := str(raw)
				if who == "" or _name_is_left(room, who):
					continue
				if not _queue_has_name(names, who) and names.size() < SLOTS:
					names.append(who)
	if not _queue_has_name(names, _queue_self) and names.size() < SLOTS and not _name_is_left(room, _queue_self):
		names.append(_queue_self)
	names = _drop_left(names, room)
	var leader := str(room.get("leader", _queue_self))
	var leader_team := -1
	if str(room.get("mode", _queue_mode)) == "lobby":
		leader_team = clampi(_lobby_team, 0, 2)
		room["bots"] = _lobby_bots
		if _room_map != "":
			room["map"] = _room_map
	var prior_rolls: Array = []
	var raw_rolls = room.get("rolls", [])
	if raw_rolls is Array:
		prior_rolls = raw_rolls
	var seated := _seated_teams(room.get("plan", []))
	# A lobby leader can still switch their own team. Everyone already seated stays.
	if str(room.get("mode", _queue_mode)) == "lobby":
		seated.erase(_queue_name_key(leader))
	var built := _plan_from_names(names, leader, leader_team, prior_rolls, seated)
	room["names"] = built.get("names", names)
	room["plan"] = built.get("plan", [])
	room["rolls"] = built.get("rolls", [])


func _watch_party_pull() -> void:
	if _phase != PHASE_NONE or _wait_map or _queued:
		return
	if Account.has_method("in_party") and not bool(Account.in_party()):
		return
	if not Account.has_method("party_leader_name") or not Account.has_method("i_lead_party"):
		return
	if bool(Account.i_lead_party()):
		return
	var lead := str(Account.party_leader_name())
	if lead == "":
		return
	_queue_self = _queue_identity()
	if not _join_open_leader_room(lead):
		return
	_queued = true
	if _queue_opened > 0.0:
		_queue_time = float(Time.get_unix_time_from_system()) - _queue_opened
	if _queue_mode != "lobby" and not _party_go and not _packed_cache.has(_room_map):
		show_loading()


func _local_slot() -> int:
	if _queue_self == "":
		_queue_self = _queue_identity()
	if _party_plan.is_empty():
		return 0
	for index in _party_plan.size():
		var entry = _party_plan[index]
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		if _queue_name_key(str(entry.get("name", ""))) == _queue_name_key(_queue_self):
			return index
	return -1


# The leader can launch a solo room. A party member waits until the shared plan names them.
func _local_is_seated() -> bool:
	if _i_am_queue_leader() or _queue_leader == "":
		return true
	if _party_plan.is_empty():
		return false
	return _local_slot() >= 0


func _fullest_room(rooms: Array, mode: String) -> Dictionary:
	var best: Dictionary = {}
	var best_count := -1
	var best_opened := 0.0
	for room in rooms:
		if typeof(room) != TYPE_DICTIONARY:
			continue
		if str(room.get("mode", "")) != mode or bool(room.get("closed", false)):
			continue
		var count := _name_count(room.get("names", []))
		if count < 1 or count >= SLOTS:
			continue
		var opened := float(room.get("opened", 0.0))
		if count > best_count or (count == best_count and (best.is_empty() or opened < best_opened)):
			best = room
			best_count = count
			best_opened = opened
	return best


func _room_by_id(rooms: Array, id: String) -> Dictionary:
	for room in rooms:
		if typeof(room) == TYPE_DICTIONARY and str(room.get("id", "")) == id:
			return room
	return {}


func _replace_room(rooms: Array, room: Dictionary) -> void:
	var id := str(room.get("id", ""))
	for index in rooms.size():
		var other = rooms[index]
		if typeof(other) == TYPE_DICTIONARY and str(other.get("id", "")) == id:
			rooms[index] = room
			return
	rooms.append(room)


func _queue_has_name(names: Array, person: String) -> bool:
	var key := _queue_name_key(person)
	for raw in names:
		if _queue_name_key(str(raw)) == key:
			return true
	return false


func _name_count(names) -> int:
	if names is Array:
		return names.size()
	return 0


func _queue_name_key(raw: String) -> String:
	return raw.strip_edges().to_lower()


func _read_queue_rooms() -> Array:
	if OS.has_feature("web") and Account.has_method("web_read"):
		var text := str(Account.web_read(Account.WEB_QUEUES))
		if text != "":
			return _parse_queue_payload(text)
	return _read_queue_file()


func _read_queue_file() -> Array:
	if not FileAccess.file_exists(QUEUE_PATH):
		return []
	var file := FileAccess.open(QUEUE_PATH, FileAccess.READ)
	if file == null:
		return []
	var text := file.get_as_text()
	file.close()
	return _parse_queue_payload(text)


func _parse_queue_payload(text: String) -> Array:
	var parsed = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return []
	var raw = parsed.get("rooms", [])
	if raw is Array:
		return raw
	return []


func _fresh_rooms(rooms: Array) -> Array:
	var now := float(Time.get_unix_time_from_system())
	var kept: Array = []
	for room in rooms:
		if typeof(room) != TYPE_DICTIONARY:
			continue
		if now - float(room.get("touch", 0.0)) > QUEUE_STALE:
			continue
		kept.append(room)
	return kept


# A remote queue file is merged with this browser's rooms. Replacing the file
# would drop the local room whenever the other browser wrote first.
func absorb_queue_document(body: String) -> String:
	var incoming := _parse_queue_payload(body)
	var by := {}
	var order: Array[String] = []
	for room in _read_queue_rooms():
		if typeof(room) == TYPE_DICTIONARY:
			_put_queue_room(by, order, (room as Dictionary).duplicate(true))
	for room in incoming:
		if typeof(room) == TYPE_DICTIONARY:
			_put_queue_room(by, order, (room as Dictionary).duplicate(true))
	var now := float(Time.get_unix_time_from_system())
	var out: Array = []
	for id in order:
		var room: Dictionary = by[id]
		if now - float(room.get("touch", 0.0)) > QUEUE_STALE:
			continue
		out.append(room)
	return JSON.stringify({"rooms": out})


func _store_rooms(rooms: Array, drop_id: String = "", drop_who: String = "", ping: bool = false) -> void:
	var by := {}
	var order: Array[String] = []
	for room in _read_queue_rooms():
		_put_queue_room(by, order, room)
	for room in rooms:
		_put_queue_room(by, order, room)
	var now := float(Time.get_unix_time_from_system())
	var drop_key := _queue_name_key(drop_who)
	var out: Array = []
	for id in order:
		var room: Dictionary = by[id]
		if now - float(room.get("touch", 0.0)) > QUEUE_STALE:
			continue
		if drop_id != "" and id == drop_id and drop_who == "*":
			continue
		if drop_id != "" and id == drop_id and drop_key != "":
			var names: Array = []
			var raw_names = room.get("names", [])
			if raw_names is Array:
				for raw in raw_names:
					if _queue_name_key(str(raw)) == drop_key:
						continue
					names.append(str(raw))
			if names.is_empty():
				continue
			room["names"] = names
		out.append(room)
	var payload := JSON.stringify({"rooms": out})
	if Account.has_method("web_write"):
		Account.web_write(Account.WEB_QUEUES, payload)
	var file := FileAccess.open(QUEUE_PATH, FileAccess.WRITE)
	if file != null:
		file.store_string(payload)
		file.close()
	if Account.has_method("flush_storage"):
		Account.flush_storage()
	if ping and Account.has_method("announce"):
		Account.announce("queue")


# The leaving leader keeps the rolled map and the seats already dealt.
# The next name becomes the queue leader. An empty room is removed.
func _hand_off_queue() -> String:
	var rooms := _fresh_rooms(_read_queue_rooms())
	var mine := _room_by_id(rooms, _queue_id)
	if mine.is_empty():
		_queue_id = ""
		return ""
	var names := _drop_keys(mine.get("names", []), _name_key_set([_queue_self]))
	if names.is_empty():
		_store_rooms(rooms, _queue_id, "*", true)
		_queue_id = ""
		return ""
	var next := str(names[0])
	var left: Array = _keys_of(_name_key_set(mine.get("left", [])))
	if not _queue_has_name(left, _queue_self):
		left.append(_queue_name_key(_queue_self))
	mine["names"] = names
	mine["leader"] = next
	mine["left"] = left
	mine["plan"] = _plan_kept_for(mine.get("plan", []), names)
	mine.erase("back")
	mine["touch"] = float(Time.get_unix_time_from_system())
	_replace_room(rooms, mine)
	_store_rooms(rooms, "", "", true)
	_queue_id = ""
	return next


func _mark_returned(room: Dictionary, who: String) -> void:
	if who == "" or room.is_empty():
		return
	var back: Array = []
	var raw = room.get("back", [])
	if raw is Array:
		back = raw.duplicate()
	if not _queue_has_name(back, who):
		back.append(who)
	room["back"] = back


func _name_key_set(raw) -> Dictionary:
	var keys := {}
	if raw is Array:
		for item in raw:
			var key := _queue_name_key(str(item))
			if key != "":
				keys[key] = true
	elif raw is Dictionary:
		for item in raw.keys():
			var key := _queue_name_key(str(item))
			if key != "":
				keys[key] = true
	return keys


func _keys_of(keys: Dictionary) -> Array:
	var names: Array = []
	for key in keys.keys():
		names.append(str(key))
	return names


func _drop_keys(raw, blocked: Dictionary) -> Array:
	var names: Array = []
	if not (raw is Array):
		return names
	for item in raw:
		var who := str(item)
		var key := _queue_name_key(who)
		if key == "" or blocked.has(key) or _queue_has_name(names, who):
			continue
		names.append(who)
	return names


func _drop_left(raw, room: Dictionary) -> Array:
	return _drop_keys(raw, _name_key_set(room.get("left", [])))


func _name_is_left(room: Dictionary, who: String) -> bool:
	return _name_key_set(room.get("left", [])).has(_queue_name_key(who))


func _seated_teams(raw) -> Dictionary:
	var seated := {}
	if not (raw is Array):
		return seated
	for entry in raw:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var who := str(entry.get("name", ""))
		if who == "":
			continue
		seated[_queue_name_key(who)] = clampi(int(entry.get("team", 0)), 0, 2)
	return seated


func _plan_kept_for(raw, names: Array) -> Array:
	var kept: Array = []
	if not (raw is Array):
		return kept
	for entry in raw:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var who := str(entry.get("name", ""))
		if who == "" or not _queue_has_name(names, who):
			continue
		kept.append({
			"name": who,
			"team": clampi(int(entry.get("team", 0)), 0, 2),
			"slot": int(entry.get("slot", kept.size())),
		})
	return kept


# The named player drives one cart. A teammate who failed to load stays a
# puppet and must not take the keyboard or the orbit camera.
func _claim_local_driver() -> void:
	if _queue_self == "":
		_queue_self = _queue_identity()
	var chosen = null
	if _queue_self != "":
		for fighter in _fighters:
			if _queue_name_key(str(fighter.display_name)) == _queue_name_key(_queue_self):
				chosen = fighter
				break
	if chosen == null:
		for fighter in _fighters:
			if not bool(fighter.bot) and not bool(fighter.party_remote):
				chosen = fighter
				break
	if chosen == null:
		return
	var used := {1: true}
	for fighter in _fighters:
		var cart = fighter.cart
		if cart == null or not is_instance_valid(cart):
			continue
		if fighter == chosen:
			if not bool(fighter.alive):
				cart.play_driver = false
				cart.party_remote = false
				fighter.party_remote = false
				continue
			fighter.party_remote = false
			fighter.bot = false
			cart.party_remote = false
			cart.play_driver = true
			cart.owner_id = 1
			cart.collision_layer = 1
			cart.collision_mask = 1
			cart.set_physics_process(true)
			cart.set_process(true)
			_attach_tools(cart, false)
			continue
		cart.play_driver = false
		if bool(fighter.party_remote):
			cart.collision_layer = 1
			cart.collision_mask = 0
		var cam := cart.get_node_or_null("Camera3D") as Camera3D
		if cam == null:
			cam = cart.get_node_or_null("basecart/Camera3D") as Camera3D
		if cam:
			cam.current = false
		var owner := int(cart.owner_id)
		if owner == 1 or used.has(owner):
			var next := -1
			while used.has(next):
				next -= 1
			owner = next
			cart.owner_id = owner
		used[owner] = true
	_puppet_shared_bots()


func _ensure_drive_camera() -> void:
	var local = _local()
	if local == null or local.cart == null or not is_instance_valid(local.cart):
		return
	if not local.cart.has_method("wake_drive_camera"):
		return
	var camera := local.cart.get_node_or_null("Camera3D") as Camera3D
	if camera == null:
		camera = local.cart.get_node_or_null("basecart/Camera3D") as Camera3D
	if camera == null or not camera.current:
		local.cart.call("wake_drive_camera")


func _put_queue_room(by: Dictionary, order: Array[String], room) -> void:
	if typeof(room) != TYPE_DICTIONARY:
		return
	var id := str(room.get("id", ""))
	if id == "":
		return
	if by.has(id):
		var prior: Dictionary = by[id]
		var incoming_names: Array = []
		var raw_in = room.get("names", [])
		if raw_in is Array:
			incoming_names = raw_in
		var left := _name_key_set(prior.get("left", []))
		for key in _name_key_set(room.get("left", [])).keys():
			left[key] = true
		for key in _name_key_set(room.get("back", [])).keys():
			left.erase(key)
		var names: Array = []
		var seen := {}
		for list in [prior.get("names", []), incoming_names]:
			if not (list is Array):
				continue
			for raw in list:
				var key := _queue_name_key(str(raw))
				if key == "" or seen.has(key) or left.has(key):
					continue
				seen[key] = true
				names.append(str(raw))
		room["names"] = names
		room["left"] = _keys_of(left)
		room.erase("back")
		if bool(prior.get("closed", false)):
			room["closed"] = true
		if str(room.get("map", "")) == "":
			room["map"] = str(prior.get("map", ""))
		if float(room.get("opened", 0.0)) <= 0.0:
			room["opened"] = float(prior.get("opened", 0.0))
		var prior_lead := str(prior.get("leader", ""))
		var next_lead := str(room.get("leader", ""))
		if prior_lead != "" and _queue_has_name(names, prior_lead) and _queue_has_name(incoming_names, prior_lead):
			room["leader"] = prior_lead
		elif next_lead != "" and _queue_has_name(names, next_lead):
			room["leader"] = next_lead
		elif prior_lead != "" and _queue_has_name(names, prior_lead):
			room["leader"] = prior_lead
		elif not names.is_empty():
			room["leader"] = str(names[0])
		if bool(prior.get("go", false)):
			room["go"] = true
		var room_plan = room.get("plan", [])
		var prior_plan = prior.get("plan", [])
		var room_has := false
		if room_plan is Array and not (room_plan as Array).is_empty():
			room_has = true
		if not room_has and prior_plan is Array:
			room["plan"] = prior_plan
		room["plan"] = _plan_kept_for(room.get("plan", []), names)
		if not room.has("rolls") and prior.has("rolls"):
			room["rolls"] = prior.get("rolls", [])
		if not room.has("bots") and prior.has("bots"):
			room["bots"] = prior.get("bots", false)
	else:
		order.append(id)
		var left_keys := _name_key_set(room.get("left", []))
		for key in _name_key_set(room.get("back", [])).keys():
			left_keys.erase(key)
		room["names"] = _drop_keys(room.get("names", []), left_keys)
		room["left"] = _keys_of(left_keys)
		room["plan"] = _plan_kept_for(room.get("plan", []), room.get("names", []))
		room.erase("back")
	by[id] = room


func cached_scene(path: String) -> PackedScene:
	return _packed_cache.get(path) as PackedScene


# Another player in this room. Their preload holds the lobby until it finishes.
func hold_room_for(id: String) -> void:
	if id == "":
		return
	_peer_loads[id] = false
	if _room_map != "":
		_request_preload(_room_map)
	show_loading()


func release_room_load(id: String) -> void:
	if not _peer_loads.has(id):
		return
	_peer_loads[id] = true


func is_queued() -> bool:
	return _queued


func queue_mode() -> String:
	return _queue_mode if _queued else ""


func queue_seconds() -> float:
	return _queue_time


func queue_players() -> int:
	return _queue_players


func queue_map_name() -> String:
	if not _queued or _queue_mode == "lobby":
		return ""
	return _map_title(_room_map)


func queue_leader() -> String:
	return _queue_leader if _queued else 0


func lobby_map() -> String:
	return _lobby_map


func lobby_team() -> int:
	return _lobby_team


func i_choose_lobby() -> bool:
	if not Account.has_method("party_leader_name") or not Account.has_method("i_lead_party"):
		return true
	var lead := str(Account.party_leader_name())
	if lead == "":
		return true
	return bool(Account.i_lead_party())


func assigned_team() -> int:
	if not _party_plan.is_empty():
		var slot := _local_slot()
		if slot >= 0 and slot < _party_plan.size():
			var entry = _party_plan[slot]
			if typeof(entry) == TYPE_DICTIONARY:
				return clampi(int(entry.get("team", 0)), 0, 2)
		return -1
	if _queue_mode == "lobby" or _round_mode == "lobby":
		return clampi(_lobby_team, 0, 2)
	return -1


func lobby_bots() -> bool:
	return _lobby_bots


func lobby_team_count(team: int) -> int:
	var count := 0
	var saw := false
	for entry in _party_plan:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		saw = true
		if int(entry.get("team", -1)) == team:
			count += 1
	if saw:
		return count
	if team == clampi(_lobby_team, 0, 2) and (_queue_mode == "lobby" or _round_mode == "lobby"):
		return 1
	return 0


# Humans only block a fourth player. Bots occupy the seats that are still open.
func lobby_seat_count(team: int) -> int:
	if team < 0 or team > 2:
		return 0
	if _lobby_bots:
		return 3
	return lobby_team_count(team)


func set_lobby_map(path: String) -> void:
	if not i_choose_lobby():
		return
	var known := false
	for entry in MAP_PATHS:
		if entry == path:
			known = true
	if not known:
		return
	_lobby_map = path
	if _queue_mode != "lobby":
		return
	_room_map = path
	var ready: bool = _packed_cache.has(path) or _preload_failed.has(path)
	_peer_loads["local"] = ready
	_request_preload(path)
	if _i_am_queue_leader():
		_publish_lobby_room()


func set_lobby_team(team: int) -> bool:
	if not i_choose_lobby():
		return false
	if team < 0 or team > 2:
		return false
	if team != _lobby_team and lobby_team_count(team) >= 3:
		return false
	_lobby_team = team
	if _queued and _queue_mode == "lobby" and _i_am_queue_leader():
		_publish_lobby_room()
	return true


func set_lobby_bots(on: bool) -> void:
	if not i_choose_lobby():
		return
	_lobby_bots = on
	if _queued and _queue_mode == "lobby" and _i_am_queue_leader():
		_publish_lobby_room()


func driving_round() -> bool:
	return _phase != PHASE_NONE


func waiting_for_map() -> bool:
	return _wait_map


func _ready() -> void:
	_apply_game_font()
	if not get_tree().node_added.is_connected(_keep_ground_textures):
		get_tree().node_added.connect(_keep_ground_textures)


# Terrain3D drops the source files in its own _ready. This runs earlier, while
# the albedo textures are still on the assets, and keeps a copy for ground paste.
func _keep_ground_textures(node: Node) -> void:
	if not (node is Terrain3D):
		return
	# Terrain3D turns physics on in ENTER_TREE, before this signal. That first
	# tick prints the clipmap error and then freezes LODs when no camera exists
	# yet. Park it now; the deferred pass turns it back on once a target exists.
	if not Engine.is_editor_hint():
		node.set_physics_process(false)
	_hold_terrain_lod.call_deferred(node)
	var assets = node.get("assets")
	var count := 0
	if assets != null and assets.has_method("get_texture_count"):
		count = int(assets.call("get_texture_count"))
	for tex_id in count:
		_terrain_album(node, tex_id)


func _hold_terrain_lod(node: Node) -> void:
	if Engine.is_editor_hint() or not is_instance_valid(node) or not (node is Terrain3D):
		return
	var existing = node.get("clipmap_target")
	if existing is Node and is_instance_valid(existing):
		node.set_physics_process(true)
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		node.set_physics_process(false)
		return
	if node.has_method("set_camera"):
		node.call("set_camera", cam)
	node.set("clipmap_target", cam)
	node.set_physics_process(true)


func floor_height(at: Vector3, body_y: float) -> float:
	var scene := get_tree().current_scene
	if scene == null:
		return NAN
	return _sample_floor(scene, at, body_y)


func take_notice() -> String:
	var text := _notice
	_notice = ""
	return text


func _process(delta: float) -> void:
	delta = minf(delta, 0.1)
	if Account.has_method("service"):
		Account.service(delta)
	if Account.has_method("consume_queue_nudge") and bool(Account.consume_queue_nudge()):
		_queue_poll = 0.0
		_party_watch = 0.0
	_party_watch -= delta
	if _party_watch <= 0.0:
		_party_watch = 0.5
		_watch_party_pull()
	_tick_load_dots(delta)
	_poll_room_load()
	if _queued:
		if _queue_mode == "lobby" and _i_am_queue_leader():
			_lobby_publish -= delta
			if _lobby_publish <= 0.0:
				_lobby_publish = 1.0
				_publish_lobby_room()
		else:
			_poll_shared_queue(delta)
		if _queue_mode != "lobby":
			if _queue_opened > 0.0:
				_queue_time = float(Time.get_unix_time_from_system()) - _queue_opened
			else:
				_queue_time += delta
		var fill_ready: bool = _queue_mode == "normal" and _queue_time >= NORMAL_FILL_SECONDS and (_i_am_queue_leader() or _local_is_seated())
		if _party_go:
			fill_ready = true
		if _launch_when_ready or fill_ready:
			_launch()
		return
	if _wait_map:
		_try_boot()
		return
	if _phase == PHASE_NONE:
		return
	_tick(delta)


func _physics_process(delta: float) -> void:
	if _phase == PHASE_NONE or _phase == PHASE_TALLY:
		return



func _unhandled_input(event: InputEvent) -> void:
	if _phase == PHASE_NONE or _phase == PHASE_INTRO or _phase == PHASE_TALLY:
		return
	if not (event is InputEventKey):
		return
	var key := event as InputEventKey
	if not key.pressed or key.echo:
		return
	var local = _local()
	if local == null:
		return
	if not bool(local.alive):
		if Controls.is_action_key(key.keycode) and _dead_cam_open():
			_cycle_dead_cam(local)
			get_viewport().set_input_as_handled()
		return
	if Controls.is_whistle_key(key.keycode):
		if int(local.team) == 1:
			_try_whistle(local)
		get_viewport().set_input_as_handled()
		return
	if not Controls.is_action_key(key.keycode):
		return
	if local.team == 1:
		_hider_action(local)
	elif local.team == 2:
		_ghost_action(local)
	else:
		_try_fire(local)
	get_viewport().set_input_as_handled()


# Normal and ranked each roll one of the three maps. Every map has the same chance.
# The leader's roll is what the room keeps, so everyone else preloads the same scene.
func pick_map_path() -> String:
	if MAP_PATHS.is_empty():
		return ""
	# Reseed from the clock. A browser page was repeating the same first roll.
	randomize()
	return MAP_PATHS[randi_range(0, MAP_PATHS.size() - 1)]


func _map_is_known(path: String) -> bool:
	if path == "":
		return false
	for entry in MAP_PATHS:
		if entry == path:
			return true
	return false


func _map_title(path: String) -> String:
	if path.ends_with("thecalderaofchickenlittle.tscn"):
		return "The Caldera"
	if path.ends_with("the_silicon_underground.tscn"):
		return "Silicon"
	if path.ends_with("nitro_city.tscn"):
		return "Nitro City"
	return ""


func _claim_room_map() -> void:
	if _room_map == "":
		_room_map = pick_map_path()
	if not _peer_loads.has("local"):
		_peer_loads["local"] = false


func _request_preload(path: String) -> void:
	if path == "" or _packed_cache.has(path) or _inflight.has(path) or _preload_failed.has(path):
		return
	# A browser export has no worker threads. A threaded request stays in
	# progress and the loading box never leaves. The map is read on the main
	# thread after the popup or the loading box has been drawn.
	# Opening a custom lobby must not read the map yet, or the popup never appears.
	if OS.has_feature("web"):
		if _queue_mode == "lobby" and not _launch_when_ready and not _party_go:
			return
		_inflight.append(path)
		if _web_hold < 2:
			_web_hold = 2
		return
	var subthreads := OS.has_feature("threads")
	var err := ResourceLoader.load_threaded_request(path, "", subthreads)
	if err == OK:
		_inflight.append(path)
		return
	var status := ResourceLoader.load_threaded_get_status(path)
	if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS or status == ResourceLoader.THREAD_LOAD_LOADED:
		_inflight.append(path)
		return
	var packed := load(path) as PackedScene
	if packed != null:
		_packed_cache[path] = packed
	else:
		_preload_failed[path] = true


func _poll_room_load() -> void:
	if _inflight.is_empty():
		_refresh_load_gate()
		return
	if OS.has_feature("web"):
		if _web_hold > 0:
			_web_hold -= 1
			return
		var pending: PackedStringArray = _inflight.duplicate()
		_inflight = PackedStringArray()
		for path in pending:
			var packed := load(path) as PackedScene
			if packed != null:
				_packed_cache[path] = packed
			else:
				_preload_failed[path] = true
		_refresh_load_gate()
		return
	var still := PackedStringArray()
	for path in _inflight:
		var status := ResourceLoader.load_threaded_get_status(path)
		if status == ResourceLoader.THREAD_LOAD_LOADED:
			var packed := ResourceLoader.load_threaded_get(path) as PackedScene
			if packed != null:
				_packed_cache[path] = packed
			else:
				_preload_failed[path] = true
		elif status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			still.append(path)
		elif status == ResourceLoader.THREAD_LOAD_FAILED or status == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
			_preload_failed[path] = true
	_inflight = still
	_refresh_load_gate()


func _refresh_load_gate() -> void:
	var mine := _room_map != "" and (_packed_cache.has(_room_map) or _preload_failed.has(_room_map))
	if mine and _peer_loads.has("local"):
		_peer_loads["local"] = true
	if _queued and not _launch_when_ready and _queue_time < NORMAL_FILL_SECONDS and _room_loads_done():
		hide_loading()


func _room_loads_done() -> bool:
	if _room_map == "":
		return false
	if not _packed_cache.has(_room_map) and not _preload_failed.has(_room_map):
		return false
	for done in _peer_loads.values():
		if not bool(done):
			return false
	return true


func _launch() -> void:
	if _queued and not _local_is_seated():
		return
	if _room_map == "":
		_claim_room_map()
	# The lobby map is chosen before Start. On the web that file is read only once the leader starts, so the launch itself asks for it.
	_request_preload(_room_map)
	if _preload_failed.has(_room_map) and not _packed_cache.has(_room_map):
		_abandon_map_load()
		return
	if not _room_loads_done():
		show_loading()
		return
	_launch_map(_room_map)


func _abandon_map_load() -> void:
	_leave_shared_queue()
	var failed := _room_map
	if failed != "":
		_preload_failed.erase(failed)
	_queue_opened = 0.0
	_queued = false
	_launch_when_ready = false
	_queue_mode = ""
	_queue_time = 0.0
	_queue_players = 0
	_room_map = ""
	_peer_loads.clear()
	_wait_map = false
	_round_mode = ""
	_map_path = ""
	_notice = "The map could not load"
	hide_loading()


func _launch_map(path: String) -> void:
	if _wait_map or path == "":
		return
	_close_shared_room()
	if Account.has_method("release_party"):
		Account.release_party()
	_launch_when_ready = false
	_queued = false
	_queue_players = SLOTS
	_round_mode = _queue_mode
	if _round_mode != "lobby":
		_planned_seats.clear()
	elif _planned_seats.is_empty() and _party_plan.is_empty():
		_planned_seats = _plan_lobby_seats()
	_queue_mode = ""
	_wait_map = true
	_map_path = path
	show_loading()
	_commit_map_change.call_deferred()


func _commit_map_change() -> void:
	await get_tree().process_frame
	if _map_path == "":
		hide_loading()
		return
	var packed: PackedScene = _packed_cache.get(_map_path) as PackedScene
	if packed != null:
		var got := str(packed.resource_path)
		if got != "" and got != _map_path:
			packed = null
	var err := ERR_CANT_OPEN
	if packed != null:
		err = get_tree().change_scene_to_packed(packed)
	else:
		err = get_tree().change_scene_to_file(_map_path)
	if err != OK:
		_wait_map = false
		_round_mode = ""
		_map_path = ""
		_notice = "The map could not load"
		hide_loading()


func show_loading() -> void:
	_ensure_loading()
	_loading.visible = true


func hide_loading() -> void:
	if _loading != null and is_instance_valid(_loading):
		_loading.visible = false


func _ensure_loading() -> void:
	if _loading != null and is_instance_valid(_loading):
		return
	var layer := CanvasLayer.new()
	layer.name = "LoadingPopup"
	layer.layer = 100
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(layer)
	var root := Control.new()
	root.name = "Root"
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(root)
	var box := TextureRect.new()
	box.name = "GreenBox"
	box.texture = load("res://ArtandUI/greenlongbox.png")
	box.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	box.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	box.anchor_left = 0.5
	box.anchor_top = 0.5
	box.anchor_right = 0.5
	box.anchor_bottom = 0.5
	box.offset_left = -390.0
	box.offset_top = -140.0
	box.offset_right = 390.0
	box.offset_bottom = 140.0
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(box)
	var label := Label.new()
	label.name = "Word"
	label.text = "Loading."
	label.set_anchors_preset(Control.PRESET_FULL_RECT)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_use_game_font(label)
	label.add_theme_font_size_override("font_size", 48)
	label.add_theme_color_override("font_color", Color(0.03, 0.1, 0.03))
	box.add_child(label)
	_load_label = label
	_loading = layer


func _tick_load_dots(delta: float) -> void:
	if _loading == null or not is_instance_valid(_loading) or not _loading.visible:
		return
	if _load_label == null or not is_instance_valid(_load_label):
		return
	_dot_time += delta
	if _dot_time < 0.35:
		return
	_dot_time = 0.0
	_dot_count = (_dot_count % 3) + 1
	var dots := "."
	if _dot_count == 2:
		dots = ".."
	elif _dot_count == 3:
		dots = "..."
	_load_label.text = "Loading" + dots


# A shared plan seats every human on the team they were given. A solo normal
# round still shuffles three of each role.
func _seat_roles() -> Array[int]:
	if not _party_plan.is_empty():
		return _roles_from_party()
	if _round_mode == "lobby":
		if _planned_seats.is_empty():
			return _plan_lobby_seats()
		var saved: Array[int] = []
		saved.assign(_planned_seats)
		return saved
	var roles: Array[int] = [0, 0, 0, 1, 1, 1, 2, 2, 2]
	roles.shuffle()
	return roles


func _bots_fill_seats() -> bool:
	if _round_mode == "lobby":
		return _room_bots
	if _queue_mode == "lobby":
		return _lobby_bots
	return true


func _roles_from_party() -> Array[int]:
	var roles: Array[int] = []
	var counts: Array[int] = [0, 0, 0]
	for entry in _party_plan:
		if typeof(entry) != TYPE_DICTIONARY or roles.size() >= SLOTS:
			continue
		var team := clampi(int(entry.get("team", 0)), 0, 2)
		roles.append(team)
		counts[team] += 1
	if not _bots_fill_seats():
		return roles
	for team in 3:
		while counts[team] < 3 and roles.size() < SLOTS:
			roles.append(int(team))
			counts[team] += 1
	return roles


# The local player keeps the picked team. With bots on, the open seats fill
# one layer at a time so the teams stay even.
func _plan_lobby_seats() -> Array[int]:
	var seats: Array[int] = [clampi(_lobby_team, 0, 2)]
	if not _lobby_bots:
		return seats
	var counts: Array = [0, 0, 0]
	counts[seats[0]] = 1
	var waiting: Array = []
	var waiting_floor := 0
	while seats.size() < SLOTS:
		var floor := _lowest_open_count(counts)
		if waiting_floor != floor:
			waiting.clear()
			waiting_floor = floor
		var team := 0
		if not waiting.is_empty():
			team = int(waiting.pop_front())
		else:
			var options := _teams_at_count(counts, floor)
			if options.is_empty():
				break
			if options.size() == 1:
				team = int(options[0])
			else:
				team = int(options[randi() % options.size()])
				_queue_rest_of_layer(counts, waiting, team, floor)
		counts[team] = int(counts[team]) + 1
		seats.append(team)
	return seats


func _try_boot() -> void:
	var scene := get_tree().current_scene
	if scene == null or not scene.is_node_ready():
		return
	if str(scene.scene_file_path) != _map_path and not _scene_name_is_map(scene):
		return
	_boot(scene)


# A packed scene change can leave the file path empty. The root name still
# identifies the three maps, so the round can boot.
func _scene_name_is_map(scene: Node) -> bool:
	var title := str(scene.name)
	if _map_path.ends_with("thecalderaofchickenlittle.tscn"):
		return title == "The Caldera of Chicken Little"
	if _map_path.ends_with("the_silicon_underground.tscn"):
		return title == "The Silicon Underground"
	if _map_path.ends_with("nitro_city.tscn"):
		return title == "Nitro City"
	return false


# Compatibility on the web does not pick up the Silicon sky the way the
# editor does. A cool fill brings the underground closer to that darkness.
func _brighten_web_silicon(scene: Node) -> void:
	if not OS.has_feature("web"):
		return
	if str(scene.name) != "The Silicon Underground":
		return
	var world := scene.get_node_or_null("WorldEnvironment") as WorldEnvironment
	if world != null and world.environment != null:
		var env := world.environment.duplicate() as Environment
		if env != null:
			env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
			env.ambient_light_color = Color(0.46, 0.52, 0.66)
			env.ambient_light_energy = 0.42
			world.environment = env
	var sun := scene.get_node_or_null("DirectionalLight3D") as DirectionalLight3D
	if sun != null:
		sun.light_energy = 0.34


func _boot(scene: Node) -> void:
	var marks := _markers(scene)
	if marks.is_empty():
		_wait_map = false
		_notice = "This map has no spawn points yet"
		hide_loading()
		get_tree().change_scene_to_file("res://client.tscn")
		return
	_brighten_web_silicon(scene)
	_wait_map = false
	_winner_team = -1
	_wp_done = false
	_action_held = false
	_spectate = null
	_dead_cam_on = false
	_fighters.clear()
	_paint_sent.clear()
	_body_sent.clear()
	_puppet_follow = false
	_paint_resend = 0
	_phase = PHASE_INTRO
	_time_left = COUNT_SECONDS
	_hunter_guard = 0.0
	_boot_at = float(Time.get_unix_time_from_system())
	_seen_hits.clear()
	_seen_loads.clear()
	_clock_at = 0.0
	_clock_heard = 0.0
	_clock_send = 0.0
	_load_send = 0.0
	_hit_serial = 0
	_applying_remote = false
	_match_round = ""
	if _party_plan.size() >= 2 and _i_lead_match() and DisplayServer.get_name() != "headless":
		_match_round = "%d" % int(_boot_at * 1000.0)
		if Account.has_method("open_match"):
			Account.open_match(_match_round)
	_layer_key = -1
	_layer_pending = -1
	_layer_wait = 0.0
	_grass_on = true
	_lava_open = -1.0
	_lava_viewer_y = -100000.0
	_drop_bot_terrain()
	_chamber_ready = false
	_chamber_ok = false
	_chamber_drift = 0.0
	_ridge_ready = false
	_ridge_reach = 280.0
	process_physics_priority = 10

	var stale: Array[Node] = []
	for child in scene.get_children():
		if child is CharacterBody3D:
			stale.append(child)
	for child in stale:
		var cam := child.get_node_or_null("Camera3D") as Camera3D
		if cam:
			cam.current = false
		child.set("play_driver", false)
		child.set("drive_locked", true)
		child.queue_free()

	var roles: Array[int] = _seat_roles()
	var pools := _role_spawn_pools(marks)
	var team_used: Array[int] = [0, 0, 0]
	var bot_index := 0
	var local_slot := _local_slot()
	var gather_marker := _gather_marker(scene, marks)
	var web_caldera: bool = OS.has_feature("web") and str(scene.name) == "The Caldera of Chicken Little"
	for slot in roles.size():
		var team_id: int = int(roles[slot])
		var marker: Node3D = marks[slot % marks.size()]
		var lap := int(slot / float(marks.size()))
		if not pools.is_empty():
			var pool: Array = pools[team_id]
			var index: int = team_used[team_id]
			team_used[team_id] = index + 1
			marker = pool[index % pool.size()] as Node3D
			lap = int(index / float(pool.size()))
		var gather := false
		if web_caldera and team_id == 1:
			gather = true
		if gather:
			marker = gather_marker
			lap = slot
		var seat_name := ""
		if slot < _party_plan.size():
			var entry = _party_plan[slot]
			if typeof(entry) == TYPE_DICTIONARY:
				seat_name = str(entry.get("name", ""))
		var remote := seat_name != "" and _queue_name_key(seat_name) != _queue_name_key(_queue_self)
		var mine := local_slot >= 0 and slot == local_slot and not remote
		var cart: Variant = _CartScene.instantiate()
		cart.name = "MatchCart%d" % slot
		cart.team = team_id
		cart.play_driver = mine
		cart.party_remote = remote
		cart.drive_locked = true
		cart.owner_id = 1 if mine else -(slot + 1)
		scene.add_child(cart)
		cart.global_position = _spawn_position(scene, marker, lap, gather)
		_face_marker(cart, marker)
		if remote:
			# Same layer as the driver so the carts bump. Mask 0 keeps this
			# pose-driven body from running its own slide.
			cart.collision_layer = 1
			cart.collision_mask = 0
		else:
			cart.collision_layer = 1
			cart.collision_mask = 1
		cart.floor_max_angle = deg_to_rad(55.0)
		cart.floor_snap_length = 0.35
		cart.up_direction = Vector3.UP
		if cart.has_method("stay_upright"):
			cart.call("stay_upright")

		var fighter := Fighter.new()
		fighter.cart = cart
		fighter.team = team_id
		fighter.bot = not mine and not remote
		fighter.party_remote = remote
		fighter.home = cart.global_position
		fighter.last_pos = cart.global_position
		fighter.ledge_pos = cart.global_position
		fighter.has_ledge = true
		fighter.points_left = 5 if fighter.team == 0 else 0
		if mine:
			if _queue_self != "":
				fighter.display_name = _queue_self
			else:
				fighter.display_name = Account.display_name()
		elif remote:
			fighter.display_name = seat_name
		else:
			fighter.display_name = BOT_NAMES[bot_index % BOT_NAMES.size()]
			bot_index += 1
			fighter.brain = _BotBrain.new()
			fighter.brain.setup(fighter.team, fighter.home)
		_fighters.append(fighter)
		if fighter.bot and int(fighter.team) == 0:
			_roll_stats(fighter)
			fighter.stats_rolled = true
			if cart.has_method("apply_loadout"):
				cart.call("apply_loadout", int(fighter.defense), int(fighter.speed))
		if fighter.bot and (int(fighter.team) == 0 or int(fighter.team) == 2):
			_attach_tools(cart, false, false)
		elif mine:
			_attach_tools(cart, false)

	_claim_local_driver()
	var player = _local()
	var driver: Node3D = null
	if player != null:
		driver = player.cart as Node3D

	_focus = Vector3.ZERO
	for marker in marks:
		_focus += marker.global_position
	_focus /= float(marks.size())
	_intro_spin = 0.4
	_intro_cam = Camera3D.new()
	_intro_cam.name = "IntroCamera"
	_intro_cam.fov = 60.0
	_intro_cam.near = 0.05
	_intro_cam.far = 4500.0
	scene.add_child(_intro_cam)
	_place_intro()
	_intro_cam.current = true
	_arm_terrain(scene, driver)
	_aim_intro_clipmap(scene)
	_spawn_lava_glow(scene)
	_spawn_caldera_dressing(scene)
	_build_hud()
	hide_loading()
	_send_clock()


func _tick(delta: float) -> void:
	_sync_party_poses(delta)
	_pull_shared_match()
	_fit_caldera_layers(delta)
	_refresh_lava_window()
	if _dressing != null and is_instance_valid(_dressing):
		_dressing.call("tick", delta, _phase, _time_left)
	_time_left -= delta
	_cool_fighters(delta)
	_move_tracers(delta)
	if _phase == PHASE_INTRO or _phase == PHASE_PLAN or _phase == PHASE_TO_HUNT or _phase == PHASE_HUNT:
		_tick_web_dress()
	if _phase == PHASE_INTRO:
		if not _scene_is_caldera():
			_intro_spin += delta * 0.55
		_place_intro()
		_tick_bot_builds(delta)
		if not _shared_follow() and _time_left <= 0.0:
			_finish_intro()
	elif _phase == PHASE_PLAN:
		_tick_motion(delta)
		_tick_records()
		_tick_hider_bots(delta)
		_tick_web_ghost_plants(delta)
		_tick_bot_builds(delta)
		_tick_dig_tools()
		_tick_triggers()
		if not _shared_follow() and _time_left <= 0.0:
			_lock_everyone()
			_start_count(PHASE_TO_HUNT)
	elif _phase == PHASE_TO_HUNT:
		_tick_motion(delta)
		_tick_records()
		_tick_bot_builds(delta)
		if not _shared_follow() and _time_left <= 0.0:
			_begin_hunt()
	elif _phase == PHASE_HUNT:
		if _hunter_guard > 0.0 and not _shared_follow():
			_hunter_guard = maxf(_hunter_guard - delta, 0.0)
		_tick_motion(delta)
		_tick_records()
		_tick_hider_bots(delta)
		_tick_web_ghost_plants(delta)
		_tick_bot_builds(delta)
		_tick_dig_tools()
		_tick_triggers()
		_check_wipe()
		if not _shared_follow() and _winner_team < 0 and _time_left <= 0.0:
			if _alive_on(1) > 0:
				_declare(1)
			else:
				_declare(0)
	elif _phase == PHASE_TO_END:
		# Cars keep accelerating through this countdown. The tally locks them.
		_tick_motion(delta)
		if not _shared_follow() and _time_left <= 0.0:
			_show_tally()
	_publish_shared_clock(delta)
	_publish_loadout(delta)
	_refresh_hud()


func _begin_hunt() -> void:
	_phase = PHASE_HUNT
	_time_left = HUNT_SECONDS
	_hunter_guard = HUNTER_GUARD
	_claim_local_driver()
	_set_drive_locked(false)
	_ensure_drive_camera()
	_send_clock()


func _hunter_guarded(fighter) -> bool:
	return fighter != null and int(fighter.team) == 0 and _hunter_guard > 0.0


func _finish_intro() -> void:
	_restore_play_clipmap()
	if _intro_cam and is_instance_valid(_intro_cam):
		_intro_cam.current = false
		_intro_cam.queue_free()
	_intro_cam = null
	_claim_local_driver()
	_ensure_drive_camera()
	_phase = PHASE_PLAN
	_time_left = PLAN_SECONDS
	_set_drive_locked(false)
	_send_clock()


func _start_count(phase: int) -> void:
	_phase = phase
	_time_left = COUNT_SECONDS
	_send_clock()


func _declare(team: int) -> void:
	if _winner_team >= 0:
		return
	_winner_team = team
	_start_count(PHASE_TO_END)


func _show_tally() -> void:
	_phase = PHASE_TALLY
	_set_drive_locked(true)
	_action_held = false
	_fill_tally()
	if _dim:
		_dim.visible = true
	if _tally:
		_tally.visible = true
	_send_clock()


func _on_back() -> void:
	_clear_round()
	get_tree().change_scene_to_file("res://client.tscn")


func _clear_round() -> void:
	if _shared_lead() and Account.has_method("close_match"):
		Account.close_match()
	_match_round = ""
	_seen_hits.clear()
	_seen_loads.clear()
	_phase = PHASE_NONE
	_party_plan = []
	_party_go = false
	_queue_leader = ""
	_queue_id = ""
	_winner_team = -1
	_time_left = 0.0
	_hunter_guard = 0.0
	_action_held = false
	_spectate = null
	_dead_cam_on = false
	_wp_done = false
	for tracer in _tracers:
		_free_tracer(tracer)
	_tracers.clear()
	for tracer in _beam_pool:
		_free_tracer(tracer)
	_beam_pool.clear()
	if _shot_light and is_instance_valid(_shot_light):
		_shot_light.queue_free()
	_shot_light = null
	_shot_energy = 0.0
	_restore_play_clipmap()
	if _intro_cam and is_instance_valid(_intro_cam):
		_intro_cam.queue_free()
	_intro_cam = null
	_chamber_ready = false
	_chamber_ok = false
	_chamber_drift = 0.0
	_ridge_ready = false
	_ridge_reach = 280.0
	if _hud and is_instance_valid(_hud):
		_hud.queue_free()
	_hud = null
	_clock = null
	_objective = null
	_crosshair = null
	_role_tag = null
	_subtitle = null
	_countdown = null
	_role_callout = null
	_action = null
	_whistle = null
	_map_label = null
	_song_label = null
	_roster = null
	_stats = null
	_stats_body = null
	_stats_toggle = null
	_stats_open = true
	_stats_fold_phase = -1
	_lock_button = null
	_dim = null
	_tally = null
	_tally_title = null
	_tally_wp = null
	_stat_labels.clear()
	_stat_buttons.clear()
	_own_hearts.clear()
	_tally_lines.clear()
	_fighters.clear()
	if _dressing != null and is_instance_valid(_dressing):
		_dressing.queue_free()
	_dressing = null
	_lava_open = -1.0
	_lava_viewer_y = -100000.0
	_drop_bot_terrain()
	_props_ready = false
	_prop_nodes.clear()
	_prop_spots = PackedVector3Array()


func _tick_motion(delta: float) -> void:
	# The leader drives the bots. Followers play the shared poses.
	if _shared_follow():
		return
	for fighter in _fighters:
		if not fighter.bot or not fighter.alive or fighter.brain == null or fighter.cart == null:
			continue
		if not is_instance_valid(fighter.cart) or fighter.cart.drive_locked:
			continue
		var hunting := _phase == PHASE_HUNT or _phase == PHASE_TO_END
		fighter.brain.tick_round(delta, fighter, _fighters, hunting)


func _tick_records() -> void:
	for fighter in _fighters:
		if fighter.cart == null or not is_instance_valid(fighter.cart):
			continue
		var now: Vector3 = fighter.cart.global_position
		var step := Vector2(now.x - fighter.last_pos.x, now.z - fighter.last_pos.z)
		if step.length() < 25.0:
			fighter.distance += step.length()
		fighter.last_pos = now
		if fighter.cart.has_method("placed_block_count"):
			var seen := int(fighter.cart.call("placed_block_count"))
			if seen > fighter.block_seen:
				fighter.blocks += seen - fighter.block_seen
			fighter.block_seen = seen


func _tick_hider_bots(delta: float) -> void:
	if _shared_follow():
		return
	for fighter in _fighters:
		if not fighter.bot or int(fighter.team) != 1 or not bool(fighter.alive):
			continue
		if fighter.cart == null or not is_instance_valid(fighter.cart):
			continue
		var hunter_distance := _nearest_team_gap(fighter, 0)
		var digging: bool = bool(fighter.cart.is_digging())
		var planted: bool = bool(fighter.cart.has_planted())
		if not digging and not planted:
			if _hider_nest_ready(fighter, hunter_distance):
				fighter.panicked = false
				fighter.hide_mark = false
				fighter.hide_step = 0
				fighter.hide_wait = 0.2
				fighter.cart.start_dig()
		elif planted and not bool(fighter.panicked):
			if not bool(fighter.hide_mark):
				_mark_hide_shots(fighter)
			if _phase == PHASE_HUNT and hunter_distance <= LASER_RANGE:
				_try_whistle(fighter)
			if _phase == PHASE_HUNT and _hunter_opened_fire(fighter):
				fighter.cart.panic_hop()
				fighter.panicked = true
				fighter.hide_mark = false
				fighter.hide_step = 0
				fighter.hide_wait = 0.0
			else:
				_cover_hider(fighter, delta)


# One corner triangle, then one body paint, per frame. Web only.
func _tick_web_dress() -> void:
	if not OS.has_feature("web") or _shared_follow():
		return
	for fighter in _fighters:
		if not bool(fighter.bot) or not bool(fighter.alive) or int(fighter.team) != 0:
			continue
		if fighter.cart == null or not is_instance_valid(fighter.cart):
			continue
		var step := int(fighter.dress_step)
		if step >= 4:
			continue
		_web_hunter_corner(fighter, step)
		fighter.dress_step = step + 1
		return
	for fighter in _fighters:
		if not bool(fighter.bot) or not bool(fighter.alive) or int(fighter.team) == 0:
			continue
		if int(fighter.dress_step) >= 1:
			continue
		if fighter.cart == null or not is_instance_valid(fighter.cart):
			continue
		if not _web_paint_body(fighter):
			return
		fighter.dress_step = 1
		return


func _web_paint_body(fighter) -> bool:
	var origin: Vector3 = fighter.cart.global_position
	var picture := _ground_swatch(origin)
	if picture == null or picture.is_empty():
		return false
	_paint_body_and_wheels(fighter.cart, picture)
	return true


func _web_hunter_corner(fighter, step: int) -> void:
	_attach_tools(fighter.cart, false, false)
	var tools = fighter.cart.get_node_or_null("UGCTools")
	if tools == null:
		return
	var span := _deck_span(tools, fighter.cart)
	if span.x < 1 or span.y < 1:
		return
	var col := 0 if step % 2 == 0 else span.x - 1
	var row := 0 if step < 2 else span.y - 1
	var placed = tools.call("place_on_deck", fighter.cart, col, row, 0, _Tools.PLACE_TRI)
	if placed is EditablePrimitive:
		(placed as EditablePrimitive).apply_texture(_solid_swatch(_SPIKE_COLORS[0]))


# Ghost bots plant with the hiders. The first hunt shot nearby sends them out to shoot.
func _tick_web_ghost_plants(_delta: float) -> void:
	if not OS.has_feature("web") or _shared_follow():
		return
	for fighter in _fighters:
		if not bool(fighter.bot) or int(fighter.team) != 2 or not bool(fighter.alive):
			continue
		if bool(fighter.hunt_panic):
			continue
		if fighter.cart == null or not is_instance_valid(fighter.cart):
			continue
		var hunter_distance := _nearest_team_gap(fighter, 0)
		var digging: bool = bool(fighter.cart.is_digging())
		var planted: bool = bool(fighter.cart.has_planted())
		if not digging and not planted:
			if _hider_nest_ready(fighter, hunter_distance):
				fighter.panicked = false
				fighter.cart.start_dig()
		elif planted and not bool(fighter.panicked):
			if not bool(fighter.hide_mark):
				_mark_hide_shots(fighter)
			if _phase == PHASE_HUNT and _hunter_opened_fire(fighter):
				fighter.cart.panic_hop()
				fighter.panicked = true
				fighter.hunt_panic = true
				fighter.hide_mark = false


func _hider_nest_ready(fighter, hunter_distance: float) -> bool:
	if fighter.brain == null or not bool(fighter.brain.nest_set):
		return false
	var on_floor := _cart_grounded(fighter.cart)
	if not on_floor and not feet_on_ground(fighter.cart):
		return false
	var here: Vector3 = fighter.cart.global_position
	if _nest_is_lava(here):
		return false
	var nest_pos: Vector3 = fighter.brain.nest
	var flat := Vector2(here.x - nest_pos.x, here.z - nest_pos.z)
	if flat.length() > HIDE_ARRIVE:
		return false
	# Commit once the pocket is quiet enough to build. A crowded map
	# still plants after a short search, short of a hunter on top of them.
	if hunter_distance >= 32.0:
		return true
	var roam := float(fighter.brain.roam)
	return roam > 8.0 and hunter_distance >= 16.0


func _nearest_team_gap(fighter, team: int) -> float:
	var best := 1000.0
	if fighter == null or fighter.cart == null or not is_instance_valid(fighter.cart):
		return best
	var from_pos: Vector3 = fighter.cart.global_position
	for other in _fighters:
		if other == fighter or not bool(other.alive) or int(other.team) != team:
			continue
		if other.cart == null or not is_instance_valid(other.cart):
			continue
		var to_pos: Vector3 = other.cart.global_position
		if not _BotBrain.shares_floor(_on_silicon(), from_pos.y, to_pos.y, float(_BotBrain.DECK_CHASE)):
			continue
		var distance := from_pos.distance_to(to_pos)
		if distance < best:
			best = distance
	return best


# The snapshot is the shot count when the plant sticks. A later shot inside
# LASER_RANGE is the panic. A hunter who walks into range keeps the count
# they already have until they fire again.
func _mark_hide_shots(fighter) -> void:
	var seen: Dictionary = {}
	for other in _fighters:
		if other == null or int(other.team) != 0 or not bool(other.alive):
			continue
		seen[other.get_instance_id()] = int(other.shots)
	fighter.hide_shots = seen
	fighter.hide_mark = true


func _hunter_opened_fire(fighter) -> bool:
	if fighter == null or fighter.cart == null or not is_instance_valid(fighter.cart):
		return false
	var from_pos: Vector3 = fighter.cart.global_position
	var seen: Dictionary = fighter.hide_shots
	for other in _fighters:
		if other == null or int(other.team) != 0 or not bool(other.alive):
			continue
		if other.cart == null or not is_instance_valid(other.cart):
			continue
		var to_pos: Vector3 = other.cart.global_position
		if not _BotBrain.shares_floor(_on_silicon(), from_pos.y, to_pos.y, float(_BotBrain.DECK_CHASE)):
			continue
		if from_pos.distance_to(to_pos) > LASER_RANGE:
			continue
		var id := int(other.get_instance_id())
		var fired := int(other.shots)
		if not seen.has(id):
			seen[id] = fired
			continue
		if fired > int(seen[id]):
			return true
	return false


func _cover_hider(fighter, delta: float) -> void:
	# Browser carts plant and whistle. They do not build a deck of shapes.
	if OS.has_feature("web"):
		fighter.hide_step = -1
		return
	if int(fighter.hide_step) < 0:
		return
	fighter.hide_wait = float(fighter.hide_wait) - delta
	if float(fighter.hide_wait) > 0.0:
		return
	var tools = fighter.cart.get_node_or_null("UGCTools")
	if tools == null:
		fighter.hide_wait = 0.5
		return
	var span := Vector2i.ZERO
	var span_value = tools.call("deck_span", fighter.cart)
	if span_value is Vector2i:
		span = span_value as Vector2i
	if span.x < 1 or span.y < 1:
		fighter.hide_step = -1
		return
	var step := int(fighter.hide_step)
	var plan := 0
	if fighter.brain != null:
		plan = int(fighter.brain.strategy)
		if step == 0 and bool(fighter.brain.cover_fresh):
			_clear_cart_shapes(fighter.cart)
			fighter.brain.cover_fresh = false
	if plan == 0:
		_cover_far(fighter, tools, span, step)
	else:
		_cover_blend(fighter, tools, span, step)
	fighter.hide_wait = 0.16


# Far hiders keep the deck cover, then match the ground. A later escape clears
# that cover and builds the new plan, including any props sitting nearby.
func _cover_far(fighter, tools, span: Vector2i, step: int) -> void:
	var offsets: Array[Vector3i] = [
		Vector3i(0, 0, 0),
		Vector3i(-1, 0, 0),
		Vector3i(1, 0, 0),
		Vector3i(0, 0, -1),
		Vector3i(0, 0, 1),
		Vector3i(0, 1, 0),
		Vector3i(-1, 1, 0),
	]
	var kinds: Array[int] = [
		_Tools.PLACE_BOX,
		_Tools.PLACE_BOX,
		_Tools.PLACE_BOX,
		_Tools.PLACE_BOX,
		_Tools.PLACE_BOX,
		_Tools.PLACE_SPHERE,
		_Tools.PLACE_TRI,
	]
	if step < offsets.size():
		if step == 0 and fighter.cart.has_method("placed_block_count"):
			var already := int(fighter.cart.call("placed_block_count"))
			if already >= 5:
				fighter.hide_step = offsets.size()
				return
		var center := Vector2i(int(span.x / 2), int(span.y / 2))
		var offset: Vector3i = offsets[step]
		tools.call("place_on_deck", fighter.cart, center.x + offset.x, center.y + offset.z, offset.y, kinds[step])
		fighter.hide_step = step + 1
		return
	if step == offsets.size():
		var spot: Vector3 = fighter.cart.global_position
		var swatch := _ground_swatch(spot)
		if swatch != null:
			tools.call("paint_cover", fighter.cart, swatch)
		fighter.hide_step = step + 1
		return
	var slot := step - offsets.size() - 1
	if _place_replica(fighter, tools, span, slot):
		fighter.hide_step = step + 1
		return
	fighter.hide_step = -1


# Plain sight and prop mimic paint the shell and the tires, then copy nearby
# shapes onto the deck. The body paste leaves the wheels alone, so the tires
# get their own pass.
func _cover_blend(fighter, tools, span: Vector2i, step: int) -> void:
	if step == 0:
		var spot: Vector3 = fighter.cart.global_position
		var swatch := _ground_swatch(spot)
		if swatch != null:
			_paint_body_and_wheels(fighter.cart, swatch)
		fighter.hide_step = 1
		return
	if _place_replica(fighter, tools, span, step - 1):
		fighter.hide_step = step + 1
		return
	fighter.hide_step = -1


func _place_replica(fighter, tools, span: Vector2i, slot: int) -> bool:
	if slot < 0 or slot >= 3:
		return false
	var origin: Vector3 = fighter.cart.global_position
	var props: Array = nearby_props(origin, 22.0)
	if slot >= props.size():
		return false
	var node = props[slot]
	if not node is EditablePrimitive:
		return false
	var prim: EditablePrimitive = node as EditablePrimitive
	var cell := _spread_cell(span, slot + 2, 5)
	var placed = tools.call("place_on_deck", fighter.cart, cell.x, cell.y, 0, _shape_kind(prim))
	if placed is EditablePrimitive:
		var copy: EditablePrimitive = placed as EditablePrimitive
		var picture: Image = prim.copy_image()
		if picture == null or picture.is_empty():
			picture = _ground_swatch(origin)
		if picture != null and not picture.is_empty():
			copy.apply_texture(picture)
	return true


func _tick_bot_builds(delta: float) -> void:
	if OS.has_feature("web") or _shared_follow():
		return
	for fighter in _fighters:
		if not bool(fighter.bot) or not bool(fighter.alive) or fighter.brain == null:
			continue
		var team := int(fighter.team)
		if team == 1 or bool(fighter.brain.build_done):
			continue
		if fighter.cart == null or not is_instance_valid(fighter.cart):
			continue
		if team == 2 and not _ghost_settled(fighter):
			if _phase != PHASE_HUNT:
				continue
			fighter.brain.dress_wait = float(fighter.brain.dress_wait) + delta
			if float(fighter.brain.dress_wait) < 8.0:
				continue
		_attach_tools(fighter.cart, false, false)
		fighter.brain.build_wait = float(fighter.brain.build_wait) - delta
		if float(fighter.brain.build_wait) > 0.0:
			continue
		if team == 0:
			_build_hunter_spike(fighter)
		else:
			_build_ghost_disguise(fighter)
		if float(fighter.brain.build_wait) > 0.0:
			continue
		var pace := 0.16
		if _phase == PHASE_HUNT:
			pace = 0.07
		fighter.brain.build_wait = pace


func _ghost_settled(fighter) -> bool:
	if fighter.brain == null or fighter.cart == null or not is_instance_valid(fighter.cart):
		return false
	if not bool(fighter.brain.nest_set):
		return false
	var nest_value = fighter.brain.nest
	if not nest_value is Vector3:
		return false
	var nest: Vector3 = nest_value
	var pos: Vector3 = fighter.cart.global_position
	return Vector2(pos.x - nest.x, pos.z - nest.z).length() <= 4.2


func _build_hunter_spike(fighter) -> void:
	var tools = fighter.cart.get_node_or_null("UGCTools")
	if tools == null:
		fighter.brain.build_done = true
		return
	var span := _deck_span(tools, fighter.cart)
	if span.x < 1 or span.y < 1:
		fighter.brain.build_wait = 1.5
		return
	var cells := _spike_cells(span)
	var step := int(fighter.brain.build_step)
	if step >= cells.size():
		fighter.brain.build_done = true
		return
	var cell: Vector2i = cells[step]
	var placed = tools.call("place_on_deck", fighter.cart, cell.x, cell.y, 0, _Tools.PLACE_TRI)
	if placed is EditablePrimitive:
		var spike: EditablePrimitive = placed as EditablePrimitive
		var tint_index := (step + int(float(fighter.brain.phase) * 3.0)) % _SPIKE_COLORS.size()
		spike.apply_texture(_solid_swatch(_SPIKE_COLORS[tint_index]))
	fighter.brain.build_step = step + 1
	if step + 1 >= cells.size():
		fighter.brain.build_done = true


func _build_ghost_disguise(fighter) -> void:
	var tools = fighter.cart.get_node_or_null("UGCTools")
	if tools == null:
		fighter.brain.build_done = true
		return
	var span := _deck_span(tools, fighter.cart)
	if span.x < 1 or span.y < 1:
		fighter.brain.build_wait = 1.5
		return
	var step := int(fighter.brain.build_step)
	var piece_count := 4
	var origin: Vector3 = fighter.cart.global_position
	if step < piece_count:
		var props: Array = nearby_props(origin, 22.0)
		var kind := _Tools.PLACE_BOX
		var picture: Image = null
		if step < props.size() and props[step] is EditablePrimitive:
			var prim: EditablePrimitive = props[step] as EditablePrimitive
			kind = _shape_kind(prim)
			picture = prim.copy_image()
		else:
			var kinds: Array[int] = [
				_Tools.PLACE_BOX,
				_Tools.PLACE_TRI,
				_Tools.PLACE_SPHERE,
				_Tools.PLACE_BOX,
			]
			kind = kinds[step]
		var cell := _spread_cell(span, step, piece_count)
		var placed = tools.call("place_on_deck", fighter.cart, cell.x, cell.y, 0, kind)
		if placed is EditablePrimitive:
			var copy: EditablePrimitive = placed as EditablePrimitive
			if picture == null or picture.is_empty():
				picture = _ground_swatch(origin)
			if picture != null and not picture.is_empty():
				copy.apply_texture(picture)
		fighter.brain.build_step = step + 1
		return
	var swatch := _ground_swatch(origin)
	if swatch != null:
		_paint_body_and_wheels(fighter.cart, swatch)
	fighter.brain.build_done = true


func _deck_span(tools, cart: Node) -> Vector2i:
	var span := Vector2i.ZERO
	var span_value = tools.call("deck_span", cart)
	if span_value is Vector2i:
		span = span_value as Vector2i
	return span


func _spike_cells(span: Vector2i) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	if span.x < 1 or span.y < 1:
		return cells
	var xs: Array[int] = [0]
	if span.x > 2:
		xs.append(int(span.x / 2))
	if span.x > 1:
		xs.append(span.x - 1)
	var ys: Array[int] = [0]
	if span.y > 2:
		ys.append(int(span.y / 2))
	if span.y > 1:
		ys.append(span.y - 1)
	for x in xs:
		for y in ys:
			var cell := Vector2i(x, y)
			if not cells.has(cell):
				cells.append(cell)
	return cells


func _spread_cell(span: Vector2i, index: int, count: int) -> Vector2i:
	var slots := maxi(count, 1)
	var along := 0
	if slots > 1 and span.x > 1:
		along = int(round(float(span.x - 1) * float(index % slots) / float(slots - 1)))
	var row := 0
	if span.y > 1 and index % 2 == 1:
		row = span.y - 1
	if span.y > 2 and index % 3 == 2:
		row = int(span.y / 2)
	return Vector2i(clampi(along, 0, maxi(span.x - 1, 0)), clampi(row, 0, maxi(span.y - 1, 0)))


func _shape_kind(node: Node) -> int:
	if node is EditableTetra:
		return _Tools.PLACE_TRI
	if node is EditableSphere:
		return _Tools.PLACE_SPHERE
	return _Tools.PLACE_BOX


func _solid_swatch(color: Color) -> Image:
	var key: String = "%d:%d:%d" % [
		clampi(int(round(color.r * 255.0)), 0, 255),
		clampi(int(round(color.g * 255.0)), 0, 255),
		clampi(int(round(color.b * 255.0)), 0, 255),
	]
	if _solid_cache.has(key):
		var cached = _solid_cache[key]
		if cached is Image:
			return cached
	var image := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	image.fill(color)
	_solid_cache[key] = image
	return image


func _paint_body_and_wheels(cart: Node, source: Image) -> void:
	if cart == null or source == null or source.is_empty():
		return
	_CartPaint.apply_to_tree(cart, source)
	_paint_wheels(cart, source)


func _paint_wheels(cart: Node, source: Image) -> void:
	var pending: Array[Node] = [cart]
	while not pending.is_empty():
		var node: Node = pending.pop_back()
		var lname := str(node.name).to_lower()
		var wheel := node != cart and (lname.begins_with("wheel") or lname.contains("tire"))
		if wheel:
			_CartPaint.apply_to_tree(node, source)
			continue
		for child in node.get_children():
			pending.append(child)


func _clear_cart_shapes(cart: Node) -> void:
	var mount := cart.get_node_or_null("UGCMount")
	if mount == null:
		return
	var doomed: Array[Node] = []
	for child in mount.get_children():
		if child is EditablePrimitive or child is UGCBox:
			doomed.append(child)
	for child in doomed:
		mount.remove_child(child)
		child.free()


func ground_swatch(spot: Vector3) -> Image:
	return _ground_swatch(spot)


func _ground_swatch(spot: Vector3) -> Image:
	var scene := get_tree().current_scene
	if scene == null:
		return null
	var terrain = _terrain_at(scene, spot)
	if terrain == null:
		return null
	var data = terrain.get("data")
	if data == null:
		return null
	var tint := Color(0.62, 0.58, 0.5)
	if data.has_method("get_color"):
		var sampled = data.call("get_color", spot)
		if sampled is Color:
			var color: Color = sampled
			if color.a > 0.02 and (color.r + color.g + color.b) > 0.04:
				tint = Color(color.r, color.g, color.b, 1.0)
	var tex_id := -1
	if data.has_method("get_texture_id"):
		var blend = data.call("get_texture_id", spot)
		if blend is Vector3:
			var ids: Vector3 = blend
			if ids.is_finite():
				if ids.z < 0.65:
					tex_id = int(round(ids.x))
				else:
					tex_id = int(round(ids.y))
	if tex_id >= 0 and _on_silicon():
		var ground_name := _terrain_asset_name(terrain, tex_id)
		var baked: Image = _SiliconSwatch.for_ground(ground_name)
		if baked == null and tex_id == 0:
			baked = _SiliconSwatch.for_ground("Black")
		elif baked == null and tex_id == 1:
			baked = _SiliconSwatch.for_ground("Neon")
		if baked != null:
			return baked
	var asset_tint := Color.WHITE
	if tex_id >= 0:
		asset_tint = _terrain_asset_color(terrain, tex_id)
	if asset_tint.r + asset_tint.g + asset_tint.b < 0.04:
		asset_tint = Color.WHITE
	tint = Color(
		clampf(tint.r * asset_tint.r, 0.0, 1.0),
		clampf(tint.g * asset_tint.g, 0.0, 1.0),
		clampf(tint.b * asset_tint.b, 0.0, 1.0),
		1.0
	)
	var album: Image = null
	if tex_id >= 0:
		album = _terrain_album(terrain, tex_id)
	if album == null or album.is_empty() or album.is_compressed() or album.get_format() != Image.FORMAT_RGBA8:
		return _solid_swatch(tint)
	var tint_key: String = "%s:%d:%d:%d:%d" % [
		terrain.get_instance_id(),
		tex_id,
		clampi(int(round(tint.r * 7.0)), 0, 7),
		clampi(int(round(tint.g * 7.0)), 0, 7),
		clampi(int(round(tint.b * 7.0)), 0, 7),
	]
	if _tinted_swatches.has(tint_key):
		var cached = _tinted_swatches[tint_key]
		if cached is Image:
			return cached
	var swatch: Image = album.duplicate() as Image
	if swatch == null or swatch.is_empty() or swatch.is_compressed():
		return _solid_swatch(tint)
	if swatch.get_width() > 256 or swatch.get_height() > 256:
		swatch.resize(256, 256, Image.INTERPOLATE_BILINEAR)
	var width: int = swatch.get_width()
	var height: int = swatch.get_height()
	for y in height:
		for x in width:
			var px: Color = swatch.get_pixel(x, y)
			swatch.set_pixel(x, y, Color(px.r * tint.r, px.g * tint.g, px.b * tint.b, px.a))
	if _tinted_swatches.size() > 40:
		_tinted_swatches.clear()
	_tinted_swatches[tint_key] = swatch
	return swatch


func _terrain_at(scene: Node, spot: Vector3):
	var best: Node = null
	var best_gap := 100000.0
	var names: PackedStringArray = PackedStringArray(["Terrain3D2", "Terrain3D"])
	for node_name in names:
		var terrain := scene.get_node_or_null(node_name)
		if terrain == null:
			continue
		var data = terrain.get("data")
		if data == null or not bool(data.has_regionp(spot)):
			continue
		var ground := float(data.get_height(spot))
		if not is_finite(ground):
			continue
		var gap := absf(ground - spot.y)
		if gap < best_gap:
			best_gap = gap
			best = terrain
	return best


func _terrain_album(terrain: Node, tex_id: int) -> Image:
	if _ground_swatches == null:
		_ground_swatches = {}
	var key := "%s:%d" % [terrain.get_instance_id(), tex_id]
	if _ground_swatches.has(key):
		var cached = _ground_swatches[key]
		if cached is Image:
			return cached
		return null
	var assets = terrain.get("assets")
	var raw: Image = null
	if assets != null and assets.has_method("get_texture_asset"):
		var asset = assets.call("get_texture_asset", tex_id)
		if asset != null:
			var texture = asset.get("albedo_texture")
			if texture is Image:
				raw = texture as Image
			elif texture is Texture2D:
				raw = (texture as Texture2D).get_image()
	# The asset list is cleared once the terrain is ready. The file image has to
	# be copied before that, in _keep_ground_textures. Reading the compressed
	# GPU array back while it is on screen takes the D3D12 device down.
	if raw == null or raw.is_empty():
		return null
	var image: Image = _terrain_albedo_image(raw)
	if image == null:
		return null
	_ground_swatches[key] = image
	return image


func _terrain_albedo_image(source: Image) -> Image:
	var plain: Image = _CartPaint.image_from_source(source)
	if plain == null or plain.is_empty():
		return null
	if plain.get_width() > 256 or plain.get_height() > 256:
		plain.resize(256, 256, Image.INTERPOLATE_LANCZOS)
	for y in plain.get_height():
		for x in plain.get_width():
			var px: Color = plain.get_pixel(x, y)
			plain.set_pixel(x, y, Color(px.r, px.g, px.b, 1.0))
	return plain


func _terrain_asset_name(terrain: Node, tex_id: int) -> String:
	var asset = _terrain_asset(terrain, tex_id)
	if asset == null:
		return ""
	var named = asset.get("name")
	if named is String:
		return named
	return str(named)


func _terrain_asset(terrain: Node, tex_id: int):
	var assets = terrain.get("assets")
	if assets == null or not assets.has_method("get_texture_asset"):
		return null
	return assets.call("get_texture_asset", tex_id)


func _terrain_asset_color(terrain: Node, tex_id: int) -> Color:
	var assets = terrain.get("assets")
	if assets == null or not assets.has_method("get_texture_asset"):
		return Color.WHITE
	var asset = assets.call("get_texture_asset", tex_id)
	if asset == null:
		return Color.WHITE
	if asset.has_method("get_albedo_color"):
		var color = asset.call("get_albedo_color")
		if color is Color:
			return color
	return Color.WHITE


func _nest_is_lava(pos: Vector3) -> bool:
	_bind_bot_terrain()
	if not _bot_caldera or _bot_lower_data == null or _bot_scene == null:
		return false
	if _column_lava(_bot_scene, _bot_lower_data, pos):
		return true
	return _lava_close(_bot_scene, _bot_lower_data, pos)


# Steering samples the column under the point. Planting still uses the
# wider pad test. The column result is remembered for a quarter second.
func bot_spot_lava(pos: Vector3) -> bool:
	_bind_bot_terrain()
	if not _bot_caldera or _bot_lower_data == null or _bot_scene == null:
		return false
	return _column_lava(_bot_scene, _bot_lower_data, pos)


func _on_silicon() -> bool:
	var scene := get_tree().current_scene
	if scene == null:
		return false
	return str(scene.name) == "The Silicon Underground"


func _drop_bot_terrain() -> void:
	_bot_bound = false
	_bot_caldera = false
	_bot_scene = null
	_bot_top_data = null
	_bot_lower_data = null


func _bind_bot_terrain() -> void:
	if _bot_bound:
		return
	var scene := get_tree().current_scene
	if scene == null:
		return
	var top := scene.get_node_or_null("Terrain3D")
	var lower := scene.get_node_or_null("Terrain3D2")
	var top_data = null
	var lower_data = null
	if top != null:
		top_data = top.get("data")
	if lower != null:
		lower_data = lower.get("data")
	var caldera := str(scene.name) == "The Caldera of Chicken Little"
	if caldera and lower_data == null:
		return
	_bot_scene = scene
	_bot_caldera = caldera
	_bot_top_data = top_data
	_bot_lower_data = lower_data
	_bot_bound = true


# True when the deck bottom is sitting on the heightmap. Bots outside the
# collision radius use this as the floor for a plant.
func feet_on_ground(cart: Node3D) -> bool:
	if cart == null or not is_instance_valid(cart):
		return false
	var feet_y := cart.global_position.y - 0.4
	if cart.has_method("body_support_points"):
		var reported = cart.call("body_support_points")
		if reported is PackedVector3Array and not reported.is_empty():
			var center_point: Vector3 = reported[0]
			feet_y = center_point.y
	var height := floor_height(Vector3(cart.global_position.x, feet_y, cart.global_position.z), cart.global_position.y)
	if not is_finite(height):
		return false
	return absf(height - feet_y) <= 0.55


# A step the cart should not drive. A climb near 53 degrees passes. About one
# 8 m cell in six also takes a climb up to the cart's 55 degree limit, or a
# drop shorter than 16 m. The same cell keeps that choice. A hider dropping a
# shaft may still take any drop. Lava columns stay blocked for every role.
func bot_path_blocked(from: Vector3, to: Vector3, allow_shaft: bool) -> bool:
	# Silicon carts drive the mesh decks. The heightmap under them is the ocean,
	# and sampling it on every step does not see a wall.
	if _on_silicon():
		return false
	if bot_spot_lava(to):
		return true
	var here := bot_stand_height(from)
	var there := bot_stand_height(to)
	if not is_finite(there):
		return true
	if not is_finite(here):
		return false
	var run := Vector2(to.x - from.x, to.z - from.z).length()
	var rise := there - here
	return bot_grade_blocked(rise, run, allow_shaft, to)


# Stable for the life of the cell. About one cell in six.
func bot_cell_brave(spot: Vector3) -> bool:
	var x := int(floorf(spot.x * 0.125))
	var z := int(floorf(spot.z * 0.125))
	var cell := (x * 374761393) ^ (z * 668265263)
	cell = cell ^ (cell >> 16)
	return posmod(cell, 6) == 0


# Grade test used by the path check. The two height samples stay with the caller.
func bot_grade_blocked(rise: float, run: float, allow_shaft: bool, spot: Vector3) -> bool:
	if run < 0.75:
		return false
	var grade := absf(rise) / run
	if rise >= 0.0:
		if grade <= 1.32:
			return false
		if grade <= 1.43 and bot_cell_brave(spot):
			return false
		return true
	if grade <= 1.19 or allow_shaft:
		return false
	if -rise < 16.0 and bot_cell_brave(spot):
		return false
	return true


# Standing height at a spot, including a cave floor under a hole. Bots use the
# gap against the hunters when they want another level.
func bot_stand_height(spot: Vector3) -> float:
	_bind_bot_terrain()
	if _bot_scene == null:
		return NAN
	var top_h := NAN
	var low_h := NAN
	var top_hole := false
	if _bot_top_data != null and bool(_bot_top_data.has_regionp(spot)):
		top_h = float(_bot_top_data.get_height(spot))
		top_hole = bool(_bot_top_data.get_control_hole(spot))
	if _bot_lower_data != null and bool(_bot_lower_data.has_regionp(spot)):
		low_h = float(_bot_lower_data.get_height(spot))
	if top_hole and is_finite(low_h):
		return low_h
	if is_finite(top_h) and not top_hole:
		return top_h
	if is_finite(low_h):
		return low_h
	return NAN


func nearest_prop_gap(spot: Vector3) -> float:
	_cache_props()
	var best := 100000.0
	for prop in _prop_spots:
		var gap := Vector2(spot.x - prop.x, spot.z - prop.z).length()
		if gap < best:
			best = gap
	return best


func nearby_props(origin: Vector3, radius: float) -> Array:
	_cache_props()
	var found: Array = []
	var index := 0
	for node in _prop_nodes:
		if found.size() >= 3:
			break
		if not is_instance_valid(node):
			index += 1
			continue
		if index < _prop_spots.size():
			var at: Vector3 = _prop_spots[index]
			if Vector2(origin.x - at.x, origin.z - at.z).length() <= radius:
				found.append(node)
		index += 1
	return found


func _cache_props() -> void:
	if _props_ready:
		return
	_props_ready = true
	_prop_nodes = []
	_prop_spots = PackedVector3Array()
	var scene := get_tree().current_scene
	if scene == null:
		return
	var pending: Array[Node] = [scene]
	var seen := 0
	while not pending.is_empty() and _prop_nodes.size() < 48:
		var node: Node = pending.pop_back()
		seen += 1
		if seen > 20000:
			break
		var node_name := str(node.name)
		if node_name == "Terrain3D" or node_name == "Terrain3D2":
			continue
		if node is EditablePrimitive and not _owned_by_cart(node):
			var body: Node3D = node as Node3D
			_prop_nodes.append(body)
			_prop_spots.append(body.global_position)
		for child in node.get_children():
			pending.append(child)


func _owned_by_cart(node: Node) -> bool:
	var parent := node.get_parent()
	while parent != null:
		if str(parent.name) == "UGCMount" or str(parent.name).begins_with("MatchCart"):
			return true
		parent = parent.get_parent()
	return false


func _tick_dig_tools() -> void:
	for fighter in _fighters:
		if int(fighter.team) != 1 or bool(fighter.tools_ready):
			continue
		if fighter.cart == null or not is_instance_valid(fighter.cart):
			continue
		# A remote cart keeps the build it synced. This browser must not open a
		# second Build dock that can paint or sculpt that player.
		if bool(fighter.party_remote):
			fighter.tools_ready = true
			continue
		if not fighter.cart.has_planted():
			continue
		fighter.tools_ready = true
		var show_dock := not bool(fighter.bot)
		_attach_tools(fighter.cart, false, show_dock)


func _tick_triggers() -> void:
	var local = _local()
	if local and local.alive and (local.team == 0 or _ghost_can_shoot(local)):
		if _action_held or Input.is_physical_key_pressed(Controls.action_key()):
			_try_fire(local)
	if _phase != PHASE_HUNT:
		return
	for fighter in _fighters:
		if fighter.bot:
			# One client owns bot guns. Both were applying their own shots,
			# so the same bot killed a player twice.
			if _shared_follow():
				continue
			_bot_trigger(fighter)


func _cool_fighters(delta: float) -> void:
	for fighter in _fighters:
		fighter.fire_cd = maxf(fighter.fire_cd - delta, 0.0)
		fighter.whistle_cd = maxf(fighter.whistle_cd - delta, 0.0)


func _hunter_in_laser_range(fighter) -> bool:
	# The closest cart can stand on another Silicon deck. Count a hunter on this floor.
	return _nearest_team_gap(fighter, 0) <= LASER_RANGE


func _play_cart_sfx(cart, kind: String) -> void:
	if cart == null or not is_instance_valid(cart):
		return
	var sfx := get_node_or_null("/root/Sfx")
	if sfx != null and sfx.has_method(kind):
		sfx.call(kind, cart)


func _try_whistle(fighter) -> void:
	if _phase != PHASE_HUNT:
		return
	if fighter == null or int(fighter.team) != 1 or not bool(fighter.alive):
		return
	if float(fighter.whistle_cd) > 0.0:
		return
	if fighter.cart == null or not is_instance_valid(fighter.cart) or not fighter.cart.has_planted():
		return
	if _hunter_in_laser_range(fighter):
		fighter.whistles = int(fighter.whistles) + 1
	fighter.whistle_cd = WHISTLE_GAP
	_play_cart_sfx(fighter.cart, "whistle")


func _bonus_wp(fighter) -> int:
	if fighter == null:
		return 0
	var team := int(fighter.team)
	var earned := 0
	if team == 1:
		earned = int(fighter.whistles) / 2
	elif team == 2:
		earned = int(fighter.hearts)
	elif team == 0:
		earned = int(fighter.ghost_kills)
	var capped: int = int(mini(BONUS_WP_CAP, maxi(earned, 0)))
	return capped


func _hider_action(fighter) -> void:
	if fighter == null or fighter.cart == null or not is_instance_valid(fighter.cart) or not fighter.alive:
		return
	if fighter.cart.is_digging():
		return
	if not fighter.cart.has_planted():
		fighter.cart.start_dig()
		return
	fighter.cart.panic_hop()


# Ghosts plant during planning. The first panic in the hunt locks them
# onto Shoot for the rest of the round.
func _ghost_action(fighter) -> void:
	if fighter == null or fighter.cart == null or not is_instance_valid(fighter.cart) or not fighter.alive:
		return
	if int(fighter.team) != 2:
		return
	if fighter.cart.is_digging():
		return
	if fighter.cart.has_planted():
		fighter.cart.panic_hop()
		if _phase == PHASE_HUNT:
			fighter.hunt_panic = true
		return
	if _phase == PHASE_PLAN and not bool(fighter.hunt_panic):
		fighter.cart.start_dig()
		return
	_try_fire(fighter)


func _ghost_can_shoot(fighter) -> bool:
	if fighter == null or int(fighter.team) != 2:
		return false
	if _phase == PHASE_PLAN:
		return false
	if fighter.cart == null or not is_instance_valid(fighter.cart):
		return false
	if fighter.cart.is_digging() or fighter.cart.has_planted():
		return false
	return true


func _ghost_shows_plant(local) -> bool:
	if local == null or int(local.team) != 2 or bool(local.hunt_panic):
		return false
	if _phase == PHASE_PLAN:
		return true
	if local.cart == null or not is_instance_valid(local.cart):
		return false
	return bool(local.cart.has_planted()) or bool(local.cart.is_digging())


func _bot_trigger(fighter) -> void:
	if fighter.team == 1 or not fighter.alive or fighter.cart == null or not is_instance_valid(fighter.cart):
		return
	if float(fighter.fire_cd) > 0.0:
		return
	if fighter.brain != null and fighter.brain.has_method("may_fire"):
		var ready = fighter.brain.call("may_fire")
		if ready is bool and not bool(ready):
			return
	var want := 1 if fighter.team == 0 else 0
	var prey = _fighter_within(fighter, want, LASER_RANGE)
	if prey == null and fighter.team == 0:
		prey = _fighter_within(fighter, 2, LASER_RANGE)
	if prey == null or prey.cart == null or not is_instance_valid(prey.cart):
		return
	var aim: Vector3 = prey.cart.global_position - fighter.cart.global_position
	aim.y = 0.0
	if aim.length_squared() < 0.01:
		return
	# A committed chase is enough. Waiting for a tight nose let a b-line pass the target.
	if fighter.cart.drive_forward().angle_to(aim.normalized()) > 1.15:
		return
	_try_fire(fighter, BOT_LASER_GAP)


func _try_fire(fighter, gap: float = LASER_GAP) -> void:
	if fighter == null or not fighter.alive or fighter.team == 1:
		return
	if fighter.cart == null or not is_instance_valid(fighter.cart):
		return
	# Hunters and ghosts hold their fire through planning.
	# A buried ghost panics before the shot comes back.
	if _phase != PHASE_HUNT:
		return
	if int(fighter.team) == 2 and (fighter.cart.is_digging() or fighter.cart.has_planted()):
		return
	if fighter.fire_cd > 0.0:
		return
	fighter.fire_cd = gap
	if _phase == PHASE_HUNT:
		fighter.shots += 1
	_spawn_tracer(fighter)


func _spawn_tracer(fighter) -> void:
	var origin: Vector3 = fighter.cart.front_muzzle()
	if fighter.cart.has_method("body_muzzle"):
		origin = fighter.cart.call("body_muzzle")
	var dir: Vector3 = fighter.cart.drive_forward()
	if fighter.cart.has_method("aim_forward"):
		dir = fighter.cart.call("aim_forward")
	if dir.length_squared() < 0.0001:
		return
	dir = dir.normalized()
	_play_cart_sfx(fighter.cart, "laser")
	var forward_speed := _forward_speed(fighter.cart, dir)
	var exclude: Array[RID] = []
	_collect_rids(fighter.cart, exclude)
	var end := origin + dir * LASER_RANGE
	var world: World3D = fighter.cart.get_world_3d()
	var struck = null
	var hit_dist := -1.0
	for other in _fighters:
		if other == fighter or other.cart == null or not is_instance_valid(other.cart):
			continue
		if int(other.team) == int(fighter.team):
			continue
		var body: Node3D = other.cart as Node3D
		if body == null:
			continue
		var dist := _beam_hits_cart(origin, dir, LASER_RANGE, body)
		if dist < 0.0:
			continue
		if hit_dist < 0.0 or dist < hit_dist:
			hit_dist = dist
			struck = other
	var wall_dist := -1.0
	var floor_hit := false
	if world:
		var block := _beam_block(world, origin, dir, LASER_RANGE, exclude)
		if not block.is_empty():
			var block_dist := float(block["distance"])
			var owner = block["cart"]
			if owner != null:
				var owner_fighter = _fighter_for(owner)
				var owner_team := -1
				if owner_fighter != null:
					owner_team = int(owner_fighter.team)
				if owner_fighter != null and owner_team == int(fighter.team):
					if wall_dist < 0.0 or block_dist < wall_dist:
						wall_dist = block_dist
				elif owner_fighter != null and owner_fighter != fighter and (hit_dist < 0.0 or block_dist < hit_dist):
					hit_dist = block_dist
					struck = owner_fighter
			else:
				wall_dist = block_dist
				floor_hit = bool(block.get("floor", false))
	# A deck in front of a buried hider is the ground under the beam, not a wall.
	var slack := 0.2
	if floor_hit:
		slack = 5.5
	if struck != null and (wall_dist < 0.0 or hit_dist <= wall_dist + slack):
		end = origin + dir * hit_dist
		if struck.alive and fighter.team != struck.team and not _hunter_guarded(struck) and struck.cart and is_instance_valid(struck.cart) and struck.cart.has_method("flash_hit"):
			struck.cart.call("flash_hit")
		_apply_hit(fighter, struck, _strength(fighter))
	elif wall_dist >= 0.0:
		end = origin + dir * wall_dist
	var travel := origin.distance_to(end)
	if travel < 0.2:
		return
	_spawn_beam(origin, dir, travel, TEAM_COLOR[clampi(int(fighter.team), 0, 2)], fighter.cart, forward_speed)
	_publish_beam(fighter, origin, dir, travel, forward_speed)


func _beam_hits_cart(origin: Vector3, dir: Vector3, reach: float, cart: Node3D) -> float:
	var bounds := _cart_hit_bounds(cart)
	if bounds.is_empty():
		return -1.0
	var min_b: Vector3 = bounds["min"]
	var max_b: Vector3 = bounds["max"]
	var body_scale := absf(cart.global_basis.get_scale().x)
	var pad := LASER_RADIUS / maxf(body_scale, 0.001)
	min_b -= Vector3(pad, pad, pad)
	max_b += Vector3(pad, pad, pad)
	var into: Transform3D = cart.global_transform.affine_inverse()
	var local_a: Vector3 = into * origin
	var local_b: Vector3 = into * (origin + dir * reach)
	var direct := _segment_hits_box(local_a, local_b, min_b, max_b)
	if direct >= 0.0:
		return direct * reach
	return _underbelly_hit(origin, dir, reach, cart, min_b, max_b)


func _cart_hit_bounds(cart: Node3D) -> Dictionary:
	var frame := Engine.get_process_frames()
	if frame != _bound_frame:
		_bound_frame = frame
		_bound_cache = {}
	var id := cart.get_instance_id()
	if _bound_cache.has(id):
		return _bound_cache[id]
	var bounds := _walk_cart_bounds(cart)
	_bound_cache[id] = bounds
	return bounds


func _walk_cart_bounds(cart: Node3D) -> Dictionary:
	var span: Array[Vector3] = [Vector3(INF, INF, INF), Vector3(-INF, -INF, -INF)]
	var found := false
	var pending: Array[Node] = [cart]
	while not pending.is_empty():
		var node: Node = pending.pop_back()
		var node_name := str(node.name)
		if node_name == "TeamFlag" or node_name == "DeadTag" or node_name == "Camera3D" or node_name == "UGCTools":
			continue
		if node is MeshInstance3D:
			var mesh_node := node as MeshInstance3D
			if mesh_node.mesh:
				var box := mesh_node.get_aabb()
				_include_corners(cart, mesh_node, box.position, box.size, span)
				found = true
		elif node is CollisionShape3D:
			var shape_node := node as CollisionShape3D
			if shape_node.shape is BoxShape3D:
				var block_box := shape_node.shape as BoxShape3D
				var half := block_box.size * 0.5
				_include_corners(cart, shape_node, -half, block_box.size, span)
				found = true
		for child in node.get_children():
			if str(child.name) == "TeamFlag" or str(child.name) == "DeadTag":
				continue
			pending.append(child)
	if not found:
		return {}
	return {"min": span[0], "max": span[1]}


func _include_corners(cart: Node3D, node: Node3D, base: Vector3, size: Vector3, span: Array[Vector3]) -> void:
	var low: Vector3 = span[0]
	var high: Vector3 = span[1]
	for ix in 2:
		for iy in 2:
			for iz in 2:
				var corner := Vector3(
					base.x if ix == 0 else base.x + size.x,
					base.y if iy == 0 else base.y + size.y,
					base.z if iz == 0 else base.z + size.z)
				var local: Vector3 = cart.to_local(node.to_global(corner))
				low.x = minf(low.x, local.x)
				low.y = minf(low.y, local.y)
				low.z = minf(low.z, local.z)
				high.x = maxf(high.x, local.x)
				high.y = maxf(high.y, local.y)
				high.z = maxf(high.z, local.z)
	span[0] = low
	span[1] = high


# The drawn beam stays on the aim line. Damage also covers the column under
# that line, from the beam down to the first floor. A planted body and the
# blocks on its deck sit in that column. The next deck stops the column.
func _underbelly_hit(origin: Vector3, dir: Vector3, reach: float, cart: Node3D, min_b: Vector3, max_b: Vector3) -> float:
	var world_min := Vector3(INF, INF, INF)
	var world_max := Vector3(-INF, -INF, -INF)
	for ix in 2:
		for iy in 2:
			for iz in 2:
				var local := Vector3(
					min_b.x if ix == 0 else max_b.x,
					min_b.y if iy == 0 else max_b.y,
					min_b.z if iz == 0 else max_b.z)
				var world: Vector3 = cart.to_global(local)
				world_min.x = minf(world_min.x, world.x)
				world_min.y = minf(world_min.y, world.y)
				world_min.z = minf(world_min.z, world.z)
				world_max.x = maxf(world_max.x, world.x)
				world_max.y = maxf(world_max.y, world.y)
				world_max.z = maxf(world_max.z, world.z)
	var end := origin + dir * reach
	var delta := end - origin
	var along := _segment_hits_xz(origin, delta, world_min, world_max)
	if along < 0.0:
		return -1.0
	var at := origin + delta * along
	if world_min.y > at.y + LASER_RADIUS:
		return -1.0
	# The thin segment already owns a body that reaches the beam.
	if world_max.y >= at.y - 0.15:
		return -1.0
	var floor_y: float = _column_floor(cart, at)
	if world_max.y < floor_y - 0.2:
		return -1.0
	return along * reach


# First solid under the beam. The cart body is skipped so the deck under a
# planted hider is the stop. A miss keeps the short curtain.
func _column_floor(cart: Node3D, at: Vector3) -> float:
	var space := cart.get_world_3d()
	if space == null:
		return at.y - LASER_UNDER
	var query := PhysicsRayQueryParameters3D.create(at, at + Vector3.DOWN * 120.0)
	query.collision_mask = 1 | 2 | 4
	query.collide_with_areas = false
	query.exclude = [cart.get_rid()]
	var hit := space.direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return at.y - LASER_UNDER
	var collider = hit.get("collider")
	if collider is CharacterBody3D:
		return at.y - LASER_UNDER
	var hit_pos: Vector3 = hit.position
	return hit_pos.y


func _segment_hits_xz(origin: Vector3, delta: Vector3, min_b: Vector3, max_b: Vector3) -> float:
	var tmin := 0.0
	var tmax := 1.0
	for axis in 3:
		if axis == 1:
			continue
		var start_axis: float = origin[axis]
		var step_axis: float = delta[axis]
		var low: float = min_b[axis]
		var high: float = max_b[axis]
		if absf(step_axis) < 0.0000001:
			if start_axis < low or start_axis > high:
				return -1.0
			continue
		var t1 := (low - start_axis) / step_axis
		var t2 := (high - start_axis) / step_axis
		if t1 > t2:
			var swap := t1
			t1 = t2
			t2 = swap
		tmin = maxf(tmin, t1)
		tmax = minf(tmax, t2)
		if tmin > tmax:
			return -1.0
	if tmax < 0.0 or tmin > 1.0:
		return -1.0
	return clampf(tmin, 0.0, 1.0)


func _beam_cart_span(origin: Vector3, dir: Vector3, reach: float, cart: Node3D) -> Vector2:
	var bounds := _cart_hit_bounds(cart)
	if bounds.is_empty():
		return Vector2(-1.0, -1.0)
	var min_b: Vector3 = bounds["min"]
	var max_b: Vector3 = bounds["max"]
	var into: Transform3D = cart.global_transform.affine_inverse()
	var local_a: Vector3 = into * origin
	var local_b: Vector3 = into * (origin + dir * reach)
	return _segment_span(local_a, local_b, min_b, max_b) * reach


func _forward_speed(cart, dir: Vector3) -> float:
	if cart == null or not (cart is CharacterBody3D):
		return 0.0
	var body: CharacterBody3D = cart
	return maxf(body.velocity.dot(dir), 0.0)


func _visible_span(origin: Vector3, dir: Vector3, reach: float, source: Node) -> Vector2:
	var start := 0.0
	var finish := reach
	var shooter = _fighter_for(source)
	var shooter_team := -1
	if shooter != null:
		shooter_team = int(shooter.team)
	var spans: Array[Vector2] = []
	for fighter in _fighters:
		if fighter.cart == null or not is_instance_valid(fighter.cart):
			continue
		if shooter_team >= 0 and int(fighter.team) == shooter_team:
			continue
		var body: Node3D = fighter.cart as Node3D
		if body == null or body == source:
			continue
		var span := _beam_cart_span(origin, dir, reach, body)
		if span.y < 0.0:
			continue
		spans.append(span)
	for raw in spans:
		var span: Vector2 = raw
		if span.x <= start + 0.04:
			start = maxf(start, span.y + 0.08)
	for raw in spans:
		var span: Vector2 = raw
		if span.x > start + 0.04:
			finish = minf(finish, span.x - 0.08)
	return Vector2(start, finish)


func _segment_hits_box(local_a: Vector3, local_b: Vector3, min_b: Vector3, max_b: Vector3) -> float:
	var delta := local_b - local_a
	var tmin := 0.0
	var tmax := 1.0
	for axis in 3:
		var start_axis: float = local_a[axis]
		var step_axis: float = delta[axis]
		var low: float = min_b[axis]
		var high: float = max_b[axis]
		if absf(step_axis) < 0.0000001:
			if start_axis < low or start_axis > high:
				return -1.0
			continue
		var t1 := (low - start_axis) / step_axis
		var t2 := (high - start_axis) / step_axis
		if t1 > t2:
			var swap := t1
			t1 = t2
			t2 = swap
		tmin = maxf(tmin, t1)
		tmax = minf(tmax, t2)
		if tmin > tmax:
			return -1.0
	if tmax < 0.0 or tmin > 1.0:
		return -1.0
	return maxf(tmin, 0.0)


func _segment_span(local_a: Vector3, local_b: Vector3, min_b: Vector3, max_b: Vector3) -> Vector2:
	var delta := local_b - local_a
	var tmin := -1.0e20
	var tmax := 1.0e20
	for axis in 3:
		var start_axis: float = local_a[axis]
		var step_axis: float = delta[axis]
		var low: float = min_b[axis]
		var high: float = max_b[axis]
		if absf(step_axis) < 0.0000001:
			if start_axis < low or start_axis > high:
				return Vector2(-1.0, -1.0)
			continue
		var t1 := (low - start_axis) / step_axis
		var t2 := (high - start_axis) / step_axis
		if t1 > t2:
			var swap := t1
			t1 = t2
			t2 = swap
		tmin = maxf(tmin, t1)
		tmax = minf(tmax, t2)
		if tmin > tmax:
			return Vector2(-1.0, -1.0)
	if tmax < 0.0 or tmin > 1.0:
		return Vector2(-1.0, -1.0)
	return Vector2(tmin, tmax)


func _beam_block(world: World3D, origin: Vector3, dir: Vector3, reach: float, exclude: Array[RID]) -> Dictionary:
	var from := origin
	var traveled := 0.0
	var skipped_graze := false
	for _step in 16:
		var remain := reach - traveled
		if remain <= 0.08:
			return {}
		var query := PhysicsRayQueryParameters3D.create(from, from + dir * remain)
		query.collision_mask = 1 | 2 | 4
		query.exclude = exclude
		query.collide_with_areas = false
		var hit := world.direct_space_state.intersect_ray(query)
		if hit.is_empty():
			return {}
		var normal: Vector3 = hit.normal
		var step: float = from.distance_to(hit.position)
		# The nose can nick the slope under the muzzle. One short step stays
		# on the beam. A later floor hit is the hill, and the beam stops there.
		if normal.y > 0.4 and not skipped_graze and step < 0.7:
			skipped_graze = true
			traveled += maxf(step, 0.02) + 0.16
			from = origin + dir * minf(traveled, reach)
			continue
		var owner = _owning_cart(hit.collider)
		if owner != null and hit.collider == owner:
			var body := owner as CollisionObject3D
			if body and body.get_rid().is_valid():
				exclude.append(body.get_rid())
			traveled += maxf(step, 0.05) + 0.05
			from = hit.position + dir * 0.08
			continue
		var on_floor := normal.y > 0.45
		return {"distance": traveled + step, "cart": owner, "floor": on_floor}
	return {}


func _spawn_beam(origin: Vector3, dir: Vector3, length: float, color: Color, source: Node, speed: float) -> void:
	var host := get_tree().current_scene
	if host == null:
		return
	var tracer := _take_tracer(host)
	tracer.origin = origin
	tracer.direction = dir
	tracer.full_length = length
	tracer.span = length
	tracer.source = source
	tracer.speed = speed
	tracer.life = 0.32
	tracer.remain = tracer.life
	tracer.root.visible = true
	tracer.beam.visible = true
	tracer.burst.visible = true
	tracer.muzzle.visible = true
	tracer.burst.scale = Vector3.ONE
	_paint_tracer(tracer, color, randf() * 40.0, length)
	var basis := _aim_basis(dir)
	tracer.beam.global_transform = Transform3D(basis, origin + dir * (length * 0.5))
	tracer.muzzle.global_position = origin
	tracer.burst.global_transform = Transform3D(basis, origin + dir * length)
	_pulse_shot(origin + dir * length, color.lerp(Color.WHITE, 0.55))
	_tracers.append(tracer)
	_fit_beam(tracer)


func _take_tracer(host: Node) -> Tracer:
	while not _beam_pool.is_empty():
		var reused: Tracer = _beam_pool.pop_back() as Tracer
		if reused != null and reused.root != null and is_instance_valid(reused.root):
			return reused
	return _make_tracer(host)


func _make_tracer(host: Node) -> Tracer:
	_shared_beam_meshes()
	var tracer := Tracer.new()
	var root := Node3D.new()
	root.name = "LaserBeam"
	host.add_child(root)
	tracer.root = root
	var beam := Node3D.new()
	beam.name = "Beam"
	root.add_child(beam)
	tracer.beam = beam
	_add_glow_cylinder(beam, tracer, _beam_core, 1.0)
	_add_glow_cylinder(beam, tracer, _beam_glow, 1.0)
	var muzzle := _add_glow_sphere(root, tracer, 0.36)
	tracer.muzzle = muzzle
	var burst := Node3D.new()
	burst.name = "Burst"
	root.add_child(burst)
	tracer.burst = burst
	_add_glow_sphere(burst, tracer, 0.58)
	_add_glow_sphere(burst, tracer, 1.05)
	_add_impact_streaks(burst, tracer)
	return tracer


func _shared_beam_meshes() -> void:
	if _beam_core != null:
		return
	_beam_core = CylinderMesh.new()
	_beam_core.top_radius = 0.21
	_beam_core.bottom_radius = 0.21
	_beam_core.height = 1.0
	_beam_core.radial_segments = 10
	_beam_core.rings = 1
	_beam_core.cap_top = false
	_beam_core.cap_bottom = false
	_beam_glow = CylinderMesh.new()
	_beam_glow.top_radius = 0.58
	_beam_glow.bottom_radius = 0.58
	_beam_glow.height = 1.0
	_beam_glow.radial_segments = 10
	_beam_glow.rings = 1
	_beam_glow.cap_top = false
	_beam_glow.cap_bottom = false
	_beam_flash = SphereMesh.new()
	_beam_flash.radius = 1.0
	_beam_flash.height = 2.0
	_beam_flash.radial_segments = 12
	_beam_flash.rings = 8
	_beam_spark = CylinderMesh.new()
	_beam_spark.top_radius = 0.03
	_beam_spark.bottom_radius = 0.08
	_beam_spark.height = 0.85
	_beam_spark.radial_segments = 6
	_beam_spark.rings = 1
	_beam_spark.cap_top = false
	_beam_spark.cap_bottom = false


func _pulse_shot(at: Vector3, color: Color) -> void:
	var host := get_tree().current_scene
	if host == null:
		return
	# A dynamic omni on the cave lava relights the whole view for one frame.
	if _down_in_lower(host, at):
		_shot_energy = 0.0
		if _shot_light != null and is_instance_valid(_shot_light):
			_shot_light.light_energy = 0.0
		return
	if _shot_light == null or not is_instance_valid(_shot_light):
		_shot_light = OmniLight3D.new()
		_shot_light.name = "LaserFlash"
		_shot_light.shadow_enabled = false
		_shot_light.light_bake_mode = Light3D.BAKE_DISABLED
		_shot_light.light_specular = 0.0
		_shot_light.omni_range = 4.5
		_shot_light.omni_attenuation = 1.8
		host.add_child(_shot_light)
	_shot_light.global_position = at
	_shot_light.light_color = color
	_shot_energy = 1.6
	_shot_light.light_energy = _shot_energy


func _free_tracer(tracer) -> void:
	if tracer != null and tracer.root != null and is_instance_valid(tracer.root):
		tracer.root.queue_free()


func _aim_basis(dir: Vector3) -> Basis:
	var up := Vector3.UP
	if absf(dir.dot(Vector3.UP)) > 0.92:
		up = Vector3.RIGHT
	return Basis.looking_at(dir, up) * Basis(Vector3.RIGHT, PI * 0.5)


func _add_glow_cylinder(root: Node3D, tracer, bolt: CylinderMesh, unit_span: float) -> void:
	var mesh := MeshInstance3D.new()
	mesh.mesh = bolt
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mesh.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	mesh.material_override = _glow_material(tracer, Color.WHITE, 1.0, 1.0, 1.0, 0.0, 1.0, unit_span)
	root.add_child(mesh)
	tracer.tubes.append(mesh)


func _add_glow_sphere(root: Node3D, tracer, radius: float) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	mesh.mesh = _beam_flash
	mesh.scale = Vector3.ONE * radius
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mesh.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	mesh.material_override = _glow_material(tracer, Color.WHITE, 1.0, 1.0, 1.0, 0.0, radius * 8.0, 0.0)
	root.add_child(mesh)
	return mesh


func _add_impact_streaks(burst: Node3D, tracer) -> void:
	var rays: Array[Vector3] = [
		Vector3(1.0, -0.35, 0.15),
		Vector3(-0.85, -0.25, 0.45),
		Vector3(0.2, -0.4, 1.0),
		Vector3(-0.25, -0.15, -1.0),
	]
	for aim in rays:
		var raw: Vector3 = aim
		var dir: Vector3 = raw.normalized()
		var mesh := MeshInstance3D.new()
		mesh.mesh = _beam_spark
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mesh.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		mesh.material_override = _beam_material(tracer, Color(1.0, 1.0, 1.0, 0.9), Color.WHITE, 6.0, true)
		mesh.transform = Transform3D(_aim_basis(dir), dir * 0.42)
		burst.add_child(mesh)


func _glow_material(tracer, color: Color, energy: float, softness: float, alpha_scale: float, seed: float, beam_length: float, unit_span: float) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = _LaserShader
	material.set_shader_parameter("beam_color", color)
	material.set_shader_parameter("energy", energy)
	material.set_shader_parameter("fade", 1.0)
	material.set_shader_parameter("seed", seed)
	material.set_shader_parameter("beam_length", beam_length)
	material.set_shader_parameter("softness", softness)
	material.set_shader_parameter("alpha_scale", alpha_scale)
	material.set_shader_parameter("unit_span", unit_span)
	tracer.mats.append(material)
	tracer.colors.append(color)
	tracer.energies.append(energy)
	return material


func _paint_tracer(tracer, color: Color, seed: float, length: float) -> void:
	var hot := color.lerp(Color.WHITE, 0.55)
	var specs: Array[Color] = [hot, color, hot, hot, color]
	var energy: Array[float] = [10.5, 4.2, 8.0, 10.0, 4.2]
	var softness: Array[float] = [1.05, 2.15, 0.9, 0.75, 1.8]
	var alpha_scale: Array[float] = [1.0, 0.55, 1.0, 1.0, 0.42]
	var seeds: Array[float] = [seed, seed + 1.7, seed, seed + 3.0, seed + 4.0]
	var lengths: Array[float] = [length, length, 8.0, 8.0, 8.0]
	var spans: Array[float] = [1.0, 1.0, 0.0, 0.0, 0.0]
	var count: int = specs.size()
	if count > tracer.mats.size():
		count = tracer.mats.size()
	for index in count:
		var item = tracer.mats[index]
		if not (item is ShaderMaterial):
			continue
		var glow: ShaderMaterial = item
		glow.set_shader_parameter("beam_color", specs[index])
		glow.set_shader_parameter("energy", energy[index])
		glow.set_shader_parameter("fade", 1.0)
		glow.set_shader_parameter("seed", seeds[index])
		glow.set_shader_parameter("softness", softness[index])
		glow.set_shader_parameter("alpha_scale", alpha_scale[index])
		glow.set_shader_parameter("beam_length", lengths[index])
		glow.set_shader_parameter("unit_span", spans[index])
		tracer.colors[index] = specs[index]
		tracer.energies[index] = energy[index]
	for index in tracer.mats.size():
		if index < count:
			continue
		var item = tracer.mats[index]
		if item is StandardMaterial3D:
			var material: StandardMaterial3D = item
			var tint := Color(hot.r, hot.g, hot.b, 0.9)
			material.albedo_color = tint
			material.emission = hot.lerp(Color.WHITE, 0.4)
			material.emission_energy_multiplier = 6.0
			tracer.colors[index] = tint
			tracer.energies[index] = 6.0


func _beam_material(tracer, albedo: Color, emission: Color, energy: float, additive: bool) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = albedo
	material.emission_enabled = true
	material.emission = emission
	material.emission_energy_multiplier = energy
	material.cull_mode = BaseMaterial3D.CULL_BACK
	if additive or albedo.a < 0.99:
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	tracer.mats.append(material)
	tracer.colors.append(albedo)
	tracer.energies.append(energy)
	return material


func _move_tracers(delta: float) -> void:
	var kept: Array = []
	for tracer in _tracers:
		if tracer.root == null or not is_instance_valid(tracer.root):
			continue
		tracer.remain -= delta
		if tracer.remain <= 0.0:
			tracer.root.visible = false
			tracer.source = null
			_beam_pool.append(tracer)
			continue
		_fit_beam(tracer)
		var fade := clampf(tracer.remain / tracer.life, 0.0, 1.0)
		var punch := lerpf(0.7, 1.18, fade)
		if tracer.beam and is_instance_valid(tracer.beam):
			var span := maxf(float(tracer.span), 0.12)
			tracer.beam.scale = Vector3(punch, span, punch)
		if tracer.burst and is_instance_valid(tracer.burst):
			var pop := lerpf(1.55, 0.72, fade)
			tracer.burst.scale = Vector3.ONE * pop
		for index in tracer.mats.size():
			var item = tracer.mats[index]
			if item is ShaderMaterial:
				var glow: ShaderMaterial = item
				glow.set_shader_parameter("fade", fade)
			elif item is StandardMaterial3D:
				var material: StandardMaterial3D = item
				var base: Color = tracer.colors[index]
				material.albedo_color = Color(base.r, base.g, base.b, base.a * fade)
				material.emission_energy_multiplier = float(tracer.energies[index]) * fade
		kept.append(tracer)
	_tracers = kept
	if _shot_light != null and is_instance_valid(_shot_light):
		_shot_energy = maxf(_shot_energy - delta * 5.0, 0.0)
		_shot_light.light_energy = _shot_energy


func _fit_beam(tracer) -> void:
	if tracer.beam == null or not is_instance_valid(tracer.beam):
		return
	var origin: Vector3 = tracer.origin
	var dir: Vector3 = tracer.direction
	var reach: float = tracer.full_length
	var age: float = float(tracer.life) - float(tracer.remain)
	var lead: float = maxf(float(tracer.speed), 0.0) * age
	var source: Node = tracer.source
	if source != null and is_instance_valid(source) and source.has_method("body_muzzle"):
		var muzzle: Vector3 = source.call("body_muzzle")
		lead = maxf(lead, (muzzle - origin).dot(dir))
	lead = clampf(lead, 0.0, reach)
	var span := _visible_span(origin, dir, reach, source)
	var start := maxf(span.x, lead)
	var finish := span.y
	var length := finish - start
	var show := length > 0.12
	tracer.span = maxf(length, 0.12)
	tracer.beam.visible = show
	if tracer.burst and is_instance_valid(tracer.burst):
		tracer.burst.visible = show
	if tracer.muzzle and is_instance_valid(tracer.muzzle):
		tracer.muzzle.visible = show
		tracer.muzzle.global_position = origin + dir * start
	if not show:
		return
	var basis := _aim_basis(dir)
	var mid := origin + dir * (start + length * 0.5)
	tracer.beam.global_transform = Transform3D(basis, mid)
	tracer.beam.scale = Vector3(1.0, maxf(length, 0.12), 1.0)
	for tube in tracer.tubes:
		var mesh_node: MeshInstance3D = tube as MeshInstance3D
		if mesh_node == null or not is_instance_valid(mesh_node):
			continue
		var glow: ShaderMaterial = mesh_node.material_override as ShaderMaterial
		if glow:
			glow.set_shader_parameter("beam_length", length)
	if tracer.burst and is_instance_valid(tracer.burst):
		tracer.burst.global_transform = Transform3D(basis, origin + dir * finish)


func _apply_hit(attacker, target, amount: int) -> void:
	var live := _phase == PHASE_HUNT
	if not live or amount <= 0:
		return
	if attacker == null or target == null or attacker == target:
		return
	var attacker_alive := bool(attacker.alive)
	var target_alive := bool(target.alive)
	var same_team := int(attacker.team) == int(target.team)
	if not attacker_alive or not target_alive or same_team:
		return
	if _hunter_guarded(target):
		return
	var pool := maxi(int(target.hits_per_heart), 1)
	_commit_damage(attacker, target, amount, pool)


func _commit_damage(attacker, target, amount: int, pool: int) -> void:
	if target == null or amount <= 0 or not bool(target.alive):
		return
	if pool <= 0:
		pool = maxi(int(target.hits_per_heart), 1)
	_play_cart_sfx(target.cart, "damage")
	var fill := int(target.heart_fill) + amount
	target.heart_fill = fill
	while bool(target.alive) and fill >= pool:
		fill -= pool
		var hearts := int(target.hearts) - 1
		target.hearts = hearts
		target.heart_fill = fill
		if hearts <= 0:
			target.hearts = 0
			target.heart_fill = 0
			target.alive = false
			if attacker != null and attacker != target:
				attacker.kills = int(attacker.kills) + 1
				if int(attacker.team) == 0 and int(target.team) == 2:
					attacker.ghost_kills = int(attacker.ghost_kills) + 1
			if target.cart and is_instance_valid(target.cart):
				target.cart.drive_locked = true
				target.cart.drive_throttle = 0.0
				target.cart.drive_steer = 0.0
				if target.cart.has_method("present_death"):
					target.cart.call("present_death")
			if not _applying_remote:
				_publish_hit(attacker, target, amount, pool, "pool")
			_check_wipe()
			_refresh_roster()
			_refresh_own_hearts(_local())
			return
	if not _applying_remote:
		_publish_hit(attacker, target, amount, pool, "pool")
	_refresh_roster()
	_refresh_own_hearts(_local())


func _check_wipe() -> void:
	if _shared_follow():
		return
	if _winner_team >= 0:
		return
	if _phase != PHASE_PLAN and _phase != PHASE_HUNT:
		return
	# Hunters wiped: ghosts win. Hiders wiped: hunters win.
	if _alive_on(0) <= 0:
		_declare(2)
	elif _alive_on(1) <= 0:
		_declare(0)


func _strength(fighter) -> int:
	if fighter.team == 2:
		return 1
	if fighter.team == 0:
		return 1 + int(fighter.damage)
	return 0


func _lock_everyone() -> void:
	for fighter in _fighters:
		_lock_fighter(fighter)


func _lock_fighter(fighter) -> void:
	if fighter == null or fighter.stats_locked:
		return
	if fighter.bot and fighter.team == 0 and not bool(fighter.stats_rolled):
		_roll_stats(fighter)
		fighter.stats_rolled = true
	fighter.stats_locked = true
	if fighter.team == 0:
		fighter.hits_per_heart = mini(3, 1 + int(fighter.defense))
		if fighter.cart and is_instance_valid(fighter.cart) and fighter.cart.has_method("apply_loadout"):
			fighter.cart.call("apply_loadout", int(fighter.defense), int(fighter.speed))
	else:
		fighter.hits_per_heart = 1
	_send_load(fighter)


func _roll_stats(fighter) -> void:
	fighter.defense = 0
	fighter.speed = 0
	fighter.damage = 0
	fighter.points_left = 5
	while fighter.points_left > 0:
		var roll := randi() % 3
		if roll == 1 and fighter.speed >= 10:
			roll = 2
		if roll == 0:
			fighter.defense += 1
		elif roll == 1:
			fighter.speed += 1
		else:
			fighter.damage += 1
		fighter.points_left -= 1


func _spend(stat: String, direction: int) -> void:
	var local = _local()
	if local == null or local.team != 0 or local.stats_locked or _phase != PHASE_PLAN:
		return
	var value := 0
	if stat == "defense":
		value = int(local.defense)
	elif stat == "speed":
		value = int(local.speed)
	else:
		value = int(local.damage)
	if direction > 0:
		if local.points_left <= 0:
			return
		if stat == "speed" and value >= 10:
			return
		value += 1
		local.points_left -= 1
	else:
		if value <= 0:
			return
		value -= 1
		local.points_left += 1
	if stat == "defense":
		local.defense = value
	elif stat == "speed":
		local.speed = value
	else:
		local.damage = value
	if local.cart != null and is_instance_valid(local.cart) and local.cart.has_method("apply_loadout"):
		local.cart.call("apply_loadout", int(local.defense), int(local.speed))
	_send_load(local)
	_refresh_hud()


func _on_lock_pressed() -> void:
	var local = _local()
	if local and local.team == 0 and _phase == PHASE_PLAN:
		_lock_fighter(local)
		_refresh_hud()


func _set_drive_locked(on: bool) -> void:
	for fighter in _fighters:
		if fighter.cart and is_instance_valid(fighter.cart):
			var hold := on or not bool(fighter.alive) or bool(fighter.dummy)
			var turn_only := false
			if _phase == PHASE_PLAN and int(fighter.team) == 0 and bool(fighter.alive) and not bool(fighter.dummy):
				if bool(fighter.bot):
					hold = true
				else:
					hold = false
					turn_only = true
			fighter.cart.drive_locked = hold
			fighter.cart.park_throttle = turn_only
			if hold or turn_only:
				fighter.cart.drive_throttle = 0.0
				if hold:
					fighter.cart.drive_steer = 0.0
				if _phase == PHASE_PLAN and int(fighter.team) == 0:
					fighter.cart.velocity = Vector3.ZERO


func _alive_on(team: int) -> int:
	var count := 0
	for fighter in _fighters:
		if fighter.team == team and fighter.alive and not fighter.dummy:
			count += 1
	return count


func _fighter_within(source, team: int, reach: float):
	var best = null
	var best_distance := reach + 1.0
	if source == null or source.cart == null or not is_instance_valid(source.cart):
		return null
	var origin: Vector3 = source.cart.global_position
	for other in _fighters:
		if other == source or not bool(other.alive) or bool(other.dummy) or int(other.team) != team:
			continue
		if other.cart == null or not is_instance_valid(other.cart):
			continue
		var spot: Vector3 = other.cart.global_position
		# A cart on another Silicon deck is not in front of the nose.
		if not _BotBrain.shares_floor(_on_silicon(), origin.y, spot.y, float(_BotBrain.DECK_SHOT)):
			continue
		var flat := Vector2(origin.x - spot.x, origin.z - spot.z)
		var distance := flat.length()
		if distance > reach or distance >= best_distance:
			continue
		best_distance = distance
		best = other
	return best


func _nearest_fighter(source, team: int):
	var best = null
	var best_distance := 100000.0
	if source == null or source.cart == null or not is_instance_valid(source.cart):
		return null
	for other in _fighters:
		if other == source or not other.alive or other.dummy or other.team != team:
			continue
		if other.cart == null or not is_instance_valid(other.cart):
			continue
		var from_pos: Vector3 = source.cart.global_position
		var to_pos: Vector3 = other.cart.global_position
		var distance := from_pos.distance_to(to_pos)
		if distance < best_distance:
			best_distance = distance
			best = other
	return best


func _local():
	# Party humans are not bots. The first of those is the leader, so a
	# follower window would watch and broadcast that cart.
	for fighter in _fighters:
		if fighter.bot or fighter.party_remote:
			continue
		return fighter
	return null


func _fighter_for(cart: Node):
	if cart == null:
		return null
	for fighter in _fighters:
		if fighter.cart == cart:
			return fighter
	return null


func _owning_cart(collider: Object) -> Node:
	var node := collider as Node
	while node:
		if node is CharacterBody3D and node.get("team") != null:
			return node
		node = node.get_parent()
	return null


func _collect_rids(node: Node, into: Array[RID]) -> void:
	if node is CollisionObject3D:
		var body := node as CollisionObject3D
		if body.get_rid().is_valid():
			into.append(body.get_rid())
	for child in node.get_children():
		_collect_rids(child, into)


func _gather_marker(scene: Node, marks: Array[Node3D]) -> Node3D:
	if str(scene.name) == "The Caldera of Chicken Little":
		for marker in marks:
			if is_finite(_top_ground(scene, marker.global_position, marker.global_position.y)):
				return marker
	return marks[0]


func _seat_on_top(scene: Node, spot: Vector3, surface_y: float) -> Vector3:
	var ground := _top_ground(scene, spot, surface_y)
	if is_finite(ground):
		return Vector3(spot.x, ground + 0.6, spot.z)
	var step := 10.0
	for ring in 8:
		for spoke in 8:
			var angle := float(spoke) * TAU / 8.0
			var reach := step * float(ring + 1)
			var try_spot := spot + Vector3(cos(angle) * reach, 0.0, sin(angle) * reach)
			ground = _top_ground(scene, try_spot, surface_y)
			if is_finite(ground):
				return Vector3(try_spot.x, ground + 0.6, try_spot.z)
	return Vector3(spot.x, NAN, spot.z)


func _top_ground(scene: Node, spot: Vector3, surface_y: float) -> float:
	var top := scene.get_node_or_null("Terrain3D")
	if top == null:
		return NAN
	var data = top.get("data")
	if data == null or not bool(data.has_regionp(spot)):
		return NAN
	if bool(data.get_control_hole(spot)):
		return NAN
	var ground := float(data.get_height(spot))
	if not is_finite(ground):
		return NAN
	if absf(ground - surface_y) > 40.0:
		return NAN
	return ground


# Live browsers share one phase clock and one hit log. The shooter still
# resolves the beam locally, then the other browser applies that same hit.
func _shared_live() -> bool:
	if DisplayServer.get_name() == "headless":
		return false
	if _party_plan.size() < 2:
		return false
	return Account.has_method("post_hit")


func _match_authority_name() -> String:
	if _queue_leader != "":
		return _queue_leader
	if Account.has_method("party_leader_name"):
		var party_lead := str(Account.party_leader_name())
		if party_lead != "":
			return party_lead
	for entry in _party_plan:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var seat_name := str(entry.get("name", ""))
		if seat_name != "":
			return seat_name
	return _queue_self


func _i_lead_match() -> bool:
	if _queue_self == "":
		return false
	return _queue_name_key(_match_authority_name()) == _queue_name_key(_queue_self)


func _shared_lead() -> bool:
	return _shared_live() and _i_lead_match()


func _shared_follow() -> bool:
	if not _shared_live() or _i_lead_match():
		return false
	# No clock for a few seconds means the leader's browser is gone.
	# This client finishes the round on its own instead of waiting forever.
	var now := float(Time.get_unix_time_from_system())
	var heard := _clock_heard
	if heard <= 0.0:
		heard = _boot_at
	return now - heard <= 3.0


func _fighter_named(raw: String):
	if raw == "":
		return null
	var key := _queue_name_key(raw)
	for fighter in _fighters:
		if _queue_name_key(str(fighter.display_name)) == key:
			return fighter
	return null


func _pull_shared_match() -> void:
	if not _shared_live() or not Account.has_method("match_clock"):
		return
	_apply_shared_clock(Account.match_clock())
	_apply_shared_hits(Account.match_hits())
	_apply_shared_loads(Account.match_loads())


func _apply_shared_clock(row: Dictionary) -> void:
	if _shared_lead() or row.is_empty() or not row.has("phase"):
		return
	var at := float(row.get("at", 0.0))
	# The same clock is still in the store on later frames. Applying it again
	# would pin the countdown to that old second.
	if at < _boot_at - 1.0 or at <= _clock_at:
		return
	var round_id := str(row.get("round", ""))
	if round_id != "" and round_id != _match_round:
		_match_round = round_id
		_seen_hits.clear()
		_seen_loads.clear()
	_clock_at = at
	_clock_heard = float(Time.get_unix_time_from_system())
	var phase := int(row.get("phase", _phase))
	var left := float(row.get("time", _time_left))
	var winner := int(row.get("winner", -1))
	var guard := float(row.get("guard", _hunter_guard))
	_enter_shared_phase(phase, left, winner, guard)


func _enter_shared_phase(phase: int, left: float, winner: int, guard: float) -> void:
	if winner >= 0 and _winner_team < 0:
		_winner_team = winner
	if phase == _phase:
		_time_left = left
		if phase == PHASE_HUNT:
			_hunter_guard = guard
		return
	if phase == PHASE_PLAN:
		if _phase == PHASE_INTRO:
			_finish_intro()
		_time_left = left
		return
	if phase == PHASE_TO_HUNT:
		if _phase == PHASE_INTRO:
			_finish_intro()
		if _phase == PHASE_PLAN:
			_lock_everyone()
			_start_count(PHASE_TO_HUNT)
		_time_left = left
		return
	if phase == PHASE_HUNT:
		if _phase == PHASE_INTRO:
			_finish_intro()
		if _phase == PHASE_PLAN:
			_lock_everyone()
		if _phase != PHASE_HUNT:
			_begin_hunt()
		_time_left = left
		_hunter_guard = guard
		return
	if phase == PHASE_TO_END:
		if _phase == PHASE_INTRO:
			_finish_intro()
		if _phase == PHASE_PLAN or _phase == PHASE_HUNT or _phase == PHASE_TO_HUNT:
			_start_count(PHASE_TO_END)
		_time_left = left
		return
	if phase == PHASE_TALLY:
		if _phase != PHASE_TALLY:
			_show_tally()
		return
	_phase = phase
	_time_left = left


func _apply_shared_hits(hits: Dictionary) -> void:
	if _match_round == "":
		return
	for id in hits.keys():
		var row = hits[id]
		if typeof(row) != TYPE_DICTIONARY:
			continue
		var key := str(id)
		if _seen_hits.has(key):
			continue
		var hit_round := str(row.get("round", ""))
		if hit_round != _match_round:
			continue
		if float(row.get("at", 0.0)) < _boot_at - 1.0:
			continue
		if _fighter_named(str(row.get("to", ""))) == null:
			continue
		_seen_hits[key] = true
		_apply_one_hit(row)


func _apply_one_hit(row: Dictionary) -> void:
	var target = _fighter_named(str(row.get("to", "")))
	if target == null or not bool(target.alive):
		return
	var kind := str(row.get("kind", "pool"))
	if kind == "left":
		return
	_applying_remote = true
	if kind == "heart":
		var cart: CharacterBody3D = target.cart as CharacterBody3D
		if cart != null:
			_lose_lava_life(target, cart)
	else:
		var pool := int(row.get("pool", 1))
		if pool > 0:
			target.hits_per_heart = pool
		if target.cart != null and is_instance_valid(target.cart) and target.cart.has_method("flash_hit"):
			target.cart.call("flash_hit")
		var attacker = _fighter_named(str(row.get("from", "")))
		_commit_damage(attacker, target, int(row.get("amount", 1)), pool)
	_applying_remote = false


func _apply_shared_loads(loads: Dictionary) -> void:
	var local = _local()
	for key in loads.keys():
		var row = loads[key]
		if typeof(row) != TYPE_DICTIONARY:
			continue
		var at := float(row.get("at", 0.0))
		if at < _boot_at - 1.0:
			continue
		if float(_seen_loads.get(str(key), 0.0)) >= at:
			continue
		var fighter = _fighter_named(str(row.get("n", "")))
		if fighter == null:
			continue
		if local != null and fighter == local:
			continue
		if bool(fighter.bot) and not _shared_follow():
			continue
		_seen_loads[str(key)] = at
		var defense := int(row.get("def", fighter.defense))
		var speed := int(row.get("spd", fighter.speed))
		var changed := defense != int(fighter.defense) or speed != int(fighter.speed)
		fighter.defense = defense
		fighter.speed = speed
		fighter.damage = int(row.get("dmg", fighter.damage))
		fighter.stats_locked = bool(row.get("locked", fighter.stats_locked))
		var hits := int(row.get("hits", 0))
		if hits > 0:
			fighter.hits_per_heart = hits
		if changed and fighter.cart != null and is_instance_valid(fighter.cart) and fighter.cart.has_method("apply_loadout"):
			fighter.cart.call("apply_loadout", defense, speed)


func _publish_shared_clock(delta: float) -> void:
	if not _shared_lead():
		return
	_clock_send -= delta
	if _clock_send > 0.0:
		return
	_clock_send = 0.25
	_send_clock()


func _send_clock() -> void:
	if not _shared_lead() or not Account.has_method("post_clock"):
		return
	if _match_round == "":
		_match_round = "%d" % int(_boot_at * 1000.0)
	Account.post_clock({
		"round": _match_round,
		"phase": _phase,
		"time": _time_left,
		"winner": _winner_team,
		"guard": _hunter_guard,
		"at": float(Time.get_unix_time_from_system()),
		"boot": _boot_at,
	})


func _publish_loadout(delta: float) -> void:
	if not _shared_live():
		return
	_load_send -= delta
	if _load_send > 0.0:
		return
	_load_send = 1.0
	var local = _local()
	if local != null:
		_send_load(local)
	if not _shared_lead():
		return
	for fighter in _fighters:
		if bool(fighter.bot):
			_send_load(fighter)


func _send_load(fighter) -> void:
	if not _shared_live() or fighter == null or not Account.has_method("post_load"):
		return
	var name := str(fighter.display_name)
	if name == "":
		return
	var hits := 1
	if int(fighter.team) == 0:
		hits = mini(3, 1 + int(fighter.defense))
	Account.post_load({
		"n": name,
		"def": int(fighter.defense),
		"spd": int(fighter.speed),
		"dmg": int(fighter.damage),
		"hits": hits,
		"locked": bool(fighter.stats_locked),
		"at": float(Time.get_unix_time_from_system()),
	})


func _publish_hit(attacker, target, amount: int, pool: int, kind: String) -> void:
	if _applying_remote or not _shared_live() or target == null:
		return
	if not Account.has_method("post_hit"):
		return
	_hit_serial += 1
	var who := _queue_self
	if who == "":
		who = str(target.display_name)
	var id := "%s|%s|%d" % [_queue_name_key(who), _match_round, _hit_serial]
	_seen_hits[id] = true
	var from_name := ""
	if attacker != null:
		from_name = str(attacker.display_name)
	Account.post_hit({
		"id": id,
		"to": str(target.display_name),
		"from": from_name,
		"amount": amount,
		"pool": pool,
		"kind": kind,
		"at": float(Time.get_unix_time_from_system()),
		"round": _match_round,
	})


# The shooter already drew this beam. Other browsers only draw it.
# Damage stays on the hit message, so a beam never applies a second hit.
func _publish_beam(fighter, origin: Vector3, dir: Vector3, length: float, speed: float) -> void:
	if not _shared_live() or fighter == null or not Account.has_method("post_beam"):
		return
	_beam_serial += 1
	var who := str(fighter.display_name)
	var id := "%s|%d|%d" % [_queue_name_key(who), Time.get_ticks_msec(), _beam_serial]
	_remember_beam(id)
	Account.post_beam({
		"id": id,
		"who": who,
		"team": clampi(int(fighter.team), 0, 2),
		"o": [snappedf(origin.x, 0.01), snappedf(origin.y, 0.01), snappedf(origin.z, 0.01)],
		"d": [snappedf(dir.x, 0.001), snappedf(dir.y, 0.001), snappedf(dir.z, 0.001)],
		"n": snappedf(length, 0.01),
		"s": snappedf(speed, 0.1),
	})


func show_remote_beam(row: Dictionary) -> void:
	if _phase != PHASE_HUNT:
		return
	var id := str(row.get("id", ""))
	if id != "" and _seen_beams.has(id):
		return
	if id != "":
		_remember_beam(id)
	var origin_raw = row.get("o")
	var dir_raw = row.get("d")
	if typeof(origin_raw) != TYPE_ARRAY or typeof(dir_raw) != TYPE_ARRAY:
		return
	var origin_nums: Array = origin_raw
	var dir_nums: Array = dir_raw
	if origin_nums.size() < 3 or dir_nums.size() < 3:
		return
	var origin := Vector3(float(origin_nums[0]), float(origin_nums[1]), float(origin_nums[2]))
	var dir := Vector3(float(dir_nums[0]), float(dir_nums[1]), float(dir_nums[2]))
	if not origin.is_finite() or not dir.is_finite() or dir.length_squared() < 0.0001:
		return
	dir = dir.normalized()
	var length := clampf(float(row.get("n", 0.0)), 0.0, LASER_RANGE)
	if length < 0.2:
		return
	var team := clampi(int(row.get("team", 0)), 0, 2)
	var speed := maxf(float(row.get("s", 0.0)), 0.0)
	var source: Node = null
	var fighter = _fighter_named(str(row.get("who", "")))
	if fighter != null and fighter.cart != null and is_instance_valid(fighter.cart):
		source = fighter.cart
		_play_cart_sfx(source, "laser")
	_spawn_beam(origin, dir, length, TEAM_COLOR[team], source, speed)


func _remember_beam(id: String) -> void:
	if id == "":
		return
	var now := Time.get_ticks_msec()
	_seen_beams[id] = now
	if _seen_beams.size() <= 64:
		return
	var drop: Array[String] = []
	for key in _seen_beams.keys():
		if now - int(_seen_beams[key]) > 2000:
			drop.append(str(key))
	for key in drop:
		_seen_beams.erase(key)


# Follower bots are puppets. The leader's pose moves them, and mask 0
# keeps that pose from fighting the local player's slide.
func _puppet_shared_bots() -> void:
	var follow := _shared_follow()
	if follow == _puppet_follow:
		return
	_puppet_follow = follow
	for fighter in _fighters:
		if not bool(fighter.bot):
			continue
		var cart = fighter.cart
		if cart == null or not is_instance_valid(cart):
			continue
		if follow:
			fighter.party_remote = true
			cart.party_remote = true
			cart.play_driver = false
			cart.collision_layer = 1
			cart.collision_mask = 0
		elif bool(fighter.party_remote):
			fighter.party_remote = false
			cart.party_remote = false
			cart.collision_layer = 1
			cart.collision_mask = 1


func _sync_party_poses(delta: float) -> void:
	if _party_plan.size() < 2 or not Account.has_method("announce_pose") or not Account.has_method("take_pose"):
		return
	_puppet_shared_bots()
	_pose_send -= delta
	if _pose_send <= 0.0:
		_pose_send = 0.1
		var rows: Array = []
		if Account.has_method("stage_pose"):
			_paint_resend += 1
			var retry := _paint_resend >= 30
			if retry:
				_paint_resend = 0
			_paint_force = retry
			var local = _local()
			if local != null and local.cart != null and is_instance_valid(local.cart):
				var body: Node3D = local.cart
				var quat := body.global_transform.basis.get_rotation_quaternion()
				var posed: Dictionary = _stage_cart_pose(body, str(local.display_name), quat)
				if not posed.is_empty():
					rows.append(posed)
			if _shared_lead():
				var bot_slot := 0
				var bot_count := 0
				for bot in _fighters:
					if bool(bot.bot) and bot.cart != null and is_instance_valid(bot.cart):
						bot_count += 1
				for bot in _fighters:
					if not bool(bot.bot) or bot.cart == null or not is_instance_valid(bot.cart):
						continue
					var bot_body: Node3D = bot.cart
					var bot_quat := bot_body.global_transform.basis.get_rotation_quaternion()
					# One bot retries a missed picture per cycle. Changed paint still sends at once.
					_paint_force = retry and bot_count > 0 and bot_slot == _paint_bot_cursor % bot_count
					bot_slot += 1
					var bot_row: Dictionary = _stage_cart_pose(bot_body, str(bot.display_name), bot_quat)
					if not bot_row.is_empty():
						rows.append(bot_row)
				if retry and bot_count > 0:
					_paint_bot_cursor = (_paint_bot_cursor + 1) % bot_count
			_paint_force = false
		if not rows.is_empty() and Account.has_method("flush_poses"):
			Account.flush_poses(rows)
	for fighter in _fighters:
		if not bool(fighter.party_remote) or fighter.cart == null or not is_instance_valid(fighter.cart):
			continue
		var pose: Dictionary = Account.take_pose(str(fighter.display_name))
		if pose.is_empty():
			continue
		var quat := Quaternion(float(pose.get("qx", 0.0)), float(pose.get("qy", 0.0)), float(pose.get("qz", 0.0)), float(pose.get("qw", 1.0)))
		if quat.length_squared() < 0.5:
			continue
		var at := Vector3(float(pose.get("x", 0.0)), float(pose.get("y", 0.0)), float(pose.get("z", 0.0)))
		# Bots ease toward the leader's sample so a 10Hz pose does not pop.
		# A long gap is a respawn, so that one snaps.
		if bool(fighter.bot):
			var current_at: Vector3 = fighter.cart.global_position
			if current_at.distance_squared_to(at) <= 36.0:
				var blend := clampf(delta * 14.0, 0.0, 1.0)
				at = current_at.lerp(at, blend)
				var current_quat: Quaternion = fighter.cart.global_transform.basis.get_rotation_quaternion()
				quat = current_quat.slerp(quat, blend)
		# A rotation basis is scale 1. The cart scene is authored at 0.3,
		# so writing the pose straight onto the body made the other cart huge.
		var saved_scale: Vector3 = fighter.cart.scale
		fighter.cart.global_transform = Transform3D(Basis(quat), at)
		fighter.cart.scale = saved_scale
		fighter.cart.velocity = Vector3.ZERO
		if fighter.cart.has_method("show_remote_plant"):
			fighter.cart.call("show_remote_plant", int(pose.get("dg", 0)) == 1, int(pose.get("pl", 0)) == 1, float(pose.get("dt", 0.0)))
		var build = pose.get("build", null)
		if build is Array:
			var pieces: Array = build
			if not (bool(fighter.bot) and pieces.is_empty()):
				_apply_remote_build(fighter.cart, pieces, str(pose.get("build_id", "")), str(fighter.display_name))
		var shell = pose.get("shell", null)
		if shell is Array:
			var shell_rows: Array = shell
			if not (bool(fighter.bot) and shell_rows.is_empty()):
				_apply_remote_shell(fighter.cart, shell_rows, str(pose.get("shell_id", "")), str(fighter.display_name))


func _stage_cart_pose(cart: Node, who: String, quat: Quaternion) -> Dictionary:
	if who == "" or not Account.has_method("stage_pose"):
		return {}
	# Hunt moves every cart. Packing the shape, and hashing its pictures, only
	# happens when the shape changes. A slow retry still sends one full copy.
	var slot := _paint_slot(who, "body")
	var stamp := _shape_stamp(cart)
	var send_body := _paint_force or int(_body_sent.get(slot, -1)) != stamp
	var build: Array = []
	var shell: Array = []
	if send_body:
		build = _pack_build(cart, who)
		shell = _pack_shell(cart, who)
		if not _pending_paints.is_empty() and Account.has_method("share_shape_paints"):
			Account.share_shape_paints(who, _pending_paints, _pending_paint_keep)
		if not _pending_shell.is_empty() and Account.has_method("share_shell_paints"):
			Account.share_shell_paints(who, _pending_shell, _pending_shell_keep)
		_body_sent[slot] = _shape_stamp(cart)
	var posed := Account.stage_pose(who, cart.global_position, quat, build, shell, send_body)
	_stamp_plant(posed, cart)
	return posed


func _mix_stamp(hash_value: int, piece: int) -> int:
	return (hash_value * 16777619) ^ piece


func _shape_stamp(cart: Node) -> int:
	var hash_value := 17
	if cart == null:
		return hash_value
	if bool(cart.get_meta("cart_paint_dirty", false)):
		hash_value = _mix_stamp(hash_value, 88891)
	var mount := cart.get_node_or_null("UGCMount") as Node3D
	if mount == null:
		return hash_value
	for child in mount.get_children():
		var kind := _piece_kind(child)
		if kind == "" or not child is Node3D:
			continue
		var node := child as Node3D
		hash_value = _mix_stamp(hash_value, kind.hash())
		hash_value = _mix_stamp(hash_value, int(node.position.x * 100.0))
		hash_value = _mix_stamp(hash_value, int(node.position.y * 100.0))
		hash_value = _mix_stamp(hash_value, int(node.position.z * 100.0))
		var axes := node.basis
		hash_value = _mix_stamp(hash_value, int(axes.x.x * 100.0))
		hash_value = _mix_stamp(hash_value, int(axes.x.y * 100.0))
		hash_value = _mix_stamp(hash_value, int(axes.x.z * 100.0))
		hash_value = _mix_stamp(hash_value, int(axes.y.x * 100.0))
		hash_value = _mix_stamp(hash_value, int(axes.y.y * 100.0))
		hash_value = _mix_stamp(hash_value, int(axes.y.z * 100.0))
		hash_value = _mix_stamp(hash_value, int(axes.z.x * 100.0))
		hash_value = _mix_stamp(hash_value, int(axes.z.y * 100.0))
		hash_value = _mix_stamp(hash_value, int(axes.z.z * 100.0))
		if kind != "ugc" and "span" in node:
			hash_value = _mix_stamp(hash_value, int(float(node.span) * 100.0))
		hash_value = _mix_corners(hash_value, node.get("corners"))
		hash_value = _mix_numbers(hash_value, node.get("radii"))
		hash_value = _mix_numbers(hash_value, node.get("face_lifts"))
		hash_value = _mix_corners(hash_value, node.get("edge_offsets"))
		if node.has_method("paint_dirty") and bool(node.call("paint_dirty")):
			hash_value = _mix_stamp(hash_value, 99991)
	return hash_value


func _mix_corners(hash_value: int, value: Variant) -> int:
	if not (value is PackedVector3Array):
		return hash_value
	var points := value as PackedVector3Array
	for point in points:
		hash_value = _mix_stamp(hash_value, int(point.x * 100.0))
		hash_value = _mix_stamp(hash_value, int(point.y * 100.0))
		hash_value = _mix_stamp(hash_value, int(point.z * 100.0))
	return hash_value


func _mix_numbers(hash_value: int, value: Variant) -> int:
	if not (value is PackedFloat32Array):
		return hash_value
	var numbers := value as PackedFloat32Array
	for number in numbers:
		hash_value = _mix_stamp(hash_value, int(number * 100.0))
	return hash_value


func _stamp_plant(row: Dictionary, cart: Node) -> void:
	if row.is_empty() or not cart.has_method("plant_net"):
		return
	var state = cart.call("plant_net")
	if typeof(state) != TYPE_DICTIONARY:
		return
	var planted_state: Dictionary = state
	for key in planted_state.keys():
		row[key] = planted_state[key]


func _paint_slot(owner: String, slot: String) -> String:
	return "%s|%s" % [_queue_name_key(owner), slot]


func _pack_build(cart: Node, owner: String) -> Array:
	_pending_paints = []
	_pending_paint_keep = []
	var mount := cart.get_node_or_null("UGCMount") as Node3D
	if mount == null:
		return []
	var pieces: Array = []
	var index := 0
	for child in mount.get_children():
		var kind := _piece_kind(child)
		if kind == "" or not child is Node3D:
			continue
		var node := child as Node3D
		var row := {
			"k": kind,
			"p": [_pose_num(node.position.x), _pose_num(node.position.y), _pose_num(node.position.z)],
			"m": _basis_numbers(node.basis),
		}
		if kind != "ugc" and "span" in node:
			row["s"] = _pose_num(float(node.span))
		_pack_vectors(row, "c", node.get("corners"))
		_pack_floats(row, "r", node.get("radii"))
		_pack_floats(row, "f", node.get("face_lifts"))
		_pack_vectors(row, "e", node.get("edge_offsets"))
		var sent_key := _paint_slot(owner, str(index))
		var known := str(_paint_sent.get(sent_key, ""))
		var dirty := node.has_method("paint_dirty") and bool(node.call("paint_dirty"))
		if not dirty and known != "":
			row["ph"] = known
			_pending_paint_keep.append(index)
		else:
			var png := PackedByteArray()
			if node.has_method("live_paint_png"):
				var raw = node.call("live_paint_png")
				if raw is PackedByteArray:
					png = raw
			if not png.is_empty():
				var paint_hash := _bytes_key(png)
				row["ph"] = paint_hash
				_pending_paint_keep.append(index)
				if _paint_force or known != paint_hash:
					_pending_paints.append({
						"i": index,
						"h": paint_hash,
						"b": Marshalls.raw_to_base64(png),
					})
					_paint_sent[sent_key] = paint_hash
		pieces.append(row)
		index += 1
	return pieces


# Body and wheel pictures live on the cart, not on the placed shapes.
func _pack_shell(cart: Node, owner: String) -> Array:
	_pending_shell = []
	_pending_shell_keep = []
	if cart == null or not ("surface_paint" in cart):
		return []
	var shell_dirty := bool(cart.get_meta("cart_paint_dirty", false))
	if shell_dirty:
		_CartPaint.bake(cart)
		cart.set_meta("cart_paint_dirty", false)
	var paint: Dictionary = cart.surface_paint
	var shell: Array = []
	for key in paint.keys():
		var path := str(key)
		var raw = paint[key]
		if path == "" or not (raw is PackedByteArray):
			continue
		var png: PackedByteArray = raw
		if png.is_empty():
			continue
		var sent_key := _paint_slot(owner, "shell:" + path)
		var known := str(_paint_sent.get(sent_key, ""))
		var paint_hash := known
		if shell_dirty or known == "":
			paint_hash = _bytes_key(png)
		shell.append({"k": path, "h": paint_hash})
		_pending_shell_keep.append(path)
		if _paint_force or known != paint_hash:
			_pending_shell.append({
				"k": path,
				"h": paint_hash,
				"b": Marshalls.raw_to_base64(png),
			})
			_paint_sent[sent_key] = paint_hash
	return shell


func _apply_remote_shell(cart: Node, shell: Array, stamp: String, owner: String) -> void:
	if shell.is_empty() or not ("surface_paint" in cart):
		return
	if stamp == "":
		stamp = str(JSON.stringify(shell).hash())
	if str(cart.get_meta("remote_shell", "")) == stamp:
		return
	if not Account.has_method("take_shell_paint"):
		return
	var paint := {}
	var missing := false
	for entry in shell:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var path := str(entry.get("k", ""))
		var hash := str(entry.get("h", ""))
		if path == "" or hash == "":
			continue
		var bytes: PackedByteArray = Account.take_shell_paint(owner, path, hash)
		if bytes.is_empty():
			missing = true
			continue
		paint[path] = bytes
	if missing:
		return
	_CartPaint.apply_snapshot(cart, {"paint": paint, "eraser": {}})
	cart.set_meta("remote_shell", stamp)


func _piece_kind(node: Node) -> String:
	if node is EditableBox:
		return "box"
	if node is EditableTetra:
		return "tri"
	if node is EditableSphere:
		return "sphere"
	if node is UGCBox:
		return "ugc"
	return ""


func _apply_remote_build(cart: Node, build: Array, stamp: String, owner: String) -> void:
	if stamp == "":
		stamp = str(JSON.stringify(build).hash())
	if str(cart.get_meta("remote_build", "")) == stamp:
		return
	if not cart.has_method("ugc_mount"):
		return
	var mount: Node3D = cart.call("ugc_mount")
	if mount == null:
		return
	for child in mount.get_children():
		mount.remove_child(child)
		child.free()
	var index := 0
	var missing := false
	for piece in build:
		if typeof(piece) != TYPE_DICTIONARY:
			index += 1
			continue
		var item := _make_remote_piece(piece)
		if item == null:
			index += 1
			continue
		var hash := str(piece.get("ph", ""))
		if hash != "" and Account.has_method("take_shape_paint"):
			var bytes: PackedByteArray = Account.take_shape_paint(owner, index, hash)
			if bytes.is_empty():
				missing = true
			elif item is EditablePrimitive:
				(item as EditablePrimitive).paint_png = bytes
			elif item.has_method("apply_sync_paint"):
				item.call("apply_sync_paint", bytes)
		mount.add_child(item)
		var origin: Array = piece.get("p", [])
		if origin.size() >= 3:
			item.position = Vector3(float(origin[0]), float(origin[1]), float(origin[2]))
		var axes: Array = piece.get("m", [])
		if axes.size() >= 9:
			item.basis = Basis(
				Vector3(float(axes[0]), float(axes[1]), float(axes[2])),
				Vector3(float(axes[3]), float(axes[4]), float(axes[5])),
				Vector3(float(axes[6]), float(axes[7]), float(axes[8]))
			)
		index += 1
	if not missing:
		cart.set_meta("remote_build", stamp)


func _make_remote_piece(piece: Dictionary) -> Node3D:
	var kind := str(piece.get("k", ""))
	var item: Node3D = null
	if kind == "box":
		item = EditableBox.new()
	elif kind == "tri":
		item = EditableTetra.new()
	elif kind == "sphere":
		item = EditableSphere.new()
	elif kind == "ugc":
		item = UGCBox.new()
		(item as UGCBox).setup(Vector3(0.66, 0.66, 0.66))
		return item
	else:
		return null
	if piece.has("s"):
		item.set("span", float(piece.get("s", 0.66)))
	_unpack_vectors(item, "corners", piece.get("c", []))
	_unpack_floats(item, "radii", piece.get("r", []))
	_unpack_floats(item, "face_lifts", piece.get("f", []))
	_unpack_vectors(item, "edge_offsets", piece.get("e", []))
	return item


func _pack_vectors(row: Dictionary, key: String, value: Variant) -> void:
	if not (value is PackedVector3Array):
		return
	var points := value as PackedVector3Array
	if points.is_empty():
		return
	var flat: Array = []
	for point in points:
		flat.append(_pose_num(point.x))
		flat.append(_pose_num(point.y))
		flat.append(_pose_num(point.z))
	row[key] = flat


func _pack_floats(row: Dictionary, key: String, value: Variant) -> void:
	if not (value is PackedFloat32Array):
		return
	var numbers := value as PackedFloat32Array
	if numbers.is_empty():
		return
	var flat: Array = []
	for number in numbers:
		flat.append(_pose_num(number))
	row[key] = flat


func _unpack_vectors(item: Node, property: String, flat: Variant) -> void:
	if not (flat is Array) or not (property in item):
		return
	var numbers: Array = flat
	if numbers.size() < 3:
		return
	var points := PackedVector3Array()
	var index := 0
	while index + 2 < numbers.size():
		points.append(Vector3(float(numbers[index]), float(numbers[index + 1]), float(numbers[index + 2])))
		index += 3
	item.set(property, points)


func _unpack_floats(item: Node, property: String, flat: Variant) -> void:
	if not (flat is Array) or not (property in item):
		return
	var numbers: Array = flat
	if numbers.is_empty():
		return
	var packed := PackedFloat32Array()
	packed.resize(numbers.size())
	for index in numbers.size():
		packed[index] = float(numbers[index])
	item.set(property, packed)


func _basis_numbers(axes: Basis) -> Array:
	return [
		_pose_num(axes.x.x), _pose_num(axes.x.y), _pose_num(axes.x.z),
		_pose_num(axes.y.x), _pose_num(axes.y.y), _pose_num(axes.y.z),
		_pose_num(axes.z.x), _pose_num(axes.z.y), _pose_num(axes.z.z),
	]


func _bytes_key(png: PackedByteArray) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_MD5)
	ctx.update(png)
	var digest := ctx.finish()
	var text := ""
	for index in digest.size():
		text += "%02x" % int(digest[index])
	return text


func _pose_num(value: float) -> float:
	return snappedf(value, 0.0001)


func _spawn_position(scene: Node, marker: Node3D, lap: int, gather: bool = false) -> Vector3:
	var spot := marker.global_position
	if gather:
		var angle := float(lap) * TAU / 9.0
		spot += Vector3(cos(angle) * 8.0, 0.0, sin(angle) * 8.0)
		if str(scene.name) == "The Caldera of Chicken Little":
			var seated := _seat_on_top(scene, spot, marker.global_position.y)
			if is_finite(seated.y):
				return seated
			return Vector3(spot.x, marker.global_position.y + 0.6, spot.z)
	else:
		spot += Vector3(float(lap) * 3.5, 0.0, 0.0)
	var ground := _terrain_height(scene, spot)
	# Deck markers sit above an empty or lower heightmap. Keep that height.
	# Markers at the heightmap still drop onto the surface.
	if is_finite(ground) and spot.y <= ground + 1.5:
		return Vector3(spot.x, ground + 0.6, spot.z)
	return spot


func _arm_terrain(scene: Node, cart: Node3D) -> void:
	var clip_target: Node3D = cart
	if clip_target == null:
		clip_target = get_viewport().get_camera_3d()
	var web: bool = OS.has_feature("web")
	var radius: int = 128
	if web:
		radius = 64
	var top := scene.get_node_or_null("Terrain3D")
	if top != null:
		_arm_terrain_node(top, scene, clip_target, radius, web, true)
	# The lower layer is its own terrain. Without a collision target its
	# shapes never follow the cart, so a hole in the top drops straight through.
	var lower := scene.get_node_or_null("Terrain3D2")
	if lower != null:
		_arm_terrain_node(lower, scene, clip_target, radius, web, false)
	_layer_key = -1
	_layer_pending = -1
	_layer_wait = 0.0
	_lava_open = -1.0
	_lava_viewer_y = -100000.0
	_fit_caldera_layers(0.0)
	_refresh_lava_window()


func _arm_terrain_node(terrain: Node, scene: Node, clip_target: Node3D, radius: int, web: bool, top: bool) -> void:
	terrain.set("collision_layer", 1)
	terrain.set("collision_mask", 1)
	# Dynamic / Game, set before the radius so a saved Full mode cannot bake
	# every region. That bake stalled the round, and it is too large for the browser.
	terrain.set("collision_mode", 1)
	if web and top:
		terrain.set("mesh_lods", 5)
	terrain.set("collision_radius", radius)
	# The high rim is the third clipmap ring, about 1 km from the arena
	# center. Ground stops just past it. The lava mesh stops on it, instead
	# of shading the default 17 km ocean.
	if top and str(scene.name) == "The Caldera of Chicken Little":
		terrain.set("mesh_lods", 5)
		terrain.set("ocean_mesh_lods", 3)
	if clip_target != null:
		terrain.set("collision_target", clip_target)
		terrain.set("clipmap_target", clip_target)
		var cam := _clipmap_camera(clip_target)
		if cam != null and terrain.has_method("set_camera"):
			terrain.call("set_camera", cam)
	if terrain.has_method("snap"):
		terrain.call("snap")


# Draw both Caldera layers for the whole round. The cave floor stays at the
# full clipmap so the ramp and the opening shot already have a chamber.
# The lava ocean stays on. Grass still stops once the cart is deep in the
# cave, and that hide waits one extra check. The free intro camera is not
# the test point. Collision radius stays 128.
func _fit_caldera_layers(delta: float) -> void:
	if not _scene_is_caldera():
		return
	_layer_wait -= delta
	if _layer_wait > 0.0 and _layer_key >= 0:
		return
	# On the surface, look for the cave a little more often so the sea and the
	# grass can follow the cart down. The meshes stay at the same ring.
	_layer_wait = 0.1 if _layer_key == 0 else 0.25
	var scene := get_tree().current_scene
	if scene == null:
		return
	var top := scene.get_node_or_null("Terrain3D")
	var lower := scene.get_node_or_null("Terrain3D2")
	if top == null or lower == null:
		return
	var eye := _layer_eye()
	var in_cave := false
	var near_hole := false
	var data = top.get("data")
	if data != null and bool(data.has_regionp(eye)):
		var top_h := float(data.get_height(eye))
		var hole := bool(data.get_control_hole(eye))
		if hole:
			in_cave = eye.y < top_h - 2.0
			near_hole = true
		else:
			in_cave = eye.y < top_h - 4.0
	if data != null and not near_hole:
		near_hole = _hole_nearby(data, eye)
	var key := _layer_key_for(in_cave, near_hole)
	if key == _layer_key and _layer_key >= 0:
		_layer_pending = key
		return
	# Entering the cave applies on this check so the grass follows the cart.
	# Other changes wait one check. Lods stay put, so this does not rebuild
	# a clipmap. The lava ocean stays enabled.
	var opening_cave := key != 0 and (_layer_key == 0 or _layer_key < 0)
	if _layer_key >= 0 and key != _layer_pending and not opening_cave:
		_layer_pending = key
		return
	_layer_pending = key
	_layer_key = key
	var plan := _layer_plan(in_cave, near_hole)
	_show_layer(top, bool(plan.top), int(plan.top_lods), bool(plan.ocean), true)
	_show_layer(lower, bool(plan.lower), int(plan.lower_lods), false, false)
	_set_grass(top, bool(plan.grass))


func _layer_eye() -> Vector3:
	var cam := get_viewport().get_camera_3d()
	if cam != null:
		var node: Node = cam
		while node != null:
			if node is CharacterBody3D:
				return (node as Node3D).global_position
			node = node.get_parent()
	# The intro camera is free in the scene. Follow the cart so that shot
	# does not turn the grass off while it is in the chamber.
	var local = _local()
	if local != null and local.cart != null and is_instance_valid(local.cart):
		return local.cart.global_position
	if cam != null:
		return cam.global_position
	return _focus


func _hole_nearby(data: Object, eye: Vector3) -> bool:
	var reaches: Array[float] = [45.0, 90.0, 135.0, _HOLE_REACH]
	var step := 0
	while step < 12:
		var ang := TAU * float(step) / 12.0
		var flat := Vector3(cos(ang), 0.0, sin(ang))
		for reach in reaches:
			if _hole_at(data, eye + flat * reach):
				return true
		step += 1
	return false


func _hole_at(data: Object, at: Vector3) -> bool:
	if not bool(data.call("has_regionp", at)):
		return false
	return bool(data.call("get_control_hole", at))


func _layer_key_for(in_cave: bool, near_hole: bool) -> int:
	if in_cave and near_hole:
		return 3
	if in_cave:
		return 2
	if near_hole:
		return 1
	return 0


func _layer_plan(in_cave: bool, near_hole: bool) -> Dictionary:
	if in_cave and near_hole:
		return {
			"top": true,
			"lower": true,
			"top_lods": _FULL_LODS,
			"lower_lods": _FULL_LODS,
			"ocean": true,
			"grass": true,
		}
	if in_cave:
		return {
			"top": true,
			"lower": true,
			"top_lods": _CEILING_LODS,
			"lower_lods": _FULL_LODS,
			"ocean": true,
			"grass": false,
		}
	if near_hole:
		return {
			"top": true,
			"lower": true,
			"top_lods": _FULL_LODS,
			"lower_lods": _FULL_LODS,
			"ocean": true,
			"grass": true,
		}
	return {
		"top": true,
		"lower": true,
		"top_lods": _FULL_LODS,
		"lower_lods": _FULL_LODS,
		"ocean": true,
		"grass": true,
	}


func _show_layer(terrain: Node, show: bool, lods: int, ocean_on: bool, use_ocean: bool) -> void:
	var node := terrain as Node3D
	if node == null:
		return
	if show and int(node.get("mesh_lods")) != lods:
		node.set("mesh_lods", lods)
	if use_ocean and bool(node.get("ocean_enabled")) != ocean_on:
		node.set("ocean_enabled", ocean_on)
	if node.visible != show:
		node.visible = show


func _set_grass(top: Node, on: bool) -> void:
	if on == _grass_on:
		return
	_grass_on = on
	var grass := top.get_node_or_null("GrassPainter")
	if grass == null:
		return
	grass.visible = on
	for child in grass.get_children():
		var particles := child as GPUParticles3D
		if particles == null:
			continue
		particles.visible = on
		particles.emitting = on


# The lava in the holes is the top terrain ocean. The cave floor is opaque,
# so from the surface it covers that sheet. Drop floor more than 40 m under
# the cart while the cart is still above the cave. In the cave the floor stays.
func _refresh_lava_window() -> void:
	if not _scene_is_caldera():
		return
	var scene := get_tree().current_scene
	if scene == null:
		return
	var lower := scene.get_node_or_null("Terrain3D2")
	if lower == null:
		return
	var mat = lower.get("material")
	if mat == null or not mat.has_method("set_shader_param"):
		return
	var eye := _layer_eye()
	var open := 1.0 if _above_cave(eye) else 0.0
	if absf(open - _lava_open) < 0.5 and absf(eye.y - _lava_viewer_y) < 1.0:
		return
	_lava_open = open
	_lava_viewer_y = eye.y
	mat.call("set_shader_param", "open_lava_above", open)
	mat.call("set_shader_param", "viewer_y", eye.y)


func _above_cave(eye: Vector3) -> bool:
	var scene := get_tree().current_scene
	if scene == null:
		return true
	var top := scene.get_node_or_null("Terrain3D")
	if top == null:
		return true
	var data = top.get("data")
	if data == null or not bool(data.has_regionp(eye)):
		return true
	var top_h := float(data.get_height(eye))
	if bool(data.get_control_hole(eye)):
		return eye.y >= top_h - 2.0
	return eye.y >= top_h - 4.0


func _spawn_lava_glow(scene: Node) -> void:
	if str(scene.name) != "The Caldera of Chicken Little":
		return
	if scene.get_node_or_null("LavaGlow") != null:
		return
	var glow: Node3D = _LavaGlow.new()
	glow.name = "LavaGlow"
	scene.add_child(glow)


func _spawn_caldera_dressing(scene: Node) -> void:
	if _dressing != null and is_instance_valid(_dressing):
		_dressing.queue_free()
	_dressing = null
	if str(scene.name) != "The Caldera of Chicken Little":
		return
	var dressing: Node = _CalderaDress.new()
	dressing.name = "CalderaDressing"
	scene.add_child(dressing)
	dressing.call("mount", self, scene)
	_dressing = dressing


func release_prop_cache() -> void:
	_props_ready = false


# Terrain collision follows the local cart. A bot outside that radius has no
# floor, and a steep face can drop one too. Hold the body on the layer it is
# actually in as soon as the box meets that surface. A cave bot uses the
# lower floor. A hole is not a floor until the body is in the shaft, so the
# fall between the two layers stays free.
func keep_bot_grounded(cart: CharacterBody3D) -> void:
	if cart == null or not is_instance_valid(cart) or cart.collision_mask == 0:
		return
	var fighter = _fighter_for(cart)
	if fighter == null or not bool(fighter.bot) or not bool(fighter.alive):
		return
	var scene := get_tree().current_scene
	if scene == null:
		return
	var pos: Vector3 = cart.global_position
	# Deck bots sit far above the ocean heightmap. Sampling it every physics
	# frame only to leave them where they are is the hunt hitch.
	if _on_silicon() and pos.y > 8.0:
		return
	var points := PackedVector3Array()
	if cart.has_method("body_support_points"):
		var reported = cart.call("body_support_points")
		if reported is PackedVector3Array:
			points = reported
	var center := Vector3(pos.x, pos.y - 0.4, pos.z)
	if not points.is_empty():
		center = points[0]
	var height := _sample_floor(scene, center, pos.y)
	if not is_finite(height):
		return
	# Positive when that point is under the heightmap.
	var sink: float = height - center.y
	# Corners take turns. The center sample still runs every physics frame.
	var corner_turn := int(cart.get_instance_id() + Engine.get_physics_frames()) % 3
	if absf(sink) < 1.2 and points.size() > 1 and corner_turn == 0:
		for corner_i in points.size():
			if corner_i == 0:
				continue
			var corner: Vector3 = points[corner_i]
			var corner_h := _sample_floor(scene, corner, pos.y)
			if not is_finite(corner_h):
				continue
			# A rock face is much taller than the deck. Leave that corner alone.
			if absf(corner_h - height) > 1.0:
				continue
			var corner_sink: float = corner_h - corner.y
			if corner_sink > sink:
				sink = corner_sink
	var grounded := _cart_grounded(cart)
	var lift := 0.0
	if grounded:
		if sink < 0.05:
			return
		lift = minf(sink, 0.22)
	else:
		var clearance := _bot_floor_clearance(scene)
		lift = support_lift(sink + clearance, false, cart.velocity.y > 1.0)
	if absf(lift) < 0.001:
		return
	_lift_cart(cart, Vector3(pos.x, pos.y + lift, pos.z))


func _bot_floor_clearance(scene: Node) -> float:
	var title := str(scene.name)
	if title == "Nitro City" or title == "The Silicon Underground":
		return 0.08
	return 0.0


# How far to move a bot on y so the deck center sits 1 cm clear of the floor.
# A real floor contact is left alone. A rising hop is left alone. Feet under
# the mesh are lifted, at most 1.25 m in one frame. Up to 2.4 m of air over
# solid ground is seated, because collision only follows the local cart.
# Deeper air is a shaft fall and stays free.
func support_lift(sink: float, on_floor: bool, rising: bool) -> float:
	if on_floor or rising:
		return 0.0
	if sink > 0.04:
		return minf(sink + 0.01, 1.25)
	if sink < -0.08 and sink >= -2.4:
		return sink + 0.02
	return 0.0


func _sample_floor(scene: Node, at: Vector3, body_y: float) -> float:
	var probe := Vector3(at.x, body_y, at.z)
	var top_h := NAN
	var low_h := NAN
	var top_hole := false
	_bind_bot_terrain()
	if _bot_bound:
		if _bot_top_data != null and bool(_bot_top_data.has_regionp(probe)):
			top_h = float(_bot_top_data.get_height(probe))
			top_hole = bool(_bot_top_data.get_control_hole(probe))
		if _bot_lower_data != null and bool(_bot_lower_data.has_regionp(probe)):
			low_h = float(_bot_lower_data.get_height(probe))
	else:
		var top := scene.get_node_or_null("Terrain3D")
		if top != null:
			var data = top.get("data")
			if data != null and bool(data.has_regionp(probe)):
				top_h = float(data.get_height(probe))
				top_hole = bool(data.get_control_hole(probe))
		var lower := scene.get_node_or_null("Terrain3D2")
		if lower != null:
			var data = lower.get("data")
			if data != null and bool(data.has_regionp(probe)):
				low_h = float(data.get_height(probe))
	var in_cave := false
	if is_finite(top_h):
		if top_hole:
			in_cave = body_y < top_h - 2.0
		else:
			in_cave = body_y < top_h - 4.0
	if top_hole and not in_cave:
		return NAN
	if in_cave and is_finite(low_h):
		return low_h
	if is_finite(top_h) and not top_hole:
		return top_h
	if is_finite(low_h):
		return low_h
	return NAN


func _lift_cart(cart: CharacterBody3D, at: Vector3) -> void:
	var delta := at.y - cart.global_position.y
	cart.global_position = at
	if cart.velocity.y < 0.0:
		cart.velocity.y = 0.0
	var rid := cart.get_rid()
	if rid.is_valid():
		PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_TRANSFORM, cart.global_transform)
		PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, cart.velocity)
	cart.sync_position = cart.position
	cart.sync_rotation = cart.quaternion
	if absf(delta) > 0.2 and cart.has_method("reset_physics_interpolation"):
		cart.call("reset_physics_interpolation")


# Called from the cart after move_and_slide. The saved spot is the last
# grounded place clear of the pit. One heart breaks the moment the cart
# enters the pit or touches a lava wall, then the cart returns to that spot.
func rescue_lava_cart(cart: CharacterBody3D, delta: float) -> void:
	if _phase == PHASE_NONE or _phase == PHASE_TALLY:
		return
	if cart == null or not is_instance_valid(cart) or not cart.is_multiplayer_authority():
		return
	if cart.collision_mask == 0:
		return
	var scene := get_tree().current_scene
	if scene == null or str(scene.name) != "The Caldera of Chicken Little":
		return
	var lower := scene.get_node_or_null("Terrain3D2")
	if lower == null:
		return
	var lower_data = lower.get("data")
	if lower_data == null:
		return
	var fighter = null
	for entry in _fighters:
		if entry != null and entry.cart == cart:
			fighter = entry
			break
	if fighter == null or not bool(fighter.alive):
		return
	# The match leader resolves bot lava. A follower still resolves their own cart.
	if bool(fighter.bot) and _shared_follow():
		return
	var grace := float(fighter.lava_grace)
	if grace > 0.0:
		fighter.lava_grace = maxf(grace - delta, 0.0)
		return
	var pos: Vector3 = cart.global_position
	var in_lower := _down_in_lower(scene, pos)
	if in_lower and _entered_pit(scene, lower_data, pos):
		_respawn_saved(scene, fighter, cart)
		return
	fighter.lava_probe = maxf(float(fighter.lava_probe) - delta, 0.0)
	var probe := float(fighter.lava_probe) <= 0.0
	if probe:
		fighter.lava_probe = 0.22
		if in_lower and _lava_wall(scene, lower_data, pos):
			_respawn_saved(scene, fighter, cart)
			return
	if _cart_grounded(cart) and _pad_clear(scene, lower_data, pos, pos.y):
		fighter.ledge_pos = pos
		fighter.has_ledge = true


func _respawn_saved(scene: Node, fighter, cart: CharacterBody3D) -> void:
	var lower := scene.get_node_or_null("Terrain3D2")
	var lower_data = null
	if lower != null:
		lower_data = lower.get("data")
	var spot: Vector3 = fighter.home
	if bool(fighter.has_ledge):
		spot = fighter.ledge_pos as Vector3
	var hint_y: float = cart.global_position.y
	if lower_data != null:
		spot = _pad_away_from_lava(scene, lower_data, spot, hint_y)
		if not _pad_clear(scene, lower_data, spot, hint_y):
			var home_spot: Vector3 = fighter.home
			spot = _pad_away_from_lava(scene, lower_data, home_spot, home_spot.y)
	var ground := _rescue_height(scene, spot, spot.y)
	var at := Vector3(spot.x, spot.y + 0.6, spot.z)
	if is_finite(ground):
		at = Vector3(spot.x, ground + 0.6, spot.z)
	_commit_cart_place(cart, at)
	fighter.ledge_pos = at
	fighter.has_ledge = true
	fighter.lava_grace = 1.0
	_lose_lava_life(fighter, cart)


func _commit_cart_place(cart: CharacterBody3D, at: Vector3) -> void:
	cart.velocity = Vector3.ZERO
	cart.global_position = at
	if cart.has_method("stay_upright"):
		cart.call("stay_upright")
	var rid := cart.get_rid()
	if rid.is_valid():
		PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_TRANSFORM, cart.global_transform)
		PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, Vector3.ZERO)
	cart.sync_position = cart.position
	cart.sync_rotation = cart.quaternion
	if cart.has_method("reset_physics_interpolation"):
		cart.call("reset_physics_interpolation")


func _lose_lava_life(fighter, cart: CharacterBody3D) -> void:
	var hearts := int(fighter.hearts) - 1
	if hearts < 0:
		hearts = 0
	fighter.hearts = hearts
	fighter.heart_fill = 0
	if cart.has_method("flash_hit"):
		cart.call("flash_hit")
	if not _applying_remote:
		_publish_hit(null, fighter, 1, 1, "heart")
	if hearts <= 0:
		fighter.alive = false
		cart.drive_locked = true
		cart.drive_throttle = 0.0
		cart.drive_steer = 0.0
		if cart.has_method("present_death"):
			cart.call("present_death")
		_check_wipe()
	_refresh_roster()
	_refresh_own_hearts(_local())


# One tick: the body has dropped into the pit, or it is against a lava wall.
func _lava_hit(scene: Node, lower_data, pos: Vector3) -> bool:
	if not _down_in_lower(scene, pos):
		return false
	if _entered_pit(scene, lower_data, pos):
		return true
	return _lava_wall(scene, lower_data, pos)


# The column under the body is lava and the body is already below the lip.
func _entered_pit(scene: Node, lower_data, pos: Vector3) -> bool:
	if not bool(lower_data.has_regionp(pos)):
		return false
	var height := float(lower_data.get_height(pos))
	if not is_finite(height):
		return false
	var bits := int(lower_data.get_control(pos)) & 0xFFFFFFFF
	var base_id := (bits >> 27) & 31
	if base_id == _LAVA_BASE and pos.y < height + 2.2:
		return true
	if not _column_lava(scene, lower_data, pos):
		return false
	var rim := _neighbor_rim(lower_data, pos)
	if not is_finite(rim):
		return pos.y < height + 2.2
	return pos.y < rim - 1.0


# Painted lava, or a pit edge, whose surface sits at the body.
func _lava_wall(scene: Node, lower_data, pos: Vector3) -> bool:
	var reaches: Array[float] = [1.4, 2.8]
	for dist in reaches:
		for step in 8:
			var angle := float(step) * TAU / 8.0
			var sample := Vector3(pos.x + cos(angle) * dist, pos.y, pos.z + sin(angle) * dist)
			if not bool(lower_data.has_regionp(sample)):
				continue
			var height := float(lower_data.get_height(sample))
			if not is_finite(height) or absf(pos.y - height) > 3.2:
				continue
			var bits := int(lower_data.get_control(sample)) & 0xFFFFFFFF
			var base_id := (bits >> 27) & 31
			if base_id == _LAVA_BASE or (bits & 4) != 0:
				return true
	return false


# Stop recording a save spot once a pit is within the setback.
# Two rings, so a lip between the cart and the far sample still counts.
func _lava_close(scene: Node, lower_data, pos: Vector3) -> bool:
	if _column_lava(scene, lower_data, pos):
		return true
	var reaches: Array[float] = [_LAVA_INNER, _LAVA_SETBACK]
	for dist in reaches:
		for step in 8:
			var angle := float(step) * TAU / 8.0
			var sample := Vector3(pos.x + cos(angle) * dist, pos.y, pos.z + sin(angle) * dist)
			if _column_lava(scene, lower_data, sample):
				return true
	return false


# A pad the cart can be set on: clear of lava, not over a hole, and not
# on the slope that falls back into the pit.
func _pad_clear(scene: Node, lower_data, pos: Vector3, hint_y: float) -> bool:
	if _lava_close(scene, lower_data, pos):
		return false
	if _standing_on_hole(scene, pos):
		return false
	var here := _sample_floor(scene, pos, hint_y)
	if not is_finite(here):
		return false
	if absf(here - hint_y) > 18.0 and absf(here - pos.y) > 18.0:
		return false
	for step in 8:
		var angle := float(step) * TAU / 8.0
		var sample := Vector3(pos.x + cos(angle) * 8.0, pos.y, pos.z + sin(angle) * 8.0)
		if _column_lava(scene, lower_data, sample):
			return false
		var there := _sample_floor(scene, sample, hint_y)
		if is_finite(there) and here - there > 6.0:
			return false
	return true


func _standing_on_hole(scene: Node, pos: Vector3) -> bool:
	var top := scene.get_node_or_null("Terrain3D")
	if top == null:
		return false
	var data = top.get("data")
	if data == null or not bool(data.has_regionp(pos)):
		return false
	if not bool(data.get_control_hole(pos)):
		return false
	var top_h := float(data.get_height(pos))
	if not is_finite(top_h):
		return false
	return absf(pos.y - top_h) < 3.0


func _away_from_lava(scene: Node, lower_data, spot: Vector3) -> Vector3:
	var push := Vector3.ZERO
	var reaches: Array[float] = [10.0, 18.0, 28.0]
	for dist in reaches:
		for step in 8:
			var angle := float(step) * TAU / 8.0
			var sample := Vector3(spot.x + cos(angle) * dist, spot.y, spot.z + sin(angle) * dist)
			if not _column_lava(scene, lower_data, sample):
				continue
			var away := spot - sample
			away.y = 0.0
			if away.length_squared() < 0.01:
				continue
			push += away.normalized() * (28.0 / dist)
	if push.length_squared() < 0.01:
		push = Vector3(1.0, 0.0, 0.0)
	return push.normalized()


# Walk the save spot out until it is a flat pad. The last non-lava step
# is kept when no flat pad is in reach.
func _pad_away_from_lava(scene: Node, lower_data, spot: Vector3, hint_y: float) -> Vector3:
	var found := spot
	if not _pad_clear(scene, lower_data, spot, hint_y):
		var away := _away_from_lava(scene, lower_data, spot)
		var fallback := spot
		var have_fallback := false
		for step in 5:
			var dist := 8.0 * float(step + 1)
			for turn in 5:
				var ang := (float(turn) - 2.0) * 0.4
				var dir := Basis(Vector3.UP, ang) * away
				var try_spot := Vector3(spot.x + dir.x * dist, spot.y, spot.z + dir.z * dist)
				if not _column_lava(scene, lower_data, try_spot):
					fallback = try_spot
					have_fallback = true
				if _pad_clear(scene, lower_data, try_spot, hint_y):
					found = try_spot
					break
			if _pad_clear(scene, lower_data, found, hint_y):
				break
		if not _pad_clear(scene, lower_data, found, hint_y) and have_fallback:
			found = fallback
	var ground := _sample_floor(scene, found, hint_y)
	if is_finite(ground) and absf(ground - hint_y) <= 18.0:
		found.y = ground
	return found


func _rescue_height(scene: Node, spot: Vector3, prefer_y: float) -> float:
	var ground := _sample_floor(scene, spot, prefer_y)
	if not is_finite(ground):
		return _ground_near(scene, spot, prefer_y)
	if absf(ground - prefer_y) > 18.0:
		return prefer_y
	return ground


func _column_lava(scene: Node, lower_data, pos: Vector3) -> bool:
	var now := Time.get_ticks_msec()
	if now - _lava_memo_at > 250:
		_lava_memo = {}
		_lava_memo_at = now
	var key := Vector2i(int(floor(pos.x)), int(floor(pos.z)))
	if _lava_memo.has(key):
		return bool(_lava_memo[key])
	var hit := _column_lava_at(scene, lower_data, pos)
	_lava_memo[key] = hit
	return hit


func _column_lava_at(scene: Node, lower_data, pos: Vector3) -> bool:
	if not bool(lower_data.has_regionp(pos)):
		return false
	var bits := int(lower_data.get_control(pos)) & 0xFFFFFFFF
	var base_id := (bits >> 27) & 31
	if base_id == _LAVA_BASE or (bits & 4) != 0:
		return true
	var height := float(lower_data.get_height(pos))
	if not is_finite(height):
		return false
	var sea := _lava_sea_y(scene)
	if not is_finite(sea) or height >= sea + 0.35:
		return false
	var rim := _neighbor_rim(lower_data, pos)
	return is_finite(rim) and rim > sea + 4.0


func _down_in_lower(scene: Node, pos: Vector3) -> bool:
	var top := scene.get_node_or_null("Terrain3D")
	if top == null:
		return true
	var data = top.get("data")
	if data == null or not bool(data.has_regionp(pos)):
		return true
	var top_h := float(data.get_height(pos))
	if not is_finite(top_h):
		return true
	var through_hole := bool(data.get_control_hole(pos))
	if through_hole:
		return pos.y < top_h - 2.0
	return pos.y < top_h - 4.0


func _neighbor_rim(lower_data, pos: Vector3) -> float:
	var best := -100000.0
	var found := false
	var reaches: Array[float] = [4.0, 12.0, 24.0]
	for dist in reaches:
		for step in 8:
			var angle := float(step) * TAU / 8.0
			var sample := Vector3(pos.x + cos(angle) * dist, pos.y, pos.z + sin(angle) * dist)
			if not bool(lower_data.has_regionp(sample)):
				continue
			var bits := int(lower_data.get_control(sample)) & 0xFFFFFFFF
			if (bits & 4) != 0:
				continue
			if ((bits >> 27) & 31) == _LAVA_BASE:
				continue
			var ground := float(lower_data.get_height(sample))
			if not is_finite(ground):
				continue
			if ground > best:
				best = ground
				found = true
	if not found:
		return NAN
	return best


func _lava_sea_y(scene: Node) -> float:
	var top := scene.get_node_or_null("Terrain3D")
	if top == null or not bool(top.get("ocean_enabled")):
		return NAN
	var mat = top.get("ocean_material")
	if mat == null or not (mat is ShaderMaterial):
		return NAN
	var sea = (mat as ShaderMaterial).get_shader_parameter("sea_level")
	if sea == null:
		return NAN
	return float(sea)


func _ground_near(scene: Node, spot: Vector3, prefer_y: float) -> float:
	var best := NAN
	var best_gap := 100000.0
	var names: PackedStringArray = PackedStringArray(["Terrain3D2", "Terrain3D"])
	for node_name in names:
		var terrain := scene.get_node_or_null(node_name)
		if terrain == null:
			continue
		var data = terrain.get("data")
		if data == null or not bool(data.has_regionp(spot)):
			continue
		var ground := float(data.get_height(spot))
		if not is_finite(ground):
			continue
		var gap := absf(ground - prefer_y)
		if gap < best_gap:
			best_gap = gap
			best = ground
	return best


func _terrain_height(scene: Node, spot: Vector3) -> float:
	var terrain := scene.get_node_or_null("Terrain3D")
	if terrain == null:
		return NAN
	var data = terrain.get("data")
	if data == null:
		return NAN
	return float(data.get_height(spot))


func _marker_team(marker: Node3D) -> int:
	var label := str(marker.name)
	if label.begins_with("SpawnPointHunter"):
		return 0
	if label.begins_with("SpawnPointHider"):
		return 1
	if label.begins_with("SpawnPointGhost"):
		return 2
	return -1


# Role names on every marker mean each team uses its own points.
# A numbered ring, such as Caldera or Nitro, stays in slot order.
func _role_spawn_pools(marks: Array[Node3D]) -> Array:
	var hunters: Array[Node3D] = []
	var hiders: Array[Node3D] = []
	var ghosts: Array[Node3D] = []
	for marker in marks:
		var team := _marker_team(marker)
		if team < 0:
			return []
		if team == 0:
			hunters.append(marker)
		elif team == 1:
			hiders.append(marker)
		else:
			ghosts.append(marker)
	if hunters.is_empty() or hiders.is_empty() or ghosts.is_empty():
		return []
	return [hunters, hiders, ghosts]


func _markers(scene: Node) -> Array[Node3D]:
	var marks: Array[Node3D] = []
	var pending: Array[Node] = [scene]
	while not pending.is_empty():
		var node: Node = pending.pop_back()
		if node is Marker3D and str(node.name).begins_with("SpawnPoint"):
			marks.append(node as Node3D)
		for child in node.get_children():
			pending.append(child)
	marks.sort_custom(func(a: Node3D, b: Node3D) -> bool:
		return str(a.name) < str(b.name)
	)
	return marks


func _face_marker(cart: Node3D, marker: Node3D) -> void:
	var forward := -marker.global_basis.z
	forward.y = 0.0
	if forward.length_squared() < 0.0001:
		forward = Vector3.FORWARD
	forward = forward.normalized()
	var look_target := cart.global_position + forward
	if cart.global_position.distance_squared_to(look_target) < 0.0001:
		return
	cart.look_at(look_target, Vector3.UP)
	cart.rotate_y(PI * 0.5)


func _attach_tools(cart: Node, keep_open: bool, show_dock: bool = true) -> void:
	if cart.get_node_or_null("UGCTools"):
		return
	var tools = _Tools.new()
	tools.name = "UGCTools"
	tools.show_dock = show_dock
	tools.start_in_build_mode = show_dock
	tools.keep_build_mode = keep_open and show_dock
	tools.spawn_copy_samples = false
	cart.add_child(tools)


func _cart_grounded(cart) -> bool:
	if cart == null or not is_instance_valid(cart):
		return false
	if cart.has_method("deck_grounded"):
		return bool(cart.call("deck_grounded"))
	return bool(cart.is_on_floor())


func _scene_is_caldera() -> bool:
	var scene := get_tree().current_scene
	return scene != null and str(scene.name) == "The Caldera of Chicken Little"


func _clipmap_camera(target: Node3D) -> Camera3D:
	if target is Camera3D:
		return target as Camera3D
	return target.get_node_or_null("Camera3D") as Camera3D


func _set_layer_clipmap(scene: Node, target: Node3D, do_snap: bool) -> void:
	if scene == null or target == null:
		return
	# The ocean is its own clipmap on the same target. A live camera keeps
	# that mesh building when the target itself is the cart.
	var cam := _clipmap_camera(target)
	var names: PackedStringArray = PackedStringArray(["Terrain3D", "Terrain3D2"])
	for node_name in names:
		var terrain := scene.get_node_or_null(node_name)
		if terrain == null:
			continue
		terrain.set("clipmap_target", target)
		if cam != null and terrain.has_method("set_camera"):
			terrain.call("set_camera", cam)
		if do_snap and terrain.has_method("snap"):
			terrain.call("snap")


# The opening shot hangs above the local cart. Keep collision on the cart.
# Point the clipmap at the intro camera for the five seconds, then hand it back.
func _aim_intro_clipmap(scene: Node) -> void:
	if scene == null or str(scene.name) != "The Caldera of Chicken Little":
		return
	if _intro_cam == null or not is_instance_valid(_intro_cam):
		return
	_set_layer_clipmap(scene, _intro_cam, true)


func _restore_play_clipmap() -> void:
	var scene := get_tree().current_scene
	if scene == null or not _scene_is_caldera():
		return
	var local = _local()
	if local == null or local.cart == null or not is_instance_valid(local.cart):
		return
	var cart: Node3D = local.cart as Node3D
	if cart == null:
		return
	var leaving := _intro_cam != null and is_instance_valid(_intro_cam)
	_set_layer_clipmap(scene, cart, leaving)


func _glyph_eye() -> Vector3:
	var aim := Basis(Vector3.UP, -_GLYPH_Y_ROT) * Basis(Vector3.RIGHT, -_GLYPH_X_ROT)
	return _GLYPH_FOCUS + aim * Vector3(0.0, 0.0, _GLYPH_DISTANCE)


func _intro_blend() -> float:
	var span := COUNT_SECONDS
	if span < 0.001:
		span = 0.001
	var raw := 1.0 - clampf(_time_left / span, 0.0, 1.0)
	return raw * raw * (3.0 - 2.0 * raw)


func _ease(t: float) -> float:
	var u := clampf(t, 0.0, 1.0)
	return u * u * (3.0 - 2.0 * u)


func _player_intro_eye(cart: Node3D) -> Vector3:
	var back := cart.global_transform.basis.x
	back.y = 0.0
	if back.length_squared() > 0.0001:
		back = back.normalized()
	else:
		back = Vector3(1.0, 0.0, 0.0)
	return cart.global_position + back * 12.0 + Vector3.UP * 4.2


func _player_intro_look(cart: Node3D) -> Vector3:
	return cart.global_position + Vector3(0.0, 0.9, 0.0)


func _flat_across(from: Vector3, to: Vector3) -> Vector3:
	var flat := to - from
	flat.y = 0.0
	if flat.length_squared() < 0.0001:
		return Vector3.RIGHT
	return Vector3.UP.cross(flat).normalized()


func _air_eye(eye: Vector3, clearance: float) -> Vector3:
	var scene := get_tree().current_scene
	if scene == null:
		return eye
	var top := scene.get_node_or_null("Terrain3D")
	if top == null:
		return eye
	var data = top.get("data")
	if data == null or not bool(data.has_regionp(eye)):
		return eye
	var top_h := float(data.get_height(eye))
	if not is_finite(top_h):
		return eye
	var floor_y := top_h + clearance
	if eye.y < floor_y:
		eye.y = floor_y
	return eye


func _lava_texel(low_data: Object, spot: Vector3, sea: float) -> bool:
	if not bool(low_data.call("has_regionp", spot)):
		return false
	var bits := int(low_data.call("get_control", spot)) & 0xFFFFFFFF
	var base_id := (bits >> 27) & 31
	if base_id == _LAVA_BASE or (bits & 4) != 0:
		return true
	if not is_finite(sea):
		return false
	var height := float(low_data.call("get_height", spot))
	return is_finite(height) and height < sea + 0.35


func _chamber_hole_score(top_data: Object, low_data: Object, spot: Vector3, sea: float) -> float:
	var score := 2.0
	var dist := Vector2(spot.x - _focus.x, spot.z - _focus.z).length()
	score += clampf((640.0 - dist) / 320.0, 0.0, 2.0)
	if not bool(low_data.call("has_regionp", spot)):
		return score
	var top_h := float(top_data.call("get_height", spot))
	var low_h := float(low_data.call("get_height", spot))
	if is_finite(top_h) and is_finite(low_h):
		score += clampf((top_h - low_h) / 20.0, 0.0, 8.0)
	if _lava_texel(low_data, spot, sea):
		score += 5.0
	return score


func _column_open(top_data: Object, low_data: Object, point: Vector3, floor_gap: float) -> bool:
	if not bool(top_data.call("has_regionp", point)):
		return false
	if not bool(low_data.call("has_regionp", point)):
		return false
	var low_h := float(low_data.call("get_height", point))
	if not is_finite(low_h) or point.y < low_h + floor_gap:
		return false
	if _hole_at(top_data, point):
		return true
	var top_h := float(top_data.call("get_height", point))
	if not is_finite(top_h):
		return false
	return point.y < top_h - 3.5


func _segment_open(top_data: Object, low_data: Object, a: Vector3, b: Vector3, steps: int, floor_gap: float) -> bool:
	if steps < 1:
		steps = 1
	var i := 0
	while i <= steps:
		var point := a.lerp(b, float(i) / float(steps))
		if not _column_open(top_data, low_data, point, floor_gap):
			return false
		i += 1
	return true


func _cave_eye_at(top_data: Object, low_data: Object, xz: Vector3, sea: float) -> Dictionary:
	var spot := Vector3(xz.x, 0.0, xz.z)
	if not bool(top_data.call("has_regionp", spot)) or not bool(low_data.call("has_regionp", spot)):
		return {"ok": false}
	var top_h := float(top_data.call("get_height", spot))
	var low_h := float(low_data.call("get_height", spot))
	if not is_finite(top_h) or not is_finite(low_h):
		return {"ok": false}
	var span := top_h - low_h
	if span < 8.0:
		return {"ok": false}
	var want := low_h + minf(20.0, span * 0.42)
	if is_finite(sea):
		var above_sea := sea + 12.0
		if above_sea < top_h - 6.0 and above_sea > low_h + 4.0:
			want = maxf(want, above_sea)
	var cap := top_h - 6.0
	if _hole_at(top_data, spot):
		cap = minf(cap, low_h + minf(24.0, span * 0.55))
	if want > cap:
		want = cap
	if want < low_h + 4.0:
		return {"ok": false}
	return {"ok": true, "eye": Vector3(spot.x, want, spot.z)}


func _rim_clearance(top_data: Object, shaft: Vector3) -> float:
	var best := float(top_data.call("get_height", shaft))
	if not is_finite(best):
		best = 0.0
	var step := 0
	while step < 8:
		var ang := TAU * float(step) / 8.0
		var spot := shaft + Vector3(cos(ang) * 26.0, 0.0, sin(ang) * 26.0)
		if bool(top_data.call("has_regionp", spot)):
			var height := float(top_data.call("get_height", spot))
			if is_finite(height) and height > best:
				best = height
		step += 1
	return best + 24.0


func _room_drift(top_data: Object, low_data: Object, eye: Vector3) -> float:
	var open := 0
	var step := 0
	while step < 8:
		var ang := TAU * float(step) / 8.0
		var sample := eye + Vector3(cos(ang) * 6.0, 0.0, sin(ang) * 6.0)
		if _column_open(top_data, low_data, sample, 2.5):
			open += 1
		step += 1
	if open >= 7:
		return 4.5
	if open >= 5:
		return 2.0
	return 0.0


func _frame_chamber(top_data: Object, low_data: Object, shaft: Vector3, look: Vector3, sea: float) -> Dictionary:
	var picked := Vector3.ZERO
	var have := false
	var best_score := -1.0
	var distances: Array[float] = [42.0, 70.0, 98.0]
	var step := 0
	while step < 8:
		var ang := TAU * float(step) / 8.0
		var dir := Vector3(cos(ang), 0.0, sin(ang))
		for dist in distances:
			var xz := Vector3(look.x, 0.0, look.z) + dir * dist
			var try_eye := _cave_eye_at(top_data, low_data, xz, sea)
			if not bool(try_eye.get("ok", false)):
				continue
			var eye: Vector3 = try_eye["eye"]
			var rise := Vector3(shaft.x, eye.y, shaft.z)
			if not _segment_open(top_data, low_data, eye, rise, 16, 2.5):
				continue
			if not _segment_open(top_data, low_data, eye, look, 12, 0.6):
				continue
			var score := dist / 50.0
			if not _hole_at(top_data, eye):
				score += 2.5
			var to_look := look - eye
			to_look.y = 0.0
			var to_shaft := rise - eye
			to_shaft.y = 0.0
			if to_look.length_squared() > 0.01 and to_shaft.length_squared() > 0.01:
				if to_look.normalized().dot(to_shaft.normalized()) > 0.15:
					score += 2.0
			score += clampf(to_shaft.length() / 50.0, 0.0, 2.0)
			if score > best_score:
				best_score = score
				picked = eye
				have = true
		step += 1
	if not have:
		var shaft_try := _cave_eye_at(top_data, low_data, shaft, sea)
		if bool(shaft_try.get("ok", false)):
			picked = shaft_try["eye"]
			have = true
	if not have:
		return {"ok": false}
	var rise_at := Vector3(shaft.x, picked.y, shaft.z)
	var exit_y := _rim_clearance(top_data, shaft)
	if exit_y < rise_at.y + 8.0:
		exit_y = rise_at.y + 18.0
	return {
		"ok": true,
		"eye": picked,
		"look": look,
		"rise": rise_at,
		"exit": Vector3(shaft.x, exit_y, shaft.z),
		"drift": _room_drift(top_data, low_data, picked),
	}


# One pass over the loaded heightmaps. The hole nearest the spawn cluster,
# with lava and a deep drop, is the chamber. No map scene is loaded here.
func _scan_chamber(top_data: Object, low_data: Object) -> Dictionary:
	var holes: Array[Vector3] = []
	var ix := -12
	while ix <= 12:
		var iz := -12
		while iz <= 12:
			var spot := Vector3(_focus.x + float(ix) * 32.0, _focus.y, _focus.z + float(iz) * 32.0)
			if _hole_at(top_data, spot):
				holes.append(spot)
			iz += 1
		ix += 1
	if holes.is_empty():
		return {"ok": false}
	var sea := _lava_sea_y(get_tree().current_scene)
	var best_score := -1.0
	var best: Vector3 = holes[0]
	var i := 0
	while i < holes.size():
		var spot: Vector3 = holes[i]
		var score := _chamber_hole_score(top_data, low_data, spot, sea)
		var near := 0
		var j := 0
		while j < holes.size():
			if spot.distance_squared_to(holes[j]) <= 9216.0:
				near += 1
			j += 1
		score += minf(float(near), 10.0) * 0.4
		if score > best_score:
			best_score = score
			best = spot
		i += 1
	var refined: Array[Vector3] = []
	var lava_sum := Vector3.ZERO
	var lava_n := 0
	var jx := -8
	while jx <= 8:
		var jz := -8
		while jz <= 8:
			var spot := Vector3(best.x + float(jx) * 8.0, 0.0, best.z + float(jz) * 8.0)
			if _hole_at(top_data, spot):
				refined.append(spot)
			if _lava_texel(low_data, spot, sea):
				lava_sum += spot
				lava_n += 1
			jz += 1
		jx += 1
	if refined.is_empty():
		return {"ok": false}
	var center := Vector3.ZERO
	for point in refined:
		center += point
	center /= float(refined.size())
	var shaft: Vector3 = refined[0]
	var best_d := 100000000.0
	for point in refined:
		var flat_d := Vector2(point.x - center.x, point.z - center.z).length_squared()
		if flat_d < best_d:
			best_d = flat_d
			shaft = point
	var look_xz := Vector3(shaft.x, 0.0, shaft.z)
	if lava_n > 0:
		look_xz = lava_sum / float(lava_n)
	if not bool(low_data.call("has_regionp", look_xz)):
		look_xz = Vector3(shaft.x, 0.0, shaft.z)
	var look_floor := float(low_data.call("get_height", look_xz))
	if not is_finite(look_floor):
		look_floor = 0.0
	var look_y := look_floor + 3.0
	if is_finite(sea):
		look_y = maxf(look_y, sea + 1.2)
	if look_y < look_floor + 1.0:
		look_y = look_floor + 1.0
	var look := Vector3(look_xz.x, look_y, look_xz.z)
	return _frame_chamber(top_data, low_data, shaft, look, sea)


func _prepare_chamber_shot() -> void:
	if _chamber_ready:
		return
	if not _scene_is_caldera():
		_chamber_ready = true
		return
	var scene := get_tree().current_scene
	if scene == null:
		return
	var top := scene.get_node_or_null("Terrain3D")
	var lower := scene.get_node_or_null("Terrain3D2")
	if top == null or lower == null:
		_chamber_ready = true
		return
	var top_data = top.get("data")
	var low_data = lower.get("data")
	if top_data == null or low_data == null:
		return
	_chamber_ready = true
	var found := _scan_chamber(top_data, low_data)
	if not bool(found.get("ok", false)):
		return
	var eye: Vector3 = found["eye"]
	var look: Vector3 = found["look"]
	var rise: Vector3 = found["rise"]
	var exit: Vector3 = found["exit"]
	_chamber_eye = eye
	_chamber_look = look
	_chamber_rise = rise
	_chamber_exit = exit
	_chamber_drift = float(found["drift"])
	_chamber_ok = true


func _intro_column_open(point: Vector3) -> bool:
	var scene := get_tree().current_scene
	if scene == null:
		return false
	var top := scene.get_node_or_null("Terrain3D")
	var lower := scene.get_node_or_null("Terrain3D2")
	if top == null or lower == null:
		return false
	var top_data = top.get("data")
	var low_data = lower.get("data")
	if top_data == null or low_data == null:
		return false
	return _column_open(top_data, low_data, point, 2.5)


func _depart_look(player_look: Vector3) -> Vector3:
	var flat := player_look - _chamber_exit
	flat.y = 0.0
	if flat.length_squared() < 0.0001:
		flat = Vector3.FORWARD
	else:
		flat = flat.normalized()
	return _chamber_exit + flat * 36.0 + Vector3.DOWN * 8.0


func _apply_intro_cam(eye: Vector3, look: Vector3, fov: float) -> void:
	_intro_cam.fov = fov
	_intro_cam.global_position = eye
	var aim := look - eye
	if aim.length_squared() < 0.01:
		return
	if absf(aim.normalized().dot(Vector3.UP)) > 0.98:
		look += _flat_across(eye, look + Vector3.FORWARD) * 0.5
	_intro_cam.look_at(look, Vector3.UP)


func _place_chamber_intro(cart: Node3D) -> void:
	var blend := _intro_blend()
	var chase := _player_intro_eye(cart)
	var player_look := _player_intro_look(cart)
	var eye := _chamber_eye
	var look := _chamber_look
	var fov := _CHAMBER_FOV
	if blend <= _CHAMBER_HOLD:
		var u := blend / maxf(_CHAMBER_HOLD, 0.001)
		var sway := sin(u * PI) * _chamber_drift
		eye = _chamber_eye + _flat_across(_chamber_eye, _chamber_look) * sway
		eye.y = _chamber_eye.y + sin(u * PI) * 1.4
		if sway > 0.01 and not _intro_column_open(eye):
			eye = _chamber_eye
			eye.y = _chamber_eye.y + sin(u * PI) * 1.4
	else:
		var span := maxf(1.0 - _CHAMBER_HOLD, 0.001)
		var travel := (blend - _CHAMBER_HOLD) / span
		var slide_end := 0.24
		var rise_end := 0.50
		if travel < slide_end:
			var u := _ease(travel / slide_end)
			eye = _chamber_eye.lerp(_chamber_rise, u)
			look = _chamber_look
			fov = lerpf(_CHAMBER_FOV, 68.0, u)
		elif travel < rise_end:
			var u := _ease((travel - slide_end) / (rise_end - slide_end))
			eye = _chamber_rise.lerp(_chamber_exit, u)
			look = _chamber_look.lerp(_depart_look(player_look), u)
			fov = lerpf(68.0, 64.0, u)
		else:
			var u := _ease((travel - rise_end) / (1.0 - rise_end))
			var raw := _chamber_exit.lerp(chase, u)
			eye = _air_eye(raw, lerpf(8.0, 2.5, u))
			look = _depart_look(player_look).lerp(player_look, u)
			fov = lerpf(64.0, 60.0, u)
	_apply_intro_cam(eye, look, fov)


# No chamber hole on this load. Stay above the heightmap on the way to the cart.
func _place_overview_intro(cart: Node3D) -> void:
	var blend := _intro_blend()
	var chase := _player_intro_eye(cart)
	var player_look := _player_intro_look(cart)
	var start := _air_eye(_glyph_eye(), 28.0)
	var raw := start.lerp(chase, blend)
	var extra := lerpf(10.0, 0.0, blend)
	var eye := _air_eye(raw + Vector3.UP * extra, 2.5)
	var look := _GLYPH_FOCUS.lerp(player_look, blend)
	_apply_intro_cam(eye, look, lerpf(_GLYPH_FOV, 60.0, blend))


# One pass out to the tallest crest. That grass ring is the arena edge.
# The nearest crest is the view limit, so a closer ridge still frames the shot.
func _prepare_ridge(cart: Node3D) -> void:
	if _ridge_ready:
		return
	_ridge_ready = true
	_ridge_reach = 280.0
	var scene := get_tree().current_scene
	if scene == null or cart == null:
		return
	var top := scene.get_node_or_null("Terrain3D")
	if top == null:
		return
	var data = top.get("data")
	if data == null:
		return
	var origin := cart.global_position
	var floor_y := origin.y
	if bool(data.has_regionp(origin)):
		var sampled := float(data.get_height(origin))
		if is_finite(sampled):
			floor_y = sampled
	var nearest := 100000.0
	var found := 0
	var spoke := 0
	while spoke < 12:
		var ang := TAU * float(spoke) / 12.0
		var dir := Vector2(cos(ang), sin(ang))
		var best_h := floor_y
		var best_r := -1.0
		var radius := 200.0
		while radius <= 980.0:
			var spot := Vector3(origin.x + dir.x * radius, origin.y, origin.z + dir.y * radius)
			if bool(data.has_regionp(spot)):
				var height := float(data.get_height(spot))
				if is_finite(height) and height > best_h:
					best_h = height
					best_r = radius
			radius += 40.0
		if best_r > 0.0 and best_h > floor_y + 70.0:
			found += 1
			if best_r < nearest:
				nearest = best_r
		spoke += 1
	if found >= 3 and nearest < 9000.0:
		_ridge_reach = nearest


# Height that puts the far edge of the frame on the grass ridge, with the
# eye still above the cart. The outside plain stays past that edge.
func _overhead_height(reach: float, fov: float, eye_back: float, look_ahead: float) -> float:
	var half := deg_to_rad(fov * 0.5)
	var t := tan(half)
	if t < 0.05:
		t = 0.05
	var ground_span := eye_back + look_ahead
	var far_from_eye := reach * 0.88 + eye_back
	var span := far_from_eye - ground_span
	var disc := span * span - 4.0 * t * t * far_from_eye * ground_span
	var height := reach * 0.42
	if disc > 1.0:
		height = (span + sqrt(disc)) / (2.0 * t)
	return clampf(height, 48.0, 480.0)


func _place_overhead_intro(cart: Node3D) -> void:
	_prepare_ridge(cart)
	var blend := _intro_blend()
	var chase := _player_intro_eye(cart)
	var player_look := _player_intro_look(cart)
	var ground := cart.global_position
	var reach := _ridge_reach
	if reach < 120.0:
		reach = 280.0
	var fov := lerpf(64.0, 60.0, blend)
	var back := cart.global_transform.basis.x
	back.y = 0.0
	if back.length_squared() > 0.0001:
		back = back.normalized()
	else:
		back = Vector3(1.0, 0.0, 0.0)
	var side := Vector3.UP.cross(back)
	if side.length_squared() > 0.0001:
		side = side.normalized()
	else:
		side = Vector3.FORWARD
	var eye_back := minf(reach * 0.045, 16.0)
	var look_ahead := minf(reach * 0.18, 80.0)
	var height := _overhead_height(reach, fov, eye_back, look_ahead)
	var sway := sin(_intro_spin) * minf(reach * 0.04, 18.0) * (1.0 - blend)
	var start_eye := Vector3(ground.x, ground.y + height, ground.z) + back * eye_back + side * sway
	start_eye = _air_eye(start_eye, 12.0)
	var start_look := ground - back * look_ahead
	start_look.y = ground.y + 1.2
	var eye := start_eye.lerp(chase, blend)
	eye = _air_eye(eye, lerpf(8.0, 2.0, blend))
	var look := start_look.lerp(player_look, blend)
	_apply_intro_cam(eye, look, fov)


func _place_intro() -> void:
	if _intro_cam == null or not is_instance_valid(_intro_cam):
		return
	var local = _local()
	var cart: Node3D = null
	if local != null and local.cart != null and is_instance_valid(local.cart):
		cart = local.cart as Node3D
	if _scene_is_caldera() and cart != null:
		_place_overhead_intro(cart)
		return
	var focus := _focus
	var back := Vector3(1.0, 0.0, 0.0)
	if cart != null:
		focus = cart.global_position
		back = cart.global_transform.basis.x
		back.y = 0.0
		if back.length_squared() > 0.0001:
			back = back.normalized()
		else:
			back = Vector3(1.0, 0.0, 0.0)
	var side := Vector3.UP.cross(back)
	if side.length_squared() > 0.0001:
		side = side.normalized()
	var orbit_eye := focus + back * 12.0 + Vector3.UP * 4.2 + side * sin(_intro_spin) * 2.4
	_intro_cam.fov = 60.0
	_intro_cam.global_position = orbit_eye
	var orbit_look := focus + Vector3(0.0, 0.9, 0.0)
	if orbit_eye.distance_squared_to(orbit_look) > 0.01:
		_intro_cam.look_at(orbit_look, Vector3.UP)


func _build_hud() -> void:
	_hud = CanvasLayer.new()
	_hud.layer = 30
	add_child(_hud)

	_clock = _make_label(36, Color(0.96, 0.95, 0.9))
	_clock.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_clock.anchor_left = 0.5
	_clock.anchor_right = 0.5
	_clock.anchor_top = 0.0
	_clock.anchor_bottom = 0.0
	_clock.offset_left = -90.0
	_clock.offset_top = 8.0
	_clock.offset_right = 90.0
	_clock.offset_bottom = 52.0
	_hud.add_child(_clock)

	_subtitle = _make_label(18, Color(0.9, 0.9, 0.86))
	_subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_subtitle.anchor_left = 0.5
	_subtitle.anchor_right = 0.5
	_subtitle.offset_left = -180.0
	_subtitle.offset_top = 52.0
	_subtitle.offset_right = 180.0
	_subtitle.offset_bottom = 80.0
	_hud.add_child(_subtitle)

	_objective = _make_label(32, Color(1, 1, 1))
	_objective.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_objective.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_objective.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_objective.anchor_left = 0.5
	_objective.anchor_right = 0.5
	_objective.anchor_top = 0.0
	_objective.anchor_bottom = 0.0
	_objective.offset_left = -520.0
	_objective.offset_top = 84.0
	_objective.offset_right = 520.0
	_objective.offset_bottom = 360.0
	_hud.add_child(_objective)
	_build_crosshair()
	_build_role_tag()

	_countdown = _make_label(96, Color(0.96, 0.95, 0.9))
	_countdown.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_countdown.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_countdown.anchor_left = 0.5
	_countdown.anchor_right = 0.5
	_countdown.anchor_top = 0.5
	_countdown.anchor_bottom = 0.5
	_countdown.offset_left = -120.0
	_countdown.offset_top = -150.0
	_countdown.offset_right = 120.0
	_countdown.offset_bottom = -10.0
	_hud.add_child(_countdown)

	_role_callout = _make_label(40, Color(0.96, 0.95, 0.9))
	_role_callout.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_role_callout.anchor_left = 0.5
	_role_callout.anchor_right = 0.5
	_role_callout.anchor_top = 0.5
	_role_callout.anchor_bottom = 0.5
	_role_callout.offset_left = -220.0
	_role_callout.offset_top = 8.0
	_role_callout.offset_right = 220.0
	_role_callout.offset_bottom = 64.0
	_hud.add_child(_role_callout)

	_action = Button.new()
	_action.focus_mode = Control.FOCUS_NONE
	_action.set_meta("sfx_quiet", true)
	_action.text = "Shoot(Space)"
	_use_game_font(_action)
	UiSkin.dress_button(_action, UiSkin.RED, Vector2.ZERO, 30)
	_action.anchor_left = 0.5
	_action.anchor_right = 0.5
	_action.anchor_top = 1.0
	_action.anchor_bottom = 1.0
	_action.pressed.connect(_on_action_click)
	_action.button_down.connect(func() -> void: _action_held = true)
	_action.button_up.connect(func() -> void: _action_held = false)
	_hud.add_child(_action)
	_whistle = Button.new()
	_whistle.text = "Whistle(T)"
	_use_game_font(_whistle)
	UiSkin.dress_button(_whistle, UiSkin.BLUE, Vector2.ZERO, 30)
	_whistle.anchor_left = 0.5
	_whistle.anchor_right = 0.5
	_whistle.anchor_top = 1.0
	_whistle.anchor_bottom = 1.0
	_whistle.visible = false
	_whistle.pressed.connect(_on_whistle_click)
	_hud.add_child(_whistle)
	_place_action_buttons(false)

	_build_roster()
	_build_corner()
	_build_stats()
	_build_tally()
	_refresh_hud()


func _build_roster() -> void:
	_roster = PanelContainer.new()
	_roster.anchor_left = 1.0
	_roster.anchor_right = 1.0
	_roster.anchor_top = 0.0
	_roster.anchor_bottom = 0.0
	_roster.offset_left = -330.0
	_roster.offset_top = 12.0
	_roster.offset_right = -12.0
	_roster.offset_bottom = 430.0
	_roster.add_theme_stylebox_override("panel", _panel_style())
	_hud.add_child(_roster)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 2)
	_roster.add_child(column)
	var title := _make_label(20, Color(0.95, 0.94, 0.9))
	title.text = "Teams"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(title)
	for team in 3:
		var header := _make_label(18, TEAM_COLOR[team])
		header.text = TEAM_TITLE[team]
		header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		column.add_child(header)
		for fighter in _fighters:
			if fighter.team != team:
				continue
			var row := HBoxContainer.new()
			row.alignment = BoxContainer.ALIGNMENT_BEGIN
			row.add_theme_constant_override("separation", 6)
			column.add_child(row)
			var hearts := HBoxContainer.new()
			hearts.alignment = BoxContainer.ALIGNMENT_CENTER
			hearts.mouse_filter = Control.MOUSE_FILTER_IGNORE
			hearts.add_theme_constant_override("separation", 1)
			row.add_child(hearts)
			var icons: Array = []
			for _heart in 3:
				var icon := HeartIcon.new()
				icon.setup(13.0)
				hearts.add_child(icon)
				icons.append(icon)
			var name_label := _make_label(16, Color(0.94, 0.94, 0.92))
			name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(name_label)
			fighter.name_label = name_label
			fighter.heart_icons = icons


func _build_corner() -> void:
	var column := VBoxContainer.new()
	column.anchor_left = 1.0
	column.anchor_right = 1.0
	column.anchor_top = 1.0
	column.anchor_bottom = 1.0
	column.offset_left = -430.0
	column.offset_top = -268.0
	column.offset_right = -16.0
	column.offset_bottom = -16.0
	column.alignment = BoxContainer.ALIGNMENT_END
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", 6)
	_hud.add_child(column)

	var hearts := HBoxContainer.new()
	hearts.alignment = BoxContainer.ALIGNMENT_END
	hearts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hearts.add_theme_constant_override("separation", 10)
	hearts.size_flags_horizontal = Control.SIZE_SHRINK_END
	column.add_child(hearts)
	_own_hearts.clear()
	for _heart in 3:
		var icon := HeartIcon.new()
		icon.setup(36.0)
		hearts.add_child(icon)
		_own_hearts.append(icon)

	_map_label = _make_label(20, Color(0.96, 0.95, 0.9))
	_map_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_map_label.text = "Arena : %s" % _map_name()
	column.add_child(_map_label)
	_song_label = _make_label(20, Color(0.96, 0.95, 0.9))
	_song_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_song_label.text = "Song : %s" % _song_name()
	column.add_child(_song_label)


func _map_name() -> String:
	var scene := get_tree().current_scene
	if scene == null:
		return ""
	return str(scene.name)


func _song_name() -> String:
	var music := get_node_or_null("/root/Music")
	if music != null and music.has_method("track_name"):
		return str(music.call("track_name"))
	return ""


func _place_action_buttons(show_whistle: bool) -> void:
	var width := 540.0
	var height := 168.0
	var bottom := -120.0
	var top := bottom - height
	if _action == null:
		return
	if show_whistle and _whistle != null:
		var gap := 28.0
		_whistle.offset_left = -(width + gap * 0.5)
		_whistle.offset_right = -gap * 0.5
		_action.offset_left = gap * 0.5
		_action.offset_right = width + gap * 0.5
	else:
		_action.offset_left = -width * 0.5
		_action.offset_right = width * 0.5
	_action.offset_top = top
	_action.offset_bottom = bottom
	if _whistle != null:
		_whistle.offset_top = top
		_whistle.offset_bottom = bottom
	_action.pivot_offset = _action.size * 0.5
	if _whistle != null:
		_whistle.pivot_offset = _whistle.size * 0.5


func _build_stats() -> void:
	_stats = PanelContainer.new()
	_stats.anchor_left = 1.0
	_stats.anchor_right = 1.0
	_stats.anchor_top = 0.0
	_stats.anchor_bottom = 0.0
	_stats.offset_left = -330.0
	_stats.offset_top = 442.0
	_stats.offset_right = -12.0
	_stats.offset_bottom = 882.0
	_stats.add_theme_stylebox_override("panel", _panel_style())
	_hud.add_child(_stats)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	_stats.add_child(column)
	_stats_open = true
	_stats_fold_phase = -1
	_stats_toggle = Button.new()
	_stats_toggle.focus_mode = Control.FOCUS_NONE
	_stats_toggle.text = "Stats"
	_use_game_font(_stats_toggle)
	_stats_toggle.add_theme_font_size_override("font_size", 18)
	_stats_toggle.custom_minimum_size = Vector2(0, 32)
	_stats_toggle.pressed.connect(_on_stats_toggle)
	column.add_child(_stats_toggle)
	_stats_body = VBoxContainer.new()
	_stats_body.add_theme_constant_override("separation", 6)
	column.add_child(_stats_body)
	_stat_labels.clear()
	_stat_buttons.clear()
	_add_stat_row(_stats_body, "Defense", "defense")
	_add_stat_row(_stats_body, "Speed", "speed")
	_add_stat_row(_stats_body, "Damage", "damage")
	for _line in 6:
		var detail := _make_label(15, Color(0.86, 0.88, 0.84))
		detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_stats_body.add_child(detail)
		_stat_labels.append(detail)
	_lock_button = Button.new()
	_lock_button.focus_mode = Control.FOCUS_NONE
	_use_game_font(_lock_button)
	_lock_button.text = "Lock In"
	_lock_button.pressed.connect(_on_lock_pressed)
	_stats_body.add_child(_lock_button)
	_apply_stats_fold()


func _on_stats_toggle() -> void:
	_stats_open = not _stats_open
	_apply_stats_fold()


func _apply_stats_fold() -> void:
	if _stats_body != null:
		_stats_body.visible = _stats_open
	if _stats == null:
		return
	if _stats_open:
		_stats.offset_bottom = 882.0
	else:
		_stats.offset_bottom = _stats.offset_top + 56.0


func _add_stat_row(column: VBoxContainer, caption: String, stat: String) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	var down := Button.new()
	down.focus_mode = Control.FOCUS_NONE
	down.text = "-"
	down.custom_minimum_size = Vector2(36, 32)
	_use_game_font(down)
	down.pressed.connect(_spend.bind(stat, -1))
	var label := _make_label(16, Color(0.95, 0.94, 0.9))
	label.text = caption
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var up := Button.new()
	up.focus_mode = Control.FOCUS_NONE
	up.text = "+"
	up.custom_minimum_size = Vector2(36, 32)
	_use_game_font(up)
	up.pressed.connect(_spend.bind(stat, 1))
	row.add_child(down)
	row.add_child(label)
	row.add_child(up)
	column.add_child(row)
	_stat_buttons.append(down)
	_stat_buttons.append(up)


func _build_tally() -> void:
	_dim = ColorRect.new()
	_dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_dim.color = Color(0.0, 0.0, 0.0, 0.55)
	_dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_dim.visible = false
	_hud.add_child(_dim)
	_tally = PanelContainer.new()
	_tally.anchor_left = 0.5
	_tally.anchor_right = 0.5
	_tally.anchor_top = 0.5
	_tally.anchor_bottom = 0.5
	_tally.offset_left = -460.0
	_tally.offset_top = -430.0
	_tally.offset_right = 460.0
	_tally.offset_bottom = 430.0
	_tally.add_theme_stylebox_override("panel", UiSkin.big_style())
	_tally.visible = false
	_hud.add_child(_tally)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	_tally.add_child(column)
	_tally_title = _make_label(30, Color(0.96, 0.94, 0.88))
	_tally_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(_tally_title)
	_tally_wp = _make_label(24, Color(0.98, 0.82, 0.28))
	_tally_wp.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_tally_wp.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_tally_wp)
	_tally_lines.clear()
	for line_index in 6:
		var band := PanelContainer.new()
		band.add_theme_stylebox_override("panel", UiSkin.long_style(UiSkin.cycle(line_index)))
		band.custom_minimum_size = Vector2(0, 58)
		var line := _make_label(18, UiSkin.INK)
		line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		band.add_child(line)
		column.add_child(band)
		_tally_lines.append(line)
	var back := Button.new()
	back.text = "Back to Lobby"
	_use_game_font(back)
	UiSkin.dress_button(back, UiSkin.GREEN, Vector2(420, 84), 24)
	back.pressed.connect(_on_back)
	column.add_child(back)


func _refresh_hud() -> void:
	if _clock == null:
		return
	var local = _local()
	var showing_tally := _phase == PHASE_TALLY
	_clock.visible = not showing_tally
	_clock.text = _format_clock(maxf(_time_left, 0.0))
	if _subtitle:
		_subtitle.visible = not showing_tally
		var phase_name := "Planning"
		if _phase == PHASE_INTRO:
			phase_name = _map_name()
		elif _phase == PHASE_TO_HUNT:
			phase_name = "Get ready"
		elif _phase == PHASE_HUNT:
			phase_name = "Hunting"
		elif _phase == PHASE_TO_END:
			phase_name = "Finish"
		var role := "Driver"
		if local:
			role = ROLE[clampi(local.team, 0, 2)]
			_subtitle.modulate = TEAM_COLOR[local.team]
		_subtitle.text = "%s  ·  %s" % [phase_name, role]
	_punch_countdown(local)
	_refresh_action(local)
	if _subtitle and _subtitle.visible and _spectate != null and local != null and not bool(local.alive):
		var watched := str(_spectate.display_name)
		if watched != "":
			_subtitle.text = "%s  ·  %s" % [_subtitle.text, watched]
	_refresh_objective(local)
	_place_crosshair(local)
	_refresh_roster()
	_refresh_own_hearts(local)
	_refresh_corner()
	_refresh_stats(local)


func _punch_countdown(local) -> void:
	if _countdown == null:
		return
	var dramatic := _phase == PHASE_INTRO or _phase == PHASE_TO_HUNT or _phase == PHASE_TO_END
	_countdown.visible = dramatic
	if _role_callout:
		_role_callout.visible = _phase == PHASE_INTRO and local != null
		if local:
			_role_callout.text = ROLE[clampi(local.team, 0, 2)]
			_role_callout.modulate = TEAM_COLOR[local.team]
	if not dramatic:
		_countdown.scale = Vector2.ONE
		return
	var number := clampi(ceili(maxf(_time_left, 0.05)), 1, 5)
	var into := clampf(float(number) - _time_left, 0.0, 1.0)
	_countdown.text = str(number)
	_countdown.add_theme_font_size_override("font_size", int(lerpf(68.0, 200.0, into)))
	_countdown.modulate = Color(0.96, 0.95, 0.9).lerp(Color(1.0, 0.32, 0.22), into)
	_countdown.scale = Vector2.ONE * lerpf(1.0, 1.35, into)
	_countdown.pivot_offset = Vector2(120.0, 70.0)


func _refresh_action(local) -> void:
	if local != null and not bool(local.alive) and _dead_cam_open():
		_sync_dead_cam(local)
		if _action == null:
			_refresh_whistle(local)
			return
		var mates := _team_views(local)
		_action.visible = true
		_action.disabled = mates.is_empty()
		_action.text = _action_caption(local)
		_refresh_whistle(local)
		return
	_clear_dead_cam(local)
	if _action == null:
		_refresh_whistle(local)
		return
	if local == null or not local.alive or local.cart == null or not is_instance_valid(local.cart):
		_action.visible = false
		_refresh_whistle(local)
		return
	_action.disabled = false
	if local.team == 1:
		_action.visible = _phase == PHASE_PLAN or _phase == PHASE_HUNT
		_action.text = _action_caption(local)
		if not local.cart.is_digging() and not local.cart.has_planted():
			var grounded := _cart_grounded(local.cart)
			_action.disabled = not grounded
	elif local.team == 2:
		_refresh_ghost_button(local)
	else:
		_action.visible = _phase == PHASE_HUNT
		_action.text = _action_caption(local)
	_refresh_whistle(local)


func _refresh_ghost_button(local) -> void:
	var planted := false
	var digging := false
	if local.cart != null and is_instance_valid(local.cart):
		planted = bool(local.cart.has_planted())
		digging = bool(local.cart.is_digging())
	var panic_up := (planted or digging) and not bool(local.hunt_panic)
	if _phase == PHASE_PLAN:
		_action.visible = true
		_action.text = _action_caption(local)
		if not digging and not planted:
			_action.disabled = not _cart_grounded(local.cart)
		return
	if panic_up and (_phase == PHASE_TO_HUNT or _phase == PHASE_HUNT or _phase == PHASE_TO_END):
		_action.visible = true
		_action.disabled = false
		_action.text = _action_caption(local)
		return
	if _phase == PHASE_HUNT:
		_action.visible = true
		_action.disabled = false
		_action.text = _action_caption(local)
		return
	_action.visible = false


func _dead_cam_open() -> bool:
	return _phase == PHASE_PLAN or _phase == PHASE_TO_HUNT or _phase == PHASE_HUNT or _phase == PHASE_TO_END


# Every cart on your team, you included, living or down. Other teams stay out.
func _team_views(local) -> Array:
	var mates: Array = []
	if local == null:
		return mates
	var team := int(local.team)
	for fighter in _fighters:
		if fighter == null or int(fighter.team) != team:
			continue
		if fighter.cart == null or not is_instance_valid(fighter.cart):
			continue
		mates.append(fighter)
	return mates


func _sync_dead_cam(local) -> void:
	if not _dead_cam_on:
		_action_held = false
	var mates := _team_views(local)
	if _spectate == null or int(mates.find(_spectate)) < 0:
		if mates.is_empty():
			_spectate = null
		else:
			_spectate = mates[0]
	_dead_cam_on = true
	_apply_dead_cam(local)


func _cycle_dead_cam(local) -> void:
	var mates := _team_views(local)
	if mates.is_empty():
		_spectate = null
	else:
		var index := int(mates.find(_spectate))
		if index < 0:
			_spectate = mates[0]
		else:
			_spectate = mates[(index + 1) % mates.size()]
	_dead_cam_on = true
	_apply_dead_cam(local)


func _clear_dead_cam(local) -> void:
	if not _dead_cam_on and _spectate == null:
		return
	_spectate = null
	_dead_cam_on = false
	_action_held = false
	for fighter in _fighters:
		if fighter == null or fighter.cart == null or not is_instance_valid(fighter.cart):
			continue
		if not fighter.cart.has_method("set_view_active"):
			continue
		fighter.cart.call("set_view_active", fighter == local)


func _apply_dead_cam(local) -> void:
	for fighter in _fighters:
		if fighter == null or fighter.cart == null or not is_instance_valid(fighter.cart):
			continue
		if not fighter.cart.has_method("set_view_active"):
			continue
		var on := false
		if _spectate != null:
			on = fighter == _spectate
		elif fighter == local:
			on = true
		var chase: bool = on and _spectate != null
		fighter.cart.call("set_view_active", on, chase)


func _action_caption(local = null) -> String:
	var key := Controls.key_name(Controls.action_key())
	if local == null:
		return "Shoot(%s)" % key
	var alive: bool = bool(local.alive)
	if not alive:
		return "Swap Cam(%s)" % key
	var team: int = int(local.team)
	if team == 1 or _ghost_shows_plant(local):
		var planted := false
		if local.cart != null and is_instance_valid(local.cart) and bool(local.cart.has_planted()):
			planted = true
		if planted:
			return "Panic(%s)" % key
		return "Plant(%s)" % key
	return "Shoot(%s)" % key


func _whistle_caption() -> String:
	return "Whistle(%s)" % Controls.key_name(Controls.whistle_key())


func _refresh_corner() -> void:
	if _map_label:
		_map_label.text = "Arena : %s" % _map_name()
	if _song_label:
		_song_label.text = "Song : %s" % _song_name()


func _refresh_whistle(local) -> void:
	if _whistle == null:
		return
	var show := false
	var planted := false
	if local != null and bool(local.alive) and int(local.team) == 1:
		show = _phase == PHASE_PLAN or _phase == PHASE_TO_HUNT or _phase == PHASE_HUNT or _phase == PHASE_TO_END
		if local.cart != null and is_instance_valid(local.cart) and local.cart.has_planted():
			planted = _phase == PHASE_HUNT
	_whistle.visible = show
	_whistle.text = _whistle_caption()
	_place_action_buttons(show)
	if not show:
		return
	var cooling := float(local.whistle_cd) > 0.0
	_whistle.disabled = not planted or cooling


func _on_whistle_click() -> void:
	var local = _local()
	_try_whistle(local)


func _refresh_objective(local) -> void:
	if _objective == null:
		return
	var show := local != null and (_phase == PHASE_PLAN or _phase == PHASE_TO_HUNT)
	_objective.visible = show
	if not show:
		return
	var team := clampi(int(local.team), 0, 2)
	_objective.text = OBJECTIVE[team]
	_objective.modulate = Color(1, 1, 1)


func _build_crosshair() -> void:
	_crosshair = Control.new()
	_crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_crosshair.size = Vector2(16, 16)
	_crosshair.visible = false
	_add_cross_bar(Vector2(0, 7), Vector2(5, 2))
	_add_cross_bar(Vector2(11, 7), Vector2(5, 2))
	_add_cross_bar(Vector2(7, 0), Vector2(2, 5))
	_add_cross_bar(Vector2(7, 11), Vector2(2, 5))
	_hud.add_child(_crosshair)


func _add_cross_bar(at: Vector2, bar_size: Vector2) -> void:
	var shadow := ColorRect.new()
	shadow.color = Color(0, 0, 0, 0.85)
	shadow.position = at - Vector2(1, 1)
	shadow.size = bar_size + Vector2(2, 2)
	shadow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_crosshair.add_child(shadow)
	var mark := ColorRect.new()
	mark.color = Color(0.96, 0.95, 0.9, 0.95)
	mark.position = at
	mark.size = bar_size
	mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_crosshair.add_child(mark)


func _build_role_tag() -> void:
	_role_tag = _make_label(18, Color(1, 1, 1))
	_role_tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_role_tag.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.92))
	_role_tag.add_theme_constant_override("outline_size", 6)
	_role_tag.visible = false
	_hud.add_child(_role_tag)


func _place_crosshair(local) -> void:
	if _crosshair == null:
		return
	var screen: Vector2 = _aim_screen(local)
	if not is_finite(screen.x):
		_crosshair.visible = false
		_show_role_tag(local, screen, false)
		return
	_crosshair.visible = true
	_crosshair.position = screen - _crosshair.size * 0.5
	_show_role_tag(local, screen, true)


# The crosshair sits on the nose aim, 28 m out. Hunters, hiders, and ghosts
# share it during the hunt. A non-finite point means the mark stays hidden.
func _aim_screen(local) -> Vector2:
	if local == null or not bool(local.alive) or _phase != PHASE_HUNT:
		return Vector2(INF, INF)
	if local.cart == null or not is_instance_valid(local.cart):
		return Vector2(INF, INF)
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return Vector2(INF, INF)
	var origin: Vector3 = local.cart.front_muzzle()
	if local.cart.has_method("body_muzzle"):
		origin = local.cart.call("body_muzzle")
	var dir: Vector3 = local.cart.drive_forward()
	if dir.length_squared() < 0.0001:
		return Vector2(INF, INF)
	dir = dir.normalized()
	var aim: Vector3 = origin + dir * 28.0
	if camera.is_position_behind(aim):
		return Vector2(INF, INF)
	return camera.unproject_position(aim)


# A small role name sits above the cart the crosshair is covering.
func _show_role_tag(local, aim: Vector2, aiming: bool) -> void:
	if _role_tag == null:
		return
	if not aiming or local == null:
		_role_tag.visible = false
		return
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		_role_tag.visible = false
		return
	var covered: Array = []
	for fighter in _fighters:
		if fighter == local or not bool(fighter.alive):
			continue
		if fighter.cart == null or not is_instance_valid(fighter.cart):
			continue
		var cart: Node3D = fighter.cart as Node3D
		if cart == null:
			continue
		if not _crosshair_covers(camera, aim, cart):
			continue
		covered.append(fighter)
	if covered.is_empty():
		_role_tag.visible = false
		return
	var origin: Vector3 = camera.project_ray_origin(aim)
	var dir: Vector3 = camera.project_ray_normal(aim)
	if dir.length_squared() < 0.0001:
		_role_tag.visible = false
		return
	dir = dir.normalized()
	# One camera ray. A wall, rock, floor, or other cart in front hides the name.
	var sight := _sight_block(local, camera, origin, dir)
	var best = null
	var best_dist: float = INF
	for seen in covered:
		if seen.cart == null or not _sight_reaches(origin, dir, seen.cart, sight):
			continue
		var there: Vector3 = seen.cart.global_position
		var dist: float = camera.global_position.distance_squared_to(there)
		if dist < best_dist:
			best_dist = dist
			best = seen
	if best == null:
		_role_tag.visible = false
		return
	var marked: Node3D = best.cart as Node3D
	if marked == null:
		_role_tag.visible = false
		return
	var overhead: Vector3 = _overhead_point(marked)
	if camera.is_position_behind(overhead):
		_role_tag.visible = false
		return
	_role_tag.text = ROLE[clampi(int(best.team), 0, 2)]
	_role_tag.reset_size()
	var tag_size: Vector2 = _role_tag.get_minimum_size()
	_role_tag.size = tag_size
	var spot: Vector2 = camera.unproject_position(overhead)
	_role_tag.position = spot - Vector2(tag_size.x * 0.5, tag_size.y + 4.0)
	_role_tag.visible = true


func _crosshair_covers(camera: Camera3D, aim: Vector2, cart: Node3D) -> bool:
	if camera.is_position_behind(cart.global_position):
		return false
	var bounds := _cart_hit_bounds(cart)
	if bounds.is_empty():
		return false
	var min_b: Vector3 = bounds["min"]
	var max_b: Vector3 = bounds["max"]
	var rect_min := Vector2(INF, INF)
	var rect_max := Vector2(-INF, -INF)
	var any := false
	for ix in 2:
		for iy in 2:
			for iz in 2:
				var local := Vector3(
					min_b.x if ix == 0 else max_b.x,
					min_b.y if iy == 0 else max_b.y,
					min_b.z if iz == 0 else max_b.z)
				var world: Vector3 = cart.to_global(local)
				if camera.is_position_behind(world):
					continue
				var point: Vector2 = camera.unproject_position(world)
				rect_min.x = minf(rect_min.x, point.x)
				rect_min.y = minf(rect_min.y, point.y)
				rect_max.x = maxf(rect_max.x, point.x)
				rect_max.y = maxf(rect_max.y, point.y)
				any = true
	if not any:
		return false
	var pad := 10.0
	return aim.x >= rect_min.x - pad and aim.x <= rect_max.x + pad and aim.y >= rect_min.y - pad and aim.y <= rect_max.y + pad


# The local cart is excluded so the orbit camera can look past the player's own body.
func _sight_block(local, camera: Camera3D, origin: Vector3, dir: Vector3) -> Dictionary:
	var world := camera.get_world_3d()
	if world == null:
		return {}
	var exclude: Array[RID] = []
	if local != null and local.cart != null and is_instance_valid(local.cart):
		_collect_rids(local.cart, exclude)
	return _beam_block(world, origin, dir, 220.0, exclude)


func _sight_reaches(origin: Vector3, dir: Vector3, cart: Node3D, block: Dictionary) -> bool:
	var hit_dist := _beam_hits_cart(origin, dir, 220.0, cart)
	if hit_dist < 0.0:
		return false
	if block.is_empty():
		return true
	if block.get("cart") == cart:
		return true
	return hit_dist <= float(block.get("distance", 0.0)) + 0.2


func _overhead_point(cart: Node3D) -> Vector3:
	var crown := cart.global_position + Vector3(0.0, 1.4, 0.0)
	if cart.has_method("body_crown_local"):
		crown = cart.to_global(Vector3(0.0, float(cart.call("body_crown_local")) + 0.35, 0.0))
	return crown


func _refresh_roster() -> void:
	for fighter in _fighters:
		if fighter.name_label and is_instance_valid(fighter.name_label):
			fighter.name_label.text = str(fighter.display_name)
			fighter.name_label.modulate = Color(1, 1, 1) if fighter.alive else Color(0.5, 0.5, 0.5)
		for index in fighter.heart_icons.size():
			var icon = fighter.heart_icons[index]
			if icon and is_instance_valid(icon):
				icon.set_filled(index < fighter.hearts)


func _refresh_own_hearts(local) -> void:
	for index in _own_hearts.size():
		var icon = _own_hearts[index]
		if icon and is_instance_valid(icon):
			var hearts := 0
			if local != null:
				hearts = int(local.hearts)
			var filled := index < hearts
			icon.set_filled(filled)


func _refresh_stats(local) -> void:
	if _stats == null:
		return
	var on_team := false
	if local != null:
		on_team = int(local.team) == 0
	var show := on_team and _phase != PHASE_INTRO and _phase != PHASE_TALLY and _phase != PHASE_NONE
	_stats.visible = show
	if _phase != _stats_fold_phase:
		if _phase == PHASE_HUNT:
			_stats_open = false
		_stats_fold_phase = _phase
	_apply_stats_fold()
	if not show or local == null:
		return
	var stats_locked := false
	if local != null:
		stats_locked = bool(local.stats_locked)
	var locked := stats_locked or _phase != PHASE_PLAN
	if _lock_button:
		_lock_button.disabled = locked
		_lock_button.text = "Locked In" if local.stats_locked else "Lock In"
	var values := [int(local.defense), int(local.speed), int(local.damage)]
	for index in _stat_buttons.size():
		var button: Button = _stat_buttons[index]
		var stat_index := int(index / 2.0)
		var is_plus := index % 2 == 1
		var blocked := locked
		if is_plus and (local.points_left <= 0 or (stat_index == 1 and values[stat_index] >= 10)):
			blocked = true
		if not is_plus and values[stat_index] <= 0:
			blocked = true
		button.disabled = blocked
	if _stat_labels.size() < 6:
		return
	var hits := mini(3, 1 + int(local.defense))
	var width := int(round((pow(1.1, float(local.defense)) - 1.0) * 100.0))
	var tires := int(round((pow(1.1, float(local.speed)) - 1.0) * 100.0))
	var planned_speed := 48.0 + 10.0 * float(local.speed)
	if local.stats_locked and local.cart and is_instance_valid(local.cart):
		planned_speed = local.cart.max_speed
	_stat_labels[0].text = "Defense  %d" % int(local.defense)
	_stat_labels[1].text = "Each heart takes %d hits    width +%d%%" % [hits, width]
	_stat_labels[2].text = "Speed  %d" % int(local.speed)
	_stat_labels[3].text = "Max speed %.0f    tires +%d%%" % [planned_speed, tires]
	_stat_labels[4].text = "Damage  %d" % int(local.damage)
	_stat_labels[5].text = "Laser strength %d    points left %d" % [1 + int(local.damage), int(local.points_left)]


func _wp_gain_text(won: bool, bonus: int) -> String:
	if _round_mode == "ranked" and not _wp_done:
		_wp_done = true
		var result: Dictionary = Account.apply_ranked(won, bonus)
		var delta := int(result.get("delta", 0))
		var extra := int(result.get("bonus", 0))
		var match_delta := delta - extra
		var shown := str(match_delta)
		if match_delta >= 0:
			shown = "+%d" % match_delta
		var bonus_note := ""
		if extra > 0:
			bonus_note = "    bonus +%d" % extra
		return "Wrench Points  %s%s    %s" % [shown, bonus_note, str(result.get("rank", Account.rank_text()))]
	if _round_mode == "ranked":
		return "Wrench Points    %s" % Account.rank_text()
	if Account.has_profile():
		return "Wrench Points  +0    %s" % Account.rank_text()
	return "Wrench Points  +0    guest"


func _fill_tally() -> void:
	if _tally_title == null or _tally_lines.size() < 6:
		return
	var winner := "Hunters"
	if _winner_team == 1:
		winner = "Hiders"
	elif _winner_team == 2:
		winner = "Ghosts"
	_tally_title.text = "%s win" % winner
	var local = _local()
	if local == null:
		return
	_tally_lines[0].text = "You were a %s" % ROLE[clampi(local.team, 0, 2)]
	_tally_lines[1].text = "Kills  %d" % int(local.kills)
	_tally_lines[2].text = "Whistles in hunter range  %d" % int(local.whistles)
	_tally_lines[3].text = "Shapes used  %d" % int(local.blocks)
	_tally_lines[4].text = "Shots fired  %d" % int(local.shots)
	_tally_lines[5].text = "Map movement  %.0f m" % float(local.distance)
	if _tally_wp:
		var won := int(local.team) == _winner_team
		_tally_wp.text = _wp_gain_text(won, _bonus_wp(local))


func _on_action_click() -> void:
	var local = _local()
	if local == null:
		return
	if not bool(local.alive):
		if _dead_cam_open():
			_cycle_dead_cam(local)
			if _action:
				_action.text = _action_caption(local)
		return
	if local.team == 1:
		_hider_action(local)
	elif local.team == 2:
		_ghost_action(local)
	else:
		_try_fire(local)


func _format_clock(seconds: float) -> String:
	var whole := maxi(ceili(seconds), 0)
	return "%d:%02d" % [int(whole / 60.0), whole % 60]


func game_font() -> Font:
	return _game_font


func plain_font() -> Font:
	return _plain_font


# The default theme already stores a font on Label, Button, and the other
# controls. A fallback font never replaces those entries, and a theme on the
# root window does not cross the CanvasLayer, so Matcha Boom is written onto
# the default theme itself. This runs in the game only. The editor keeps its font.
const _MATCHA_FONT := preload("res://font/Matcha Boom.ttf")


func _apply_game_font() -> void:
	if Engine.is_editor_hint():
		return
	var loaded: FontFile = _MATCHA_FONT as FontFile
	if loaded == null:
		return
	# A fresh FontFile built from raw bytes drops the import settings. On the
	# web those bytes also fail to open, and every glyph comes from the fallback.
	var font: FontFile = loaded.duplicate() as FontFile
	if font == null:
		font = loaded
	font.allow_system_fallback = false
	if OS.has_feature("web"):
		# WebGL leaves a subpixel raster blank, so the theme font draws instead.
		font.multichannel_signed_distance_field = true
		font.generate_mipmaps = true
		font.hinting = TextServer.HINTING_NONE
		font.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_DISABLED
	var chain: Array[Font] = []
	var standard: Font = ThemeDB.fallback_font
	if standard != null and standard != font:
		chain.append(standard)
		if _plain_font == null:
			_plain_font = standard
	font.fallbacks = chain
	_game_font = font
	ThemeDB.fallback_font = font
	var theme: Theme = ThemeDB.get_default_theme()
	theme.default_font = font
	var types: PackedStringArray = PackedStringArray([
		"Label", "Button", "LineEdit", "TextEdit", "RichTextLabel",
		"ItemList", "Tree", "PopupMenu", "OptionButton", "CheckBox",
		"CheckButton", "LinkButton", "MenuButton",
	])
	for type_name in types:
		theme.set_font("font", String(type_name), font)
	theme.set_font("normal_font", "RichTextLabel", font)
	theme.set_font("bold_font", "RichTextLabel", font)


func _use_game_font(control: Control) -> void:
	if _game_font == null or control == null:
		return
	control.add_theme_font_override("font", _game_font)


func _make_label(size: int, color: Color) -> Label:
	var label := Label.new()
	_use_game_font(label)
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func _panel_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.06, 0.07, 0.09, 0.84)
	style.corner_radius_top_left = 8
	style.corner_radius_top_right = 8
	style.corner_radius_bottom_left = 8
	style.corner_radius_bottom_right = 8
	style.content_margin_left = 10
	style.content_margin_right = 10
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	return style


class Fighter:
	extends RefCounted
	var cart = null
	var brain = null
	var team := 0
	var bot := false
	var dummy := false
	var display_name := ""
	var hearts := 3
	var heart_fill := 0
	var hits_per_heart := 1
	var defense := 0
	var speed := 0
	var damage := 0
	var points_left := 0
	var stats_locked := false
	var stats_rolled := false
	var kills := 0
	var ghost_kills := 0
	var whistles := 0
	var shots := 0
	var blocks := 0
	var block_seen := 0
	var distance := 0.0
	var last_pos := Vector3.ZERO
	var home := Vector3.ZERO
	var fire_cd := 0.0
	var whistle_cd := 0.0
	var alive := true
	var panicked := false
	var hunt_panic := false
	var tools_ready := false
	var hide_mark := false
	var hide_step := 0
	var hide_wait := 0.0
	var dress_step := 0
	var party_remote := false
	var hide_shots: Dictionary = {}
	var ledge_pos := Vector3.ZERO
	var has_ledge := false
	var lava_grace := 0.0
	var lava_probe := 0.0
	var name_label: Label
	var heart_icons: Array = []

	func _init() -> void:
		heart_icons = []
		hide_shots = {}


class Tracer:
	extends RefCounted
	var root: Node3D
	var beam: Node3D
	var burst: Node3D
	var muzzle: MeshInstance3D
	var light: OmniLight3D
	var light_energy := 0.0
	var origin := Vector3.ZERO
	var direction := Vector3.FORWARD
	var full_length := 0.0
	var span := 1.0
	var source: Node3D
	var speed := 0.0
	var remain := 0.0
	var life := 0.32
	var mats: Array = []
	var colors: Array = []
	var energies: Array = []
	var tubes: Array = []

	func _init() -> void:
		mats = []
		colors = []
		energies = []
		tubes = []


class HeartIcon:
	extends Control
	var filled := true
	var _box := 18.0

	func setup(box: float) -> void:
		_box = box
		custom_minimum_size = Vector2(box, box * 0.92)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_filled(on: bool) -> void:
		if filled == on:
			return
		filled = on
		queue_redraw()

	func _draw() -> void:
		var color := Color(0.86, 0.16, 0.18) if filled else Color(0.28, 0.28, 0.32)
		var w := _box
		draw_circle(Vector2(w * 0.32, w * 0.34), w * 0.22, color)
		draw_circle(Vector2(w * 0.68, w * 0.34), w * 0.22, color)
		draw_colored_polygon(PackedVector2Array([
			Vector2(w * 0.08, w * 0.4),
			Vector2(w * 0.92, w * 0.4),
			Vector2(w * 0.5, w * 0.92),
		]), color)

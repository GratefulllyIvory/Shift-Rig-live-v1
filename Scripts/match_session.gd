extends Node

## Local queue and round. Editor Play keeps Network inactive, so a normal
## queue fills bots here and loads one of the three maps without starting
## the dedicated server.

const NORMAL_FILL_SECONDS := 120.0
const PLAN_SECONDS := 120.0
const HUNT_SECONDS := 480.0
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
const LASER_GAP := 0.12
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
	"Find and defeat all the Hiders During the Hunt!\nTip* Customize your Stat distributions, and Use the Build tools to intimidate or deceive your opponents!",
	"Survive till the end of the Hunt!\nTip* Plant to blend in, then Whistle while a hunter is in range.",
	"Survive and Defeat all the Hunters during the Hunt.\nTip* Blend into your environment with the Build Tools and strike the Hunters when they go for the kill on the Hiders!",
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
const _BotBrain := preload("res://network/bot_brain.gd")
const _Tools := preload("res://ugc/ugc_tool_controller.gd")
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
var _round_mode := ""
var _wait_map := false
var _map_path := ""
var _notice := ""
# The first player to queue picks the room map. Later joins preload that same scene.
var _room_map := ""
var _inflight: PackedStringArray = PackedStringArray()
var _packed_cache: Dictionary = {}
var _preload_failed: Dictionary = {}
var _peer_loads: Dictionary = {}

var _phase := PHASE_NONE
var _time_left := 0.0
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
var _skip_wait: Button

var _hud: CanvasLayer
var _clock: Label
var _objective: Label
var _crosshair: Control
var _role_tag: Label
var _game_font: Font
var _subtitle: Label
var _countdown: Label
var _role_callout: Label
var _action: Button
var _whistle: Button
var _roster: PanelContainer
var _stats: PanelContainer
var _stat_labels: Array = []
var _stat_buttons: Array = []
var _lock_button: Button
var _own_hearts: Array = []
var _map_label: Label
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
	_queued = true
	_queue_mode = mode
	_queue_time = 0.0
	_queue_players = 1
	_claim_room_map()
	_request_preload(_room_map)
	if not _packed_cache.has(_room_map):
		show_loading()


func debug_start_now() -> void:
	if _phase != PHASE_NONE or _wait_map:
		return
	_queued = true
	_queue_mode = "normal"
	_queue_players = 1
	_queue_time = NORMAL_FILL_SECONDS
	# Start Match stays on the caldera so copy and paste can be checked there.
	_room_map = MAP_PATHS[0]
	_peer_loads["local"] = _packed_cache.has(_room_map)
	_request_preload(_room_map)
	show_loading()
	_launch()


func debug_skip_wait() -> void:
	if _phase != PHASE_INTRO and _phase != PHASE_PLAN and _phase != PHASE_TO_HUNT:
		return
	_lock_everyone()
	_restore_play_clipmap()
	if _intro_cam and is_instance_valid(_intro_cam):
		_intro_cam.current = false
		_intro_cam.queue_free()
	_intro_cam = null
	var local = _local()
	if local and local.cart and is_instance_valid(local.cart) and local.cart.has_method("wake_drive_camera"):
		local.cart.call("wake_drive_camera")
	_phase = PHASE_HUNT
	_time_left = HUNT_SECONDS
	_set_drive_locked(false)


func cancel_queue() -> void:
	_queued = false
	_queue_mode = ""
	_queue_time = 0.0
	_queue_players = 0
	_room_map = ""
	_peer_loads.clear()
	hide_loading()


func room_map() -> String:
	return _room_map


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
	return _queue_players if _queued else 0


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
	_tick_load_dots(delta)
	_poll_room_load()
	if _queued:
		_queue_time += delta
		if (_queue_mode == "normal" or _queue_mode == "lobby") and _queue_time >= NORMAL_FILL_SECONDS:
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
	if key.keycode != KEY_SPACE or not key.pressed or key.echo:
		return
	var local = _local()
	if local == null or not local.alive:
		return
	if local.team == 1:
		_hider_action(local)
	else:
		_try_fire(local)
	get_viewport().set_input_as_handled()


func pick_map_path() -> String:
	var ready: PackedStringArray = []
	for path in MAP_PATHS:
		if _scene_has_spawns(path):
			ready.append(path)
	if ready.is_empty():
		return MAP_PATHS[0]
	return ready[randi() % ready.size()]


func _scene_has_spawns(path: String) -> bool:
	if not ResourceLoader.exists(path):
		return false
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return false
	return file.get_as_text().contains("SpawnPoint")


func _claim_room_map() -> void:
	if _room_map != "":
		return
	_room_map = pick_map_path()
	_peer_loads["local"] = false


func _request_preload(path: String) -> void:
	if path == "" or _packed_cache.has(path) or _inflight.has(path):
		return
	var err := ResourceLoader.load_threaded_request(path, "", true)
	if err == OK:
		_inflight.append(path)
		return
	var status := ResourceLoader.load_threaded_get_status(path)
	if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS or status == ResourceLoader.THREAD_LOAD_LOADED:
		_inflight.append(path)


func _poll_room_load() -> void:
	if _inflight.is_empty():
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
	if _queued and _queue_time < NORMAL_FILL_SECONDS and _room_loads_done():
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
	if _room_map == "":
		_claim_room_map()
		_request_preload(_room_map)
	if not _room_loads_done():
		show_loading()
		return
	_launch_map(_room_map)


func _launch_map(path: String) -> void:
	_queued = false
	_queue_players = SLOTS
	_round_mode = _queue_mode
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


func _try_boot() -> void:
	var scene := get_tree().current_scene
	if scene == null or not scene.is_node_ready():
		return
	if str(scene.scene_file_path) != _map_path:
		return
	_boot(scene)


func _boot(scene: Node) -> void:
	var marks := _markers(scene)
	if marks.is_empty():
		_wait_map = false
		_notice = "This map has no spawn points yet"
		hide_loading()
		get_tree().change_scene_to_file("res://client.tscn")
		return
	_wait_map = false
	_winner_team = -1
	_wp_done = false
	_action_held = false
	_spectate = null
	_dead_cam_on = false
	_fighters.clear()
	_phase = PHASE_INTRO
	_time_left = COUNT_SECONDS
	_layer_key = -1
	_layer_pending = -1
	_layer_wait = 0.0
	_grass_on = true
	_lava_open = -1.0
	_lava_viewer_y = -100000.0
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

	var roles: Array[int] = [0, 0, 0, 1, 1, 1, 2, 2, 2]
	roles.shuffle()
	var bot_index := 0
	for slot in SLOTS:
		var marker := marks[slot % marks.size()]
		var lap := int(slot / float(marks.size()))
		var cart: Variant = _CartScene.instantiate()
		cart.name = "MatchCart%d" % slot
		cart.team = int(roles[slot])
		cart.play_driver = slot == 0
		cart.drive_locked = true
		cart.owner_id = 1 if slot == 0 else -(slot + 1)
		scene.add_child(cart)
		cart.global_position = _spawn_position(scene, marker, lap)
		_face_marker(cart, marker)
		cart.collision_layer = 1
		cart.collision_mask = 1
		cart.floor_max_angle = deg_to_rad(55.0)
		cart.floor_snap_length = 0.35
		cart.up_direction = Vector3.UP
		if cart.has_method("stay_upright"):
			cart.call("stay_upright")

		var fighter := Fighter.new()
		fighter.cart = cart
		fighter.team = int(roles[slot])
		fighter.bot = slot != 0
		fighter.home = cart.global_position
		fighter.last_pos = cart.global_position
		fighter.ledge_pos = cart.global_position
		fighter.has_ledge = true
		fighter.points_left = 5 if fighter.team == 0 else 0
		if slot == 0:
			fighter.display_name = Account.display_name()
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
		elif slot == 0 and (fighter.team == 0 or fighter.team == 2):
			_attach_tools(cart, fighter.team == 2)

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


func _tick(delta: float) -> void:
	_fit_caldera_layers(delta)
	_refresh_lava_window()
	if _dressing != null and is_instance_valid(_dressing):
		_dressing.call("tick", delta, _phase, _time_left)
	_time_left -= delta
	_cool_fighters(delta)
	_move_tracers(delta)
	if _phase == PHASE_INTRO:
		if not _scene_is_caldera():
			_intro_spin += delta * 0.55
		_place_intro()
		_tick_bot_builds(delta)
		if _time_left <= 0.0:
			_finish_intro()
	elif _phase == PHASE_PLAN:
		_tick_motion(delta)
		_tick_records()
		_tick_hider_bots(delta)
		_tick_bot_builds(delta)
		_tick_dig_tools()
		_tick_triggers()
		if _time_left <= 0.0:
			_lock_everyone()
			_start_count(PHASE_TO_HUNT)
	elif _phase == PHASE_TO_HUNT:
		_tick_motion(delta)
		_tick_records()
		_tick_bot_builds(delta)
		if _time_left <= 0.0:
			_phase = PHASE_HUNT
			_time_left = HUNT_SECONDS
			_set_drive_locked(false)
	elif _phase == PHASE_HUNT:
		_tick_motion(delta)
		_tick_records()
		_tick_hider_bots(delta)
		_tick_bot_builds(delta)
		_tick_dig_tools()
		_tick_triggers()
		_check_wipe()
		if _winner_team < 0 and _time_left <= 0.0:
			if _alive_on(1) > 0:
				_declare(1)
			else:
				_declare(0)
	elif _phase == PHASE_TO_END:
		# Cars keep accelerating through this countdown. The tally locks them.
		_tick_motion(delta)
		if _time_left <= 0.0:
			_show_tally()
	_refresh_hud()


func _finish_intro() -> void:
	_restore_play_clipmap()
	if _intro_cam and is_instance_valid(_intro_cam):
		_intro_cam.current = false
		_intro_cam.queue_free()
	_intro_cam = null
	var local = _local()
	if local and local.cart and is_instance_valid(local.cart) and local.cart.has_method("wake_drive_camera"):
		local.cart.call("wake_drive_camera")
	_phase = PHASE_PLAN
	_time_left = PLAN_SECONDS
	_set_drive_locked(false)


func _start_count(phase: int) -> void:
	_phase = phase
	_time_left = COUNT_SECONDS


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


func _on_back() -> void:
	_clear_round()
	get_tree().change_scene_to_file("res://client.tscn")


func _clear_round() -> void:
	_phase = PHASE_NONE
	_winner_team = -1
	_time_left = 0.0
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
	_skip_wait = null
	_map_label = null
	_roster = null
	_stats = null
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
	_props_ready = false
	_prop_nodes.clear()
	_prop_spots = PackedVector3Array()


func _tick_motion(delta: float) -> void:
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
	var scene := get_tree().current_scene
	if scene == null or str(scene.name) != "The Caldera of Chicken Little":
		return false
	var lower := scene.get_node_or_null("Terrain3D2")
	if lower == null:
		return false
	var data = lower.get("data")
	if data == null:
		return false
	if _column_lava(scene, data, pos):
		return true
	return _lava_close(scene, data, pos)


# Steering samples the column under the point. Planting still uses the
# wider pad test. The column result is remembered for a quarter second.
func bot_spot_lava(pos: Vector3) -> bool:
	var scene := get_tree().current_scene
	if scene == null or str(scene.name) != "The Caldera of Chicken Little":
		return false
	var lower := scene.get_node_or_null("Terrain3D2")
	if lower == null:
		return false
	var data = lower.get("data")
	if data == null:
		return false
	return _column_lava(scene, data, pos)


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


# A step the cart should not drive. Steeper than about 50 degrees is a wall
# or a cliff. A hider dropping a shaft may still take that drop. A 45 degree
# ramp passes. Lava columns are blocked for every role.
func bot_path_blocked(from: Vector3, to: Vector3, allow_shaft: bool) -> bool:
	if bot_spot_lava(to):
		return true
	var here := bot_stand_height(from)
	var there := bot_stand_height(to)
	if not is_finite(there):
		return true
	if not is_finite(here):
		return false
	var run := Vector2(to.x - from.x, to.z - from.z).length()
	if run < 0.75:
		return false
	var rise := there - here
	# Same limit down the hill. A 45 degree ramp passes. A shaft or a wall does not.
	if absf(rise) > run * 1.19 and not (allow_shaft and rise < 0.0):
		return true
	return false


# Standing height at a spot, including a cave floor under a hole. Bots use the
# gap against the hunters when they want another level.
func bot_stand_height(spot: Vector3) -> float:
	var scene := get_tree().current_scene
	if scene == null:
		return NAN
	var top_h := NAN
	var low_h := NAN
	var top_hole := false
	var top := scene.get_node_or_null("Terrain3D")
	if top != null:
		var data = top.get("data")
		if data != null and bool(data.has_regionp(spot)):
			top_h = float(data.get_height(spot))
			top_hole = bool(data.get_control_hole(spot))
	var lower := scene.get_node_or_null("Terrain3D2")
	if lower != null:
		var data = lower.get("data")
		if data != null and bool(data.has_regionp(spot)):
			low_h = float(data.get_height(spot))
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
		if not fighter.cart.has_planted():
			continue
		fighter.tools_ready = true
		var show_dock := not bool(fighter.bot)
		_attach_tools(fighter.cart, false, show_dock)


func _tick_triggers() -> void:
	var local = _local()
	if local and local.alive and local.team != 1:
		if _action_held or Input.is_physical_key_pressed(KEY_SPACE):
			_try_fire(local)
	if _phase != PHASE_HUNT:
		return
	for fighter in _fighters:
		if fighter.bot:
			_bot_trigger(fighter)


func _cool_fighters(delta: float) -> void:
	for fighter in _fighters:
		fighter.fire_cd = maxf(fighter.fire_cd - delta, 0.0)
		fighter.whistle_cd = maxf(fighter.whistle_cd - delta, 0.0)


func _hunter_in_laser_range(fighter) -> bool:
	var hunter = _nearest_fighter(fighter, 0)
	if hunter == null or hunter.cart == null or not is_instance_valid(hunter.cart):
		return false
	if fighter == null or fighter.cart == null or not is_instance_valid(fighter.cart):
		return false
	var from_pos: Vector3 = fighter.cart.global_position
	var to_pos: Vector3 = hunter.cart.global_position
	return from_pos.distance_to(to_pos) <= LASER_RANGE


func _try_whistle(fighter) -> void:
	if _phase != PHASE_HUNT:
		return
	if fighter == null or int(fighter.team) != 1 or not bool(fighter.alive):
		return
	if float(fighter.whistle_cd) > 0.0:
		return
	if fighter.cart == null or not is_instance_valid(fighter.cart) or not fighter.cart.has_planted():
		return
	if not _hunter_in_laser_range(fighter):
		return
	fighter.whistles = int(fighter.whistles) + 1
	fighter.whistle_cd = WHISTLE_GAP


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


func _bot_trigger(fighter) -> void:
	if fighter.team == 1 or not fighter.alive or fighter.cart == null or not is_instance_valid(fighter.cart):
		return
	if fighter.brain != null and fighter.brain.has_method("may_fire"):
		var ready = fighter.brain.call("may_fire")
		if ready is bool and not bool(ready):
			return
	var want := 1 if fighter.team == 0 else 0
	var prey = _nearest_fighter(fighter, want)
	if prey == null and fighter.team == 0:
		prey = _nearest_fighter(fighter, 2)
	if prey == null or prey.cart == null or not is_instance_valid(prey.cart):
		return
	var aim: Vector3 = prey.cart.global_position - fighter.cart.global_position
	aim.y = 0.0
	var aim_len := aim.length()
	if aim_len > LASER_RANGE or aim.length_squared() < 0.01:
		return
	# The chase starts at twice this distance. The bolt still ends at LASER_RANGE.
	# Ghosts wait until the nose is nearly on the body.
	var limit := 0.42
	if int(fighter.team) == 0:
		limit = 0.7
	if fighter.cart.drive_forward().angle_to(aim.normalized()) > limit:
		return
	_try_fire(fighter)


func _try_fire(fighter) -> void:
	if fighter == null or not fighter.alive or fighter.team == 1:
		return
	if fighter.cart == null or not is_instance_valid(fighter.cart):
		return
	# Hunters and ghosts hold their fire through planning.
	if _phase != PHASE_HUNT:
		return
	if fighter.fire_cd > 0.0:
		return
	fighter.fire_cd = LASER_GAP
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
	if struck != null and (wall_dist < 0.0 or hit_dist <= wall_dist + 0.2):
		end = origin + dir * hit_dist
		if struck.alive and fighter.team != struck.team and struck.cart and is_instance_valid(struck.cart) and struck.cart.has_method("flash_hit"):
			struck.cart.call("flash_hit")
		_apply_hit(fighter, struck, _strength(fighter))
	elif wall_dist >= 0.0:
		end = origin + dir * wall_dist
	var travel := origin.distance_to(end)
	if travel < 0.2:
		return
	_spawn_beam(origin, dir, travel, TEAM_COLOR[clampi(int(fighter.team), 0, 2)], fighter.cart, forward_speed)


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
	return _segment_hits_box(local_a, local_b, min_b, max_b) * reach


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
	var min_b := Vector3(INF, INF, INF)
	var max_b := Vector3(-INF, -INF, -INF)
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
				var base := box.position
				var size := box.size
				for ix in 2:
					for iy in 2:
						for iz in 2:
							var corner := Vector3(
								base.x if ix == 0 else base.x + size.x,
								base.y if iy == 0 else base.y + size.y,
								base.z if iz == 0 else base.z + size.z)
							var local: Vector3 = cart.to_local(mesh_node.to_global(corner))
							min_b.x = minf(min_b.x, local.x)
							min_b.y = minf(min_b.y, local.y)
							min_b.z = minf(min_b.z, local.z)
							max_b.x = maxf(max_b.x, local.x)
							max_b.y = maxf(max_b.y, local.y)
							max_b.z = maxf(max_b.z, local.z)
				found = true
		for child in node.get_children():
			if str(child.name) == "TeamFlag" or str(child.name) == "DeadTag":
				continue
			pending.append(child)
	if not found:
		return {}
	return {"min": min_b, "max": max_b}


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
		return {"distance": traveled + step, "cart": owner}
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
	var pool := maxi(int(target.hits_per_heart), 1)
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
			attacker.kills = int(attacker.kills) + 1
			if int(attacker.team) == 0 and int(target.team) == 2:
				attacker.ghost_kills = int(attacker.ghost_kills) + 1
			if target.cart and is_instance_valid(target.cart):
				target.cart.drive_locked = true
				target.cart.drive_throttle = 0.0
				target.cart.drive_steer = 0.0
				if target.cart.has_method("present_death"):
					target.cart.call("present_death")
			_check_wipe()
			return


func _check_wipe() -> void:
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
			if _phase == PHASE_PLAN and int(fighter.team) == 0:
				hold = true
			fighter.cart.drive_locked = hold
			if hold:
				fighter.cart.drive_throttle = 0.0
				fighter.cart.drive_steer = 0.0
				if _phase == PHASE_PLAN and int(fighter.team) == 0:
					fighter.cart.velocity = Vector3.ZERO


func _alive_on(team: int) -> int:
	var count := 0
	for fighter in _fighters:
		if fighter.team == team and fighter.alive and not fighter.dummy:
			count += 1
	return count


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
	for fighter in _fighters:
		if not fighter.bot:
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


func _spawn_position(scene: Node, marker: Node3D, lap: int) -> Vector3:
	var spot := marker.global_position + Vector3(float(lap) * 3.5, 0.0, 0.0)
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
	if _cart_grounded(cart):
		return
	var scene := get_tree().current_scene
	if scene == null:
		return
	var pos: Vector3 = cart.global_position
	# The deck center only. A corner buried in a rock was lifting the
	# whole cart up the face.
	var feet_y := pos.y - 0.4
	if cart.has_method("body_support_points"):
		var reported = cart.call("body_support_points")
		if reported is PackedVector3Array and not reported.is_empty():
			var center_point: Vector3 = reported[0]
			feet_y = center_point.y
	var height := _sample_floor(scene, Vector3(pos.x, feet_y, pos.z), pos.y)
	if not is_finite(height):
		return
	var sink: float = height - feet_y
	var lift := support_lift(sink, false, cart.velocity.y > 1.0)
	if absf(lift) < 0.001:
		return
	_lift_cart(cart, Vector3(pos.x, pos.y + lift, pos.z))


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
	_action.text = "Shoot"
	_use_game_font(_action)
	_action.add_theme_font_size_override("font_size", 22)
	_action.anchor_left = 0.5
	_action.anchor_right = 0.5
	_action.anchor_top = 1.0
	_action.anchor_bottom = 1.0
	_action.offset_left = -90.0
	_action.offset_top = -92.0
	_action.offset_right = 90.0
	_action.offset_bottom = -36.0
	_action.pressed.connect(_on_action_click)
	_action.button_down.connect(func() -> void: _action_held = true)
	_action.button_up.connect(func() -> void: _action_held = false)
	_hud.add_child(_action)
	_whistle = Button.new()
	_whistle.focus_mode = Control.FOCUS_NONE
	_whistle.text = "Whistle"
	_use_game_font(_whistle)
	_whistle.add_theme_font_size_override("font_size", 22)
	_whistle.anchor_left = 0.5
	_whistle.anchor_right = 0.5
	_whistle.anchor_top = 1.0
	_whistle.anchor_bottom = 1.0
	_whistle.offset_left = -280.0
	_whistle.offset_top = -92.0
	_whistle.offset_right = -100.0
	_whistle.offset_bottom = -36.0
	_whistle.visible = false
	_whistle.pressed.connect(_on_whistle_click)
	_hud.add_child(_whistle)
	_skip_wait = Button.new()
	_skip_wait.focus_mode = Control.FOCUS_NONE
	_skip_wait.text = "Skip Wait"
	_use_game_font(_skip_wait)
	_skip_wait.add_theme_font_size_override("font_size", 14)
	_skip_wait.anchor_left = 0.0
	_skip_wait.anchor_right = 0.0
	_skip_wait.anchor_top = 0.0
	_skip_wait.anchor_bottom = 0.0
	_skip_wait.offset_left = 12.0
	_skip_wait.offset_top = 12.0
	_skip_wait.offset_right = 128.0
	_skip_wait.offset_bottom = 44.0
	_skip_wait.pressed.connect(debug_skip_wait)
	_hud.add_child(_skip_wait)

	_build_roster()
	_build_map_label()
	_build_hearts()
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
	title.text = _map_name()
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


func _build_map_label() -> void:
	_map_label = _make_label(18, Color(0.96, 0.95, 0.9))
	_map_label.text = _map_name()
	_map_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_map_label.clip_text = true
	_map_label.anchor_left = 1.0
	_map_label.anchor_right = 1.0
	_map_label.anchor_top = 1.0
	_map_label.anchor_bottom = 1.0
	_map_label.offset_left = -560.0
	_map_label.offset_top = -92.0
	_map_label.offset_right = -12.0
	_map_label.offset_bottom = -52.0
	_hud.add_child(_map_label)


func _map_name() -> String:
	var scene := get_tree().current_scene
	if scene == null:
		return ""
	return str(scene.name)


func _build_hearts() -> void:
	var row := HBoxContainer.new()
	row.anchor_left = 1.0
	row.anchor_right = 1.0
	row.anchor_top = 1.0
	row.anchor_bottom = 1.0
	row.offset_left = -164.0
	row.offset_top = -46.0
	row.offset_right = -12.0
	row.offset_bottom = -10.0
	row.alignment = BoxContainer.ALIGNMENT_END
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 4)
	_hud.add_child(row)
	var caption := _make_label(16, Color(0.95, 0.9, 0.88))
	caption.text = "Hearts"
	row.add_child(caption)
	_own_hearts.clear()
	for _heart in 3:
		var icon := HeartIcon.new()
		icon.setup(26.0)
		row.add_child(icon)
		_own_hearts.append(icon)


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
	var title := _make_label(20, Color(0.95, 0.94, 0.9))
	title.text = "Hunter loadout"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(title)
	_stat_labels.clear()
	_stat_buttons.clear()
	_add_stat_row(column, "Defense", "defense")
	_add_stat_row(column, "Speed", "speed")
	_add_stat_row(column, "Damage", "damage")
	for _line in 6:
		var detail := _make_label(15, Color(0.86, 0.88, 0.84))
		detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		column.add_child(detail)
		_stat_labels.append(detail)
	_lock_button = Button.new()
	_lock_button.focus_mode = Control.FOCUS_NONE
	_use_game_font(_lock_button)
	_lock_button.text = "Lock In"
	_lock_button.pressed.connect(_on_lock_pressed)
	column.add_child(_lock_button)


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
	_tally.offset_left = -280.0
	_tally.offset_top = -270.0
	_tally.offset_right = 280.0
	_tally.offset_bottom = 270.0
	_tally.add_theme_stylebox_override("panel", _panel_style())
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
	for _line in 6:
		var line := _make_label(18, Color(0.9, 0.91, 0.88))
		line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		column.add_child(line)
		_tally_lines.append(line)
	var back := Button.new()
	back.focus_mode = Control.FOCUS_NONE
	back.text = "Back to the client"
	back.custom_minimum_size = Vector2(220, 44)
	_use_game_font(back)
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
	if _skip_wait:
		_skip_wait.visible = _phase == PHASE_INTRO or _phase == PHASE_PLAN or _phase == PHASE_TO_HUNT
	_refresh_roster()
	_refresh_own_hearts(local)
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
		var mates := _living_teammates(local)
		_action.visible = true
		_action.disabled = mates.is_empty()
		_action.text = "Dead Cam"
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
		if local.cart.is_digging():
			_action.text = "Planting"
		elif local.cart.has_planted():
			_action.text = "Panic"
		else:
			_action.text = "Plant"
			var grounded := _cart_grounded(local.cart)
			_action.disabled = not grounded
	else:
		_action.visible = _phase == PHASE_HUNT
		_action.text = "Shoot"
	_refresh_whistle(local)


func _dead_cam_open() -> bool:
	return _phase == PHASE_PLAN or _phase == PHASE_TO_HUNT or _phase == PHASE_HUNT or _phase == PHASE_TO_END


# Living carts on the local team. Other teams are left out so a dead
# player cannot open an enemy camera.
func _living_teammates(local) -> Array:
	var mates: Array = []
	if local == null:
		return mates
	var team := int(local.team)
	for fighter in _fighters:
		if fighter == local or int(fighter.team) != team or not bool(fighter.alive):
			continue
		if fighter.cart == null or not is_instance_valid(fighter.cart):
			continue
		mates.append(fighter)
	return mates


func _sync_dead_cam(local) -> void:
	if not _dead_cam_on:
		_action_held = false
	var mates := _living_teammates(local)
	if _spectate == null or int(mates.find(_spectate)) < 0:
		if mates.is_empty():
			_spectate = null
		else:
			_spectate = mates[0]
	_dead_cam_on = true
	_apply_dead_cam(local)


func _cycle_dead_cam(local) -> void:
	var mates := _living_teammates(local)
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
		fighter.cart.call("set_view_active", on)


func _refresh_whistle(local) -> void:
	if _whistle == null:
		return
	var planted := false
	if local != null and bool(local.alive) and int(local.team) == 1:
		if local.cart != null and is_instance_valid(local.cart) and local.cart.has_planted():
			planted = _phase == PHASE_HUNT
	_whistle.visible = planted
	if not planted:
		return
	var cooling := float(local.whistle_cd) > 0.0
	_whistle.disabled = cooling or not _hunter_in_laser_range(local)


func _on_whistle_click() -> void:
	var local = _local()
	_try_whistle(local)


func _refresh_objective(local) -> void:
	if _objective == null:
		return
	var show := local != null and (_phase == PHASE_PLAN or _phase == PHASE_TO_HUNT or _phase == PHASE_HUNT or _phase == PHASE_TO_END)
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
	var best = null
	var best_dist: float = INF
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
		var there: Vector3 = cart.global_position
		var dist: float = camera.global_position.distance_squared_to(there)
		if dist < best_dist:
			best_dist = dist
			best = fighter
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


func _overhead_point(cart: Node3D) -> Vector3:
	var crown := cart.global_position + Vector3(0.0, 1.4, 0.0)
	if cart.has_method("body_crown_local"):
		crown = cart.to_global(Vector3(0.0, float(cart.call("body_crown_local")) + 0.35, 0.0))
	return crown


func _refresh_roster() -> void:
	for fighter in _fighters:
		if fighter.name_label and is_instance_valid(fighter.name_label):
			var suffix := " (you)" if not fighter.bot else ""
			fighter.name_label.text = "%s%s" % [fighter.display_name, suffix]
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
				_action.text = "Dead Cam"
		return
	if local.team == 1:
		_hider_action(local)
	else:
		_try_fire(local)


func _format_clock(seconds: float) -> String:
	var whole := maxi(ceili(seconds), 0)
	return "%d:%02d" % [int(whole / 60.0), whole % 60]


func game_font() -> Font:
	return _game_font


# The default theme already stores a font on Label, Button, and the other
# controls. A fallback font never replaces those entries, and a theme on the
# root window does not cross the CanvasLayer, so Matcha Boom is written onto
# the default theme itself. This runs in the game only. The editor keeps its font.
func _apply_game_font() -> void:
	if Engine.is_editor_hint():
		return
	var loaded: FontFile = load("res://font/Matcha Boom.ttf") as FontFile
	if loaded == null:
		return
	var font: FontFile = loaded
	if not loaded.data.is_empty():
		var copy := FontFile.new()
		copy.data = loaded.data
		font = copy
	var chain: Array[Font] = []
	var standard: Font = ThemeDB.fallback_font
	if standard != null:
		chain.append(standard)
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
	var tools_ready := false
	var hide_mark := false
	var hide_step := 0
	var hide_wait := 0.0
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

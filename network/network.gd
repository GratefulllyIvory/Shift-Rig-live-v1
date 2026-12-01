extends Node

# Dedicated server and browser clients share this autoload.
# Headless, a dedicated-server export, or `-- --server` listens on port 9080.
# `-- --client` connects to ws://127.0.0.1:9080.
# `-- --client=ws://host:9080` points at another machine.
# Editor play and a web export stay offline and run the local match.

const PORT := 9080
const MAX_PLAYERS := 9
const TEAMS := 3
const PLAYERS_PER_TEAM := 3
const MATCH_SECONDS := 180.0
const TAG_DISTANCE := 2.4
const RESPAWN_SAFE := 2.0
const ROLE_NAMES: PackedStringArray = ["hunter", "hider", "ghost"]
const CART_SCENE := preload("res://RigBases/basecart.tscn")
const SPAWN_SCRIPT := preload("res://network/spawn_point.gd")
const BOT_SCRIPT := preload("res://network/bot_brain.gd")
const SCORE_PATH := "user://shift_rig_matches.json"

var peer: WebSocketMultiplayerPeer
var is_server := false
var active := false
var players: Dictionary = {}
var team_scores: Array[int] = [0, 0, 0]
var match_active := false

var _spawner: MultiplayerSpawner
var _carts_root: Node3D
var _match_time := 0.0
var _sent_throttle := 0.0
var _sent_steer := 0.0
var _input_tick := 0
var _status: Label
var _reported_carts := false
var _lobby_serial := 0


func _ready() -> void:
	process_physics_priority = -10
	call_deferred("_boot")


func _boot() -> void:
	await get_tree().process_frame
	if _wants_server():
		start_server()
	elif _wants_client():
		start_client(_client_url())


func _wants_server() -> bool:
	for arg in OS.get_cmdline_user_args():
		if arg == "--client" or arg.begins_with("--client="):
			return false
		if arg == "--server":
			return true
	# A headless --script check is not the match server.
	if OS.get_cmdline_args().has("--script"):
		return false
	return OS.has_feature("dedicated_server") or DisplayServer.get_name() == "headless"


func _wants_client() -> bool:
	# A published browser build has no server on this machine. It plays the
	# local match. A real client still connects when the launch args ask it to.
	for arg in OS.get_cmdline_user_args():
		if arg == "--client" or arg.begins_with("--client="):
			return true
	return false


func _client_url() -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--client="):
			return arg.trim_prefix("--client=")
	return "ws://127.0.0.1:%d" % PORT


func start_server() -> void:
	if active:
		return
	_ensure_world()
	is_server = true
	peer = WebSocketMultiplayerPeer.new()
	var err := peer.create_server(PORT)
	if err != OK:
		push_error("Server failed: %s" % error_string(err))
		return
	multiplayer.multiplayer_peer = peer
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	active = true
	print("Server started on port ", PORT)
	_set_status("Server on %d" % PORT)
	fill_with_bots()
	start_match()


func start_client(url: String = "ws://127.0.0.1:9080") -> void:
	if active:
		return
	_ensure_world()
	is_server = false
	peer = WebSocketMultiplayerPeer.new()
	var err := peer.create_client(url)
	if err != OK:
		push_error("Client failed: %s" % error_string(err))
		return
	multiplayer.multiplayer_peer = peer
	active = true
	print("Connecting to ", url)
	_set_status("Connecting to %s" % url)


func _on_peer_connected(id: int) -> void:
	print("Peer connected: ", id)
	if not is_server:
		return
	if _human_count() >= MAX_PLAYERS:
		peer.disconnect_peer(id)
		return
	var team := assign_team()
	var slot := _take_bot_slot(team)
	players[id] = _record(team, slot, false)
	spawn_cart_for_player(id, team, slot)


func _on_peer_disconnected(id: int) -> void:
	print("Peer disconnected: ", id)
	if not is_server or not players.has(id):
		return
	var team := int(players[id].team)
	var slot := int(players[id].slot)
	_remove_player(id)
	_add_bot(team, slot)


func assign_team() -> int:
	var humans := [0, 0, 0]
	for record in players.values():
		if not record.bot and record.team >= 0 and record.team < TEAMS:
			humans[record.team] += 1
	var best := 0
	for team in range(1, TEAMS):
		if humans[team] < humans[best]:
			best = team
	return best


func fill_with_bots() -> void:
	if not is_server:
		return
	var next_id := -1
	for team in TEAMS:
		for slot in PLAYERS_PER_TEAM:
			if _occupied(team, slot):
				continue
			_add_bot(team, slot, next_id)
			next_id -= 1
	print("Bots filled, slots ", players.size())


func start_match() -> void:
	if not is_server:
		return
	team_scores = [0, 0, 0]
	_match_time = 0.0
	match_active = true
	open_lobby()
	print("Match started")


# Each lobby gets its own copy of a map. Two matches can use the same
# map at once because the copies are separate nodes.
func open_lobby() -> Node:
	if not Match.has_method("pick_map_path"):
		return null
	var path := ""
	if Match.has_method("room_map"):
		path = str(Match.room_map())
	if path == "":
		path = str(Match.pick_map_path())
	if path == "":
		return null
	var packed: PackedScene = null
	if Match.has_method("cached_scene"):
		packed = Match.cached_scene(path)
	if packed == null:
		packed = load(path) as PackedScene
	if packed == null:
		push_error("Lobby map failed to load: %s" % path)
		return null
	var folder := get_tree().root.get_node_or_null("Lobbies") as Node3D
	if folder == null:
		folder = Node3D.new()
		folder.name = "Lobbies"
		get_tree().root.add_child(folder)
	_lobby_serial += 1
	var shell := Node3D.new()
	shell.name = "Lobby%d" % _lobby_serial
	folder.add_child(shell)
	var map := packed.instantiate()
	shell.add_child(map)
	var placed: Array[Node] = []
	for child in map.get_children():
		if child is CharacterBody3D:
			placed.append(child)
	for child in placed:
		map.remove_child(child)
		child.free()
	print("Lobby ", _lobby_serial, " on ", map.name)
	return map


func spawn_cart_for_player(peer_id: int, team: int, slot: int) -> void:
	if _spawner == null:
		return
	var pos := get_spawn_position(team, slot)
	var cart: Node3D = _spawner.spawn({
		"id": peer_id,
		"team": team,
		"position": pos,
	})
	if cart == null:
		return
	players[peer_id].cart = cart
	if players[peer_id].bot:
		var brain = BOT_SCRIPT.new()
		brain.setup(team, pos)
		players[peer_id].brain = brain
	players[peer_id].safe_until = 0.0


func get_spawn_position(team: int, slot: int) -> Vector3:
	var matches: Array = []
	for node in get_tree().get_nodes_in_group("spawn_point"):
		if node is Node3D and int(node.team) == team:
			matches.append(node)
	matches.sort_custom(func(a, b) -> bool: return int(a.slot) < int(b.slot))
	if slot >= 0 and slot < matches.size():
		return matches[slot].global_position
	return Vector3(-14.0 + team * 14.0, 0.35, -5.0 + slot * 5.0)


func _physics_process(delta: float) -> void:
	if not active:
		return
	if is_server:
		_server_tick(delta)
	else:
		_send_local_input()
		_report_client_carts()


func _server_tick(delta: float) -> void:
	if not match_active:
		return
	_match_time += delta
	_tag_hiders()
	if _match_time >= MATCH_SECONDS:
		end_match()
		return
	for record in players.values():
		if record.bot and record.brain and record.cart and is_instance_valid(record.cart):
			record.brain.tick(delta, record.cart, _live_carts())


func end_match() -> void:
	if not is_server or not match_active:
		return
	match_active = false
	for record in players.values():
		if record.cart and is_instance_valid(record.cart):
			record.cart.drive_throttle = 0.0
			record.cart.drive_steer = 0.0
	var payload := {
		"ended_unix": int(Time.get_unix_time_from_system()),
		"duration_sec": int(MATCH_SECONDS),
		"scores": team_scores.duplicate(),
		"roles": ["hunter", "hider", "ghost"],
	}
	_write_score(payload)
	match_ended.rpc(payload)


@rpc("authority", "call_local", "reliable")
func match_ended(payload: Dictionary) -> void:
	var scores: Array = payload.get("scores", [])
	print("Match recorded ", scores)
	_set_status("Match over  hunter %s  hider %s  ghost %s" % [
		scores[0] if scores.size() > 0 else 0,
		scores[1] if scores.size() > 1 else 0,
		scores[2] if scores.size() > 2 else 0,
	])


@rpc("any_peer", "unreliable_ordered", "call_remote")
func submit_input(throttle: float, steer: float) -> void:
	if not is_server:
		return
	var id := multiplayer.get_remote_sender_id()
	if not players.has(id):
		return
	var cart = players[id].cart
	if cart and is_instance_valid(cart):
		cart.drive_throttle = clampf(throttle, -1.0, 1.0)
		cart.drive_steer = clampf(steer, -1.0, 1.0)


func _report_client_carts() -> void:
	if _reported_carts:
		return
	var count := _live_carts().size()
	if count < MAX_PLAYERS:
		return
	_reported_carts = true
	print("Client sees ", count, " carts")


func _send_local_input() -> void:
	if peer == null or peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		return
	var throttle := float(Input.is_physical_key_pressed(KEY_W)) - float(Input.is_physical_key_pressed(KEY_S))
	var steer := float(Input.is_physical_key_pressed(KEY_A)) - float(Input.is_physical_key_pressed(KEY_D))
	_input_tick += 1
	var changed := not is_equal_approx(throttle, _sent_throttle) or not is_equal_approx(steer, _sent_steer)
	if not changed and _input_tick % 8 != 0:
		return
	_sent_throttle = throttle
	_sent_steer = steer
	submit_input.rpc_id(1, throttle, steer)
	var mine := _local_cart()
	if mine:
		_set_status("%s   WASD drive" % ROLE_NAMES[int(mine.team)])


func _tag_hiders() -> void:
	for hider in players.values():
		if int(hider.team) != 1 or hider.cart == null or not is_instance_valid(hider.cart):
			continue
		if _match_time < float(hider.safe_until):
			continue
		for hunter in players.values():
			if int(hunter.team) != 0 or hunter.cart == null or not is_instance_valid(hunter.cart):
				continue
			var from: Vector3 = hunter.cart.global_position
			var to: Vector3 = hider.cart.global_position
			from.y = 0.0
			to.y = 0.0
			if from.distance_to(to) > TAG_DISTANCE:
				continue
			team_scores[int(hunter.team)] += 1
			_respawn(hider)
			break


func _respawn(record: Dictionary) -> void:
	var cart = record.cart
	if cart == null or not is_instance_valid(cart):
		return
	cart.global_position = get_spawn_position(int(record.team), int(record.slot))
	cart.velocity = Vector3.ZERO
	cart.drive_throttle = 0.0
	cart.drive_steer = 0.0
	record.safe_until = _match_time + RESPAWN_SAFE


func _write_score(payload: Dictionary) -> void:
	var all: Array = []
	if FileAccess.file_exists(SCORE_PATH):
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(SCORE_PATH))
		if parsed is Array:
			all = parsed
	all.append(payload)
	var file := FileAccess.open(SCORE_PATH, FileAccess.WRITE)
	if file == null:
		push_error("Score file failed: %s" % SCORE_PATH)
		return
	file.store_string(JSON.stringify(all, "\t"))
	print("Scores written to ", SCORE_PATH)


func _ensure_world() -> void:
	var host := get_tree().current_scene
	if host == null:
		host = get_tree().root
	var world := host.get_node_or_null("MatchWorld") as Node3D
	if world == null:
		world = Node3D.new()
		world.name = "MatchWorld"
		host.add_child(world)
	if world.get_node_or_null("Carts") == null:
		var carts := Node3D.new()
		carts.name = "Carts"
		world.add_child(carts)
	_carts_root = world.get_node("Carts")
	var spawner := world.get_node_or_null("CartSpawner") as MultiplayerSpawner
	if spawner == null:
		spawner = MultiplayerSpawner.new()
		spawner.name = "CartSpawner"
		world.add_child(spawner)
		spawner.spawn_path = NodePath("../Carts")
		spawner.add_spawnable_scene("res://RigBases/basecart.tscn")
		spawner.spawn_function = _spawn_cart
	_spawner = spawner
	if get_tree().get_nodes_in_group("spawn_point").is_empty():
		_add_fallback_arena(world)


func _add_fallback_arena(world: Node3D) -> void:
	if world.get_node_or_null("FallbackGround") == null:
		var ground := StaticBody3D.new()
		ground.name = "FallbackGround"
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(80.0, 1.0, 80.0)
		shape.shape = box
		shape.position = Vector3(0.0, -0.5, 0.0)
		ground.add_child(shape)
		var mesh_instance := MeshInstance3D.new()
		var slab := BoxMesh.new()
		slab.size = Vector3(80.0, 1.0, 80.0)
		mesh_instance.mesh = slab
		mesh_instance.position = Vector3(0.0, -0.5, 0.0)
		var material := StandardMaterial3D.new()
		material.albedo_color = Color(0.34, 0.38, 0.32)
		mesh_instance.material_override = material
		ground.add_child(mesh_instance)
		var wall_material := StandardMaterial3D.new()
		wall_material.albedo_color = Color(0.52, 0.48, 0.42)
		# Inner faces are 2 m inside the pad. Each wall runs past the corners
		# so a cart sliding along one face cannot leave through the end.
		_add_barrier(world, "FallbackWallNorth", wall_material, Vector3(88.0, 6.0, 4.0), Vector3(0.0, 2.0, 40.0))
		_add_barrier(world, "FallbackWallSouth", wall_material, Vector3(88.0, 6.0, 4.0), Vector3(0.0, 2.0, -40.0))
		_add_barrier(world, "FallbackWallEast", wall_material, Vector3(4.0, 6.0, 88.0), Vector3(40.0, 2.0, 0.0))
		_add_barrier(world, "FallbackWallWest", wall_material, Vector3(4.0, 6.0, 88.0), Vector3(-40.0, 2.0, 0.0))
		world.add_child(ground)
		var light := DirectionalLight3D.new()
		light.rotation_degrees = Vector3(-50.0, 30.0, 0.0)
		world.add_child(light)
	var spawns := world.get_node_or_null("Spawns") as Node3D
	if spawns == null:
		spawns = Node3D.new()
		spawns.name = "Spawns"
		world.add_child(spawns)
	for team in TEAMS:
		for slot in PLAYERS_PER_TEAM:
			var marker: Marker3D = SPAWN_SCRIPT.new()
			marker.name = "Spawn_%d_%d" % [team, slot]
			marker.team = team
			marker.slot = slot
			marker.position = Vector3(-14.0 + team * 14.0, 0.35, -5.0 + slot * 5.0)
			spawns.add_child(marker)


func _spawn_cart(data: Variant) -> Node:
	var info: Dictionary = data
	var cart: CharacterBody3D = CART_SCENE.instantiate()
	var peer_id := int(info.id)
	var team := int(info.team)
	cart.name = "Cart_%d" % (peer_id if peer_id > 0 else 100 + absi(peer_id))
	cart.owner_id = peer_id
	cart.team = team
	cart.position = info.position
	cart.sync_position = info.position
	cart.sync_rotation = cart.quaternion
	cart.set_multiplayer_authority(1)
	var camera := cart.get_node_or_null("Camera3D") as Camera3D
	if camera:
		camera.current = peer_id == multiplayer.get_unique_id()
	_add_sync(cart)
	return cart


func _add_sync(cart: Node) -> void:
	var sync := MultiplayerSynchronizer.new()
	sync.name = "MotionSync"
	sync.root_path = NodePath("..")
	sync.replication_interval = 0.05
	var config := SceneReplicationConfig.new()
	_track_always(config, ".:sync_position")
	_track_always(config, ".:sync_rotation")
	_track_always(config, ".:net_speed")
	sync.replication_config = config
	cart.add_child(sync)


func _track_always(config: SceneReplicationConfig, path: String) -> void:
	var node_path := NodePath(path)
	config.add_property(node_path)
	config.property_set_replication_mode(node_path, SceneReplicationConfig.REPLICATION_MODE_ALWAYS)


func _add_barrier(world: Node3D, wall_name: String, material: Material, size: Vector3, at: Vector3) -> void:
	var body := StaticBody3D.new()
	body.name = wall_name
	body.collision_layer = 1
	body.collision_mask = 1
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	shape.position = at
	body.add_child(shape)
	var mesh_instance := MeshInstance3D.new()
	var slab := BoxMesh.new()
	slab.size = size
	mesh_instance.mesh = slab
	mesh_instance.position = at
	mesh_instance.material_override = material
	body.add_child(mesh_instance)
	world.add_child(body)


func _add_bot(team: int, slot: int, id: int = 0) -> void:
	if id == 0:
		id = _next_bot_id()
	players[id] = _record(team, slot, true)
	spawn_cart_for_player(id, team, slot)


func _record(team: int, slot: int, bot: bool) -> Dictionary:
	return {
		"team": team,
		"slot": slot,
		"bot": bot,
		"cart": null,
		"brain": null,
		"safe_until": 0.0,
	}


func _take_bot_slot(team: int) -> int:
	for id in players.keys():
		var record: Dictionary = players[id]
		if record.bot and int(record.team) == team:
			var slot := int(record.slot)
			_remove_player(id)
			return slot
	return _open_slot(team)


func _open_slot(team: int) -> int:
	for slot in PLAYERS_PER_TEAM:
		if not _occupied(team, slot):
			return slot
	return 0


func _occupied(team: int, slot: int) -> bool:
	for record in players.values():
		if int(record.team) == team and int(record.slot) == slot:
			return true
	return false


func _remove_player(id: int) -> void:
	if not players.has(id):
		return
	var cart = players[id].cart
	players.erase(id)
	if cart and is_instance_valid(cart):
		cart.queue_free()


func _next_bot_id() -> int:
	var lowest := 0
	for id in players.keys():
		lowest = mini(lowest, int(id))
	return lowest - 1


func _human_count() -> int:
	var count := 0
	for record in players.values():
		if not record.bot:
			count += 1
	return count


func _live_carts() -> Array:
	var found: Array = []
	if _carts_root == null:
		return found
	for child in _carts_root.get_children():
		if child is Node3D and is_instance_valid(child):
			found.append(child)
	return found


func _local_cart() -> Node3D:
	for cart in _live_carts():
		if int(cart.owner_id) == multiplayer.get_unique_id():
			return cart
	return null


func _set_status(text: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	if _status == null:
		var layer := CanvasLayer.new()
		layer.name = "NetStatus"
		_status = Label.new()
		_status.position = Vector2(12, 12)
		_status.add_theme_color_override("font_color", Color(0.94, 0.95, 0.92))
		layer.add_child(_status)
		add_child(layer)
	_status.text = text

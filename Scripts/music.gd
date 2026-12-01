extends Node2D

# Lobby and map music. This node is an autoload, so a scene change does not
# stop the song. Browser playback does not honor a file loop, so the player
# starts the same stream again when it ends. The lobby player is forced onto
# stream playback so the Lobby bus EQ runs in a web export.

const LOBBY := "Lobby Music"
const LOBBY_BUS := "Lobby"
const LOBBY_PITCH := 1.12
const MAP_TRACK := {
	"The Caldera of Chicken Little": "Chicken Littles Rain Dance",
	"The Silicon Underground": "Darkneon Revival",
	"Nitro City": "Nitro City",
}

var _active: AudioStreamPlayer
var _scene_name := ""


func _ready() -> void:
	if Engine.is_editor_hint():
		return
	process_mode = Node.PROCESS_MODE_ALWAYS
	for child in get_children():
		if child is AudioStreamPlayer:
			var player := child as AudioStreamPlayer
			if player.name == LOBBY:
				_use_lobby_bus(player)
			player.finished.connect(_replay.bind(player))


func _process(_delta: float) -> void:
	if Engine.is_editor_hint():
		return
	var scene := get_tree().current_scene
	if scene == null:
		return
	var title := str(scene.name)
	if title == _scene_name:
		return
	_scene_name = title
	if MAP_TRACK.has(title):
		_play(str(MAP_TRACK[title]))
	else:
		_play(LOBBY)


func _input(event: InputEvent) -> void:
	if _active == null or _active.playing:
		return
	if event is InputEventMouseButton:
		var mouse := event as InputEventMouseButton
		if not mouse.pressed:
			return
	elif event is InputEventKey:
		var key := event as InputEventKey
		if not key.pressed or key.echo:
			return
	else:
		return
	_active.play()


func _use_lobby_bus(player: AudioStreamPlayer) -> void:
	player.pitch_scale = LOBBY_PITCH
	# Sample playback is the web default and skips AudioEffect buses. Center
	# mix writes a channel the browser stereo output does not play.
	player.playback_type = AudioServer.PLAYBACK_TYPE_STREAM
	player.mix_target = AudioStreamPlayer.MIX_TARGET_STEREO
	if AudioServer.get_bus_index(LOBBY_BUS) >= 0:
		player.bus = LOBBY_BUS
	else:
		player.bus = "Master"


func play_lobby() -> void:
	_play(LOBBY)


func track_name() -> String:
	if _active != null and is_instance_valid(_active):
		return str(_active.name)
	return LOBBY


func _play(node_name: String) -> void:
	var next := get_node_or_null(node_name) as AudioStreamPlayer
	if next == null:
		_stop()
		return
	if _active == next:
		if not next.playing:
			next.play()
		return
	_stop()
	_active = next
	next.play()


func _stop() -> void:
	for child in get_children():
		if child is AudioStreamPlayer:
			(child as AudioStreamPlayer).stop()
	_active = null


func _replay(player: AudioStreamPlayer) -> void:
	if player != _active:
		return
	player.play()

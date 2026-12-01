extends Node

## Match and menu sound effects. Cart sounds sit on the cart so the listener
## hears them inside a sphere. Button clicks stay on this node.

const _BUTTON := preload("res://musicandsfx/SFX/Button.wav")
const _DAMAGE := preload("res://musicandsfx/SFX/DamageTaken.mp3")
const _LASER := preload("res://musicandsfx/SFX/laser9.mp3")
const _MOTOR := preload("res://musicandsfx/SFX/motor_looping.mp3")
const _ROCK := preload("res://musicandsfx/SFX/rockshift.mp3")
const _SAND := preload("res://musicandsfx/SFX/sandshift.mp3")
const _WHISTLE := preload("res://musicandsfx/SFX/Whistle.wav")

const _NEAR := 2.0
const _FAR := 4.0
const _LASER_FALLBACK := 48.0
const _GAIN_DB := 0.0

var _clicks: AudioStreamPlayer
var _guest_motors: Array[Node] = []
var _shot_at: Dictionary = {}


func _ready() -> void:
	if Engine.is_editor_hint():
		return
	process_mode = Node.PROCESS_MODE_ALWAYS
	var poly := AudioStreamPolyphonic.new()
	poly.polyphony = 2
	_clicks = AudioStreamPlayer.new()
	_clicks.name = "Button"
	_clicks.stream = poly
	_clicks.volume_db = _GAIN_DB
	_clicks.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_clicks)
	_clicks.play()
	get_tree().node_added.connect(_watch_button)
	_scan(get_tree().root)


func button() -> void:
	_play_click(_BUTTON)


func attach(cart: Node) -> void:
	if Engine.is_editor_hint() or cart == null or not is_instance_valid(cart):
		return
	if _placed_map_cart(cart):
		return
	if cart.get_node_or_null("CartVoice") != null:
		return
	var voice := Voice.new()
	voice.name = "CartVoice"
	cart.add_child(voice)
	voice.bind(_MOTOR, _DAMAGE, _LASER, _ROCK, _SAND, _WHISTLE, _reach(_NEAR), _reach(_FAR))


func laser(cart: Node) -> void:
	_emit(cart, "laser")


func damage(cart: Node) -> void:
	_emit(cart, "damage")


func rock(cart: Node) -> void:
	_emit(cart, "rock")


func sand(cart: Node) -> void:
	_emit(cart, "sand")


func whistle(cart: Node) -> void:
	_emit(cart, "whistle")


func motor_slot(voice: Node, cart: Node) -> bool:
	_prune_motors()
	# The driven cart always keeps its motor. One other cart can be heard.
	if cart != null and bool(cart.get("play_driver")):
		return true
	if _guest_motors.has(voice):
		return true
	if _guest_motors.size() >= 1:
		return false
	_guest_motors.append(voice)
	return true


func motor_release(voice: Node) -> void:
	_guest_motors.erase(voice)


func _prune_motors() -> void:
	var live: Array[Node] = []
	for node in _guest_motors:
		if is_instance_valid(node):
			live.append(node)
	_guest_motors = live


func _one_shot_ok(cart: Node, kind: String) -> bool:
	if cart != null and bool(cart.get("play_driver")):
		return true
	var now := Time.get_ticks_msec()
	var last := int(_shot_at.get(kind, 0))
	if now - last < 280:
		return false
	_shot_at[kind] = now
	return true


func _emit(cart: Node, kind: String) -> void:
	if cart == null or not is_instance_valid(cart):
		return
	if not _one_shot_ok(cart, kind):
		return
	attach(cart)
	var voice := cart.get_node_or_null("CartVoice") as Voice
	if voice != null:
		voice.emit_kind(kind)


func _reach(multiplier: float) -> float:
	return _laser_range() * multiplier


func _laser_range() -> float:
	var match_node := get_node_or_null("/root/Match")
	if match_node == null:
		return _LASER_FALLBACK
	var script := match_node.get_script() as Script
	if script == null:
		return _LASER_FALLBACK
	var constants: Dictionary = script.get_script_constant_map()
	if not constants.has("LASER_RANGE"):
		return _LASER_FALLBACK
	return float(constants["LASER_RANGE"])


func _placed_map_cart(cart: Node) -> bool:
	if str(cart.name) != "basecart":
		return false
	var host := cart.get_parent()
	if host == null:
		return false
	var root_name := str(host.name)
	return root_name == "The Caldera of Chicken Little" or root_name == "The Silicon Underground" or root_name == "Nitro City"


func _watch_button(node: Node) -> void:
	if not (node is BaseButton):
		return
	var control := node as BaseButton
	if control.has_meta("sfx_hooked"):
		return
	control.set_meta("sfx_hooked", true)
	control.pressed.connect(_on_pressed.bind(control))


func _on_pressed(control: BaseButton) -> void:
	if bool(control.get_meta("sfx_quiet", false)):
		return
	button()


func _scan(node: Node) -> void:
	_watch_button(node)
	for child in node.get_children():
		_scan(child)


func _play_click(stream: AudioStream) -> void:
	if _clicks == null or stream == null:
		return
	if not _clicks.playing:
		_clicks.play()
	var playback := _clicks.get_stream_playback() as AudioStreamPlaybackPolyphonic
	if playback == null:
		return
	playback.play_stream(stream, 0.0, 0.0, _pitch())


func _pitch() -> float:
	return 1.0 + randf_range(-0.1, 0.1)


class Voice extends Node3D:
	const UNIT := 24.0
	const GAIN_DB := 0.0
	const MOVE_ON := 0.8
	const MOVE_OFF := 0.3
	const VOICES := 2

	var _motor: AudioStreamPlayer3D
	var _near: AudioStreamPlayer3D
	var _far: AudioStreamPlayer3D
	var _damage: AudioStream
	var _laser: AudioStream
	var _rock: AudioStream
	var _sand: AudioStream
	var _whistle: AudioStream
	var _moving := false
	var _motor_busy := false
	var _primed := false
	var _prev := Vector3.ZERO

	func bind(motor: AudioStream, damage: AudioStream, laser: AudioStream, rock: AudioStream, sand: AudioStream, whistle: AudioStream, near_reach: float, far_reach: float) -> void:
		_damage = damage
		_laser = laser
		_rock = rock
		_sand = sand
		_whistle = whistle
		var copied: Resource = motor.duplicate()
		var clip := copied as AudioStreamMP3
		if clip != null:
			clip.loop = true
		var motor_stream: AudioStream = clip if clip != null else motor
		_motor = _player("Motor", motor_stream, near_reach)
		_near = _player("Near", _poly(), near_reach)
		_far = _player("Far", _poly(), far_reach)
		add_child(_motor)
		add_child(_near)
		add_child(_far)
		_motor.finished.connect(_on_motor_finished)
		_near.play()
		_far.play()

	func emit_kind(kind: String) -> void:
		if _try_emit(kind):
			return
		if is_inside_tree():
			call_deferred("_try_emit", kind)

	func _process(delta: float) -> void:
		if _motor == null:
			return
		# Position change, so a planted cart keeps a quiet motor while its
		# last drive speed is still stored.
		var speed := _speed(delta)
		var go: bool = speed >= (MOVE_OFF if _moving else MOVE_ON)
		_moving = go
		# Loop the same play while the cart is moving. Stopping lets this pass finish.
		var allowed := false
		if go:
			allowed = _motor_ok()
		else:
			_release_motor()
		_set_motor_loop(allowed)
		if allowed:
			_start_motor()
		elif _motor.playing:
			_motor.stop()
			_motor_busy = false

	func _set_motor_loop(on: bool) -> void:
		var clip := _motor.stream as AudioStreamMP3
		if clip != null:
			clip.loop = on

	func _motor_ok() -> bool:
		var sfx := get_node_or_null("/root/Sfx")
		if sfx == null or not sfx.has_method("motor_slot"):
			return true
		return bool(sfx.call("motor_slot", self, get_parent()))

	func _release_motor() -> void:
		var sfx := get_node_or_null("/root/Sfx")
		if sfx != null and sfx.has_method("motor_release"):
			sfx.call("motor_release", self)

	func _start_motor() -> void:
		if _motor == null or _motor_busy:
			return
		_motor_busy = true
		_set_motor_loop(true)
		_motor.pitch_scale = 1.0
		_motor.play()

	func _on_motor_finished() -> void:
		_motor_busy = false

	func _try_emit(kind: String) -> bool:
		var stream := _stream_for(kind)
		var player: AudioStreamPlayer3D = _far if kind == "laser" else _near
		if stream == null or player == null:
			return true
		if not player.playing:
			player.play()
		var playback := player.get_stream_playback() as AudioStreamPlaybackPolyphonic
		if playback == null:
			return false
		# play_stream keeps this pitch for the whole shot.
		playback.play_stream(stream, 0.0, 0.0, _pitch())
		return true

	func _stream_for(kind: String) -> AudioStream:
		if kind == "laser":
			return _laser
		if kind == "damage":
			return _damage
		if kind == "rock":
			return _rock
		if kind == "sand":
			return _sand
		if kind == "whistle":
			return _whistle
		return null

	func _speed(delta: float) -> float:
		var here := global_position
		var speed := 0.0
		if _primed and delta > 0.0:
			speed = here.distance_to(_prev) / delta
		_prev = here
		_primed = true
		return speed

	func _player(node_name: String, stream: AudioStream, reach: float) -> AudioStreamPlayer3D:
		var player := AudioStreamPlayer3D.new()
		player.name = node_name
		player.stream = stream
		player.max_distance = reach
		player.unit_size = UNIT
		player.volume_db = GAIN_DB
		player.max_db = 3.0
		player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		player.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
		player.emission_angle_enabled = false
		player.max_polyphony = VOICES
		return player

	func _poly() -> AudioStreamPolyphonic:
		var poly := AudioStreamPolyphonic.new()
		poly.polyphony = VOICES
		return poly

	func _pitch() -> float:
		return 1.0 + randf_range(-0.1, 0.1)

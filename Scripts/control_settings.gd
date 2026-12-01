extends Node

## Volume and the reboundable keys. Mouse buttons stay on the mouse.
## Saved at user://shift_rig_controls.json.

const PATH := "user://shift_rig_controls.json"

const DEFAULT_VOLUME := 1.0
const OUTPUT_BOOST_DB := 0.0

var _volume := DEFAULT_VOLUME
var _keys: Dictionary = {}


func _ready() -> void:
	_keys = _defaults()
	_load()
	_apply_volume()


func volume() -> float:
	return _volume


func set_volume(linear: float) -> void:
	_volume = clampf(linear, 0.0, 1.0)
	_apply_volume()
	_save()


func key_forward() -> Key:
	return _code("forward")


func key_back() -> Key:
	return _code("back")


func key_left() -> Key:
	return _code("left")


func key_right() -> Key:
	return _code("right")


func key_cam_up() -> Key:
	return _code("cam_up")


func key_cam_down() -> Key:
	return _code("cam_down")


func key_cam_left() -> Key:
	return _code("cam_left")


func key_cam_right() -> Key:
	return _code("cam_right")


func action_key() -> Key:
	return _code("action")


func whistle_key() -> Key:
	return _code("whistle")


func is_action_key(code: int) -> bool:
	return code == int(_code("action"))


func is_whistle_key(code: int) -> bool:
	return code == int(_code("whistle"))


func key_name(code: Key) -> String:
	return OS.get_keycode_string(code)


func label_for(id: String) -> String:
	return key_name(_code(id))


func assign(id: String, code: int) -> bool:
	if not _keys.has(id):
		return false
	if code == KEY_NONE or code == KEY_ESCAPE:
		return false
	for other in _keys.keys():
		if str(other) == id:
			continue
		if int(_keys[other]) == code:
			return false
	_keys[id] = code
	_save()
	return true


func reset_defaults() -> void:
	_keys = _defaults()
	_volume = DEFAULT_VOLUME
	_apply_volume()
	_save()


func _code(id: String) -> Key:
	return int(_keys.get(id, _defaults()[id])) as Key


func _defaults() -> Dictionary:
	return {
		"forward": KEY_W,
		"back": KEY_S,
		"left": KEY_A,
		"right": KEY_D,
		"cam_up": KEY_UP,
		"cam_down": KEY_DOWN,
		"cam_left": KEY_LEFT,
		"cam_right": KEY_RIGHT,
		"action": KEY_SPACE,
		"whistle": KEY_T,
	}


func _apply_volume() -> void:
	var bus := AudioServer.get_bus_index("Master")
	if bus < 0:
		return
	var db := -80.0
	if _volume > 0.001:
		db = linear_to_db(_volume) + OUTPUT_BOOST_DB
	AudioServer.set_bus_volume_db(bus, db)


func _load() -> void:
	_keys = _defaults()
	if not FileAccess.file_exists(PATH):
		return
	var file := FileAccess.open(PATH, FileAccess.READ)
	if file == null:
		return
	var parsed = JSON.parse_string(file.get_as_text())
	file.close()
	if not parsed is Dictionary:
		return
	var data: Dictionary = parsed
	if data.has("volume"):
		_volume = clampf(float(data["volume"]), 0.0, 1.0)
	var saved = data.get("keys", {})
	if not (saved is Dictionary):
		return
	var saved_keys: Dictionary = saved
	var used := {}
	var repaired := {}
	var changed := false
	for id in _defaults().keys():
		var fallback := int(_defaults()[id])
		var code := fallback
		if saved_keys.has(id):
			code = int(saved_keys[id])
		else:
			changed = true
		if code == KEY_NONE or code == KEY_ESCAPE or used.has(code):
			code = fallback
			changed = true
		if code == KEY_NONE or code == KEY_ESCAPE or used.has(code):
			code = _first_free_default(used)
			changed = true
		repaired[str(id)] = code
		used[code] = true
		if not saved_keys.has(id) or int(saved_keys[id]) != code:
			changed = true
	_keys = repaired
	if changed:
		_save()


func _first_free_default(used: Dictionary) -> int:
	for id in _defaults().keys():
		var code := int(_defaults()[id])
		if not used.has(code):
			return code
	return int(KEY_W)


func _save() -> void:
	var file := FileAccess.open(PATH, FileAccess.WRITE)
	if file == null:
		return
	var payload := {"volume": _volume, "keys": _keys}
	file.store_string(JSON.stringify(payload))

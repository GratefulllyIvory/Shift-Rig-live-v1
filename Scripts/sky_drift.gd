extends WorldEnvironment

## Radians per second around world up. Pitch stays put, so the horizon stays level.
@export var yaw_speed := 0.02

const _TOP_AMBIENT := 0.75
const _TOP_SUN := 0.48
const _CAVE_AMBIENT := 0.0
const _CAVE_SUN := 0.0
const _CAVE_BLEND := 0.5
const _CAVE_EMISSION := 0.04
const _CAVE_ALBEDO := "res://demo/assets/textures/rock023_alb_ht.png"
const _CAVE_NORMAL := "res://demo/assets/textures/rock023_nrm_rgh.png"

var _sun: DirectionalLight3D
var _cave := 0.0
var _under := false
var _caldera := false
var _glow_strength := 1.0
var _glow_bloom := 0.05
var _reflect_off := false
var _emission_sent := -1.0


func _ready() -> void:
	call_deferred("_bind_cave_ceiling")
	if Engine.is_editor_hint() or environment == null:
		return
	# A copy keeps the saved sun alignment from being written back drifted.
	environment = environment.duplicate(true)
	_caldera = get_parent() != null and str(get_parent().name) == "The Caldera of Chicken Little"
	if not _caldera:
		return
	environment.ambient_light_energy = _TOP_AMBIENT
	_glow_strength = environment.glow_strength
	_glow_bloom = environment.glow_bloom
	var sun := get_parent().get_node_or_null("DirectionalLight3D")
	if sun is DirectionalLight3D:
		_sun = sun
		_sun.light_energy = _TOP_SUN


func _process(delta: float) -> void:
	if Engine.is_editor_hint() or environment == null:
		return
	var spin := environment.sky_rotation
	spin.y += yaw_speed * delta
	environment.sky_rotation = spin
	if not _caldera:
		return
	var want := 0.0
	if _in_cave():
		want = 1.0
	var step := delta / _CAVE_BLEND
	if _cave < want:
		_cave = minf(_cave + step, 1.0)
	else:
		_cave = maxf(_cave - step, 0.0)
	environment.ambient_light_energy = lerpf(_TOP_AMBIENT, _CAVE_AMBIENT, _cave)
	environment.glow_strength = lerpf(_glow_strength, 0.0, _cave)
	environment.glow_bloom = lerpf(_glow_bloom, 0.0, _cave)
	var reflect_off := _cave > 0.65
	if reflect_off != _reflect_off:
		_reflect_off = reflect_off
		environment.reflected_light_source = (
			Environment.REFLECTION_SOURCE_DISABLED if reflect_off else Environment.REFLECTION_SOURCE_SKY
		)
	if _sun != null:
		_sun.light_energy = lerpf(_TOP_SUN, _CAVE_SUN, _cave)
		# The ceiling mesh moves with the clipmap. Its shadow crawled across
		# the cave floor. Drop the shadow as soon as the camera goes under.
		var shadows := _cave < 0.05
		if _sun.shadow_enabled != shadows:
			_sun.shadow_enabled = shadows
	var glow := get_parent().get_node_or_null("LavaGlow")
	if glow != null and glow.has_method("set_room_light"):
		glow.call("set_room_light", 1.0 - _cave)
	var emission := 1.0 if _cave < 0.5 else _CAVE_EMISSION
	_send_emission(emission)


# The underside of the top floor samples the cave rock. Bind it after the
# terrain material exists so a reload cannot leave those samplers empty.
func _bind_cave_ceiling() -> void:
	if Engine.is_editor_hint():
		return
	var host := get_parent()
	if host == null or str(host.name) != "The Caldera of Chicken Little":
		return
	var terrain := host.get_node_or_null("Terrain3D")
	if terrain == null:
		return
	var mat: Variant = terrain.get("material")
	if mat == null or not mat.has_method("set_shader_param"):
		return
	var albedo: Texture2D = load(_CAVE_ALBEDO) as Texture2D
	var normal: Texture2D = load(_CAVE_NORMAL) as Texture2D
	if albedo != null:
		mat.call("set_shader_param", "cave_albedo", albedo)
	if normal != null:
		mat.call("set_shader_param", "cave_normal", normal)


func _send_emission(amount: float) -> void:
	if absf(amount - _emission_sent) < 0.02:
		return
	_emission_sent = amount
	var host := get_parent()
	if host == null:
		return
	var names: Array[String] = ["Terrain3D", "Terrain3D2"]
	for node_name in names:
		var terrain := host.get_node_or_null(node_name)
		if terrain == null:
			continue
		var mat = terrain.get("material")
		if mat != null and mat.has_method("set_shader_param"):
			mat.call("set_shader_param", "emission_scale", amount)


# The chase camera is parented to the cart. A slope puts that camera under
# the heightmap while the cart is still on the floor. The cave test follows
# the cart so the sun, the shadows, and the lava lights stay put.
func _actor_pos(cam: Camera3D) -> Vector3:
	var node: Node = cam
	while node != null:
		if node is CharacterBody3D:
			return (node as Node3D).global_position
		node = node.get_parent()
	return cam.global_position


# The sky ambient has no ceiling. Under the top mesh the fill, the sun,
# and the sky reflections go out. The lava keeps a short dim pool.
func _in_cave() -> bool:
	var cam := get_viewport().get_camera_3d()
	if cam == null or get_parent() == null:
		return false
	var top := get_parent().get_node_or_null("Terrain3D")
	if top == null:
		return false
	var data = top.get("data")
	if data == null:
		return false
	var pos := _actor_pos(cam)
	var top_h := NAN
	if bool(data.has_regionp(pos)):
		top_h = float(data.get_height(pos))
	var gap := NAN
	if is_finite(top_h):
		gap = top_h - pos.y
	var hole := is_finite(top_h) and bool(data.get_control_hole(pos))
	var enter := 1.4
	var leave := 0.45
	if hole:
		enter = 0.8
		leave = 0.3
	var under_top := false
	if is_finite(gap):
		if _under:
			under_top = gap > leave
		else:
			under_top = gap > enter
	if under_top or _near_lower(pos, top_h):
		_under = true
		return true
	_under = false
	return false


# A hole with no stored ceiling still counts when the camera is on the
# cave floor, well under the upper surface.
func _near_lower(pos: Vector3, top_h: float) -> bool:
	var host := get_parent()
	if host == null:
		return false
	var lower := host.get_node_or_null("Terrain3D2")
	if lower == null:
		return false
	var data = lower.get("data")
	if data == null or not bool(data.has_regionp(pos)):
		return false
	var low_h := float(data.get_height(pos))
	if not is_finite(low_h):
		return false
	if pos.y > low_h + 14.0:
		return false
	if is_finite(top_h) and pos.y > top_h - 1.4:
		return false
	return true

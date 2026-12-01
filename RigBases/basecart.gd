@tool
extends CharacterBody3D

const _CartPaint = preload("res://ugc/cart_paint.gd")

@export var acceleration := 10.0
@export var brake_force := 18.0
@export var max_speed := 48.0
@export var steer_speed := 2.0
@export var coast_drag := 12.0
@export var front_left: Node3D
@export var front_right: Node3D
@export var rear_left: Node3D
@export var rear_right: Node3D

# Three times the project default, so a cart that leaves the floor drops back onto the arena.
var _gravity: float = float(ProjectSettings.get_setting("physics/3d/default_gravity")) * 3.0
var _wheel_radius := 0.18
var _wheels: Array[Node3D] = []
var _speed_label: Label
var _saw_input := false
var _drive_camera: Camera3D
var _spectate_view := false
var _orbit_yaw := PI * 0.5
var _orbit_pitch := deg_to_rad(2.0)
var _orbit_distance := 9.0
var _editor_cam_inv_set := false
var _editor_cam_inv := Vector3.ZERO
var _ugc_mount: Node3D
var owner_id := 0
var team := 0
var play_driver := true
var drive_locked := false
var party_remote := false
var park_throttle := false
var drive_throttle := 0.0
var drive_steer := 0.0
var net_speed := 0.0
var sync_position := Vector3.ZERO
var sync_rotation := Quaternion.IDENTITY
var _vis_from := Vector3.ZERO
var _vis_to := Vector3.ZERO
var _rot_from := Quaternion.IDENTITY
var _rot_to := Quaternion.IDENTITY
var _vis_alpha := 1.0
var _camera_idle := 0.0
var _edit_tools: Node
var _body_visual: Node3D
var _visual_rest_position := Vector3.ZERO
var _visual_rest_rotation := Vector3.ZERO
var _digging := false
var _dug := false
var _planted := false
var _remote_plant_on := false
var _remote_plant_blend := 0.0
var _remote_plant_target := 0.0
var _remote_plant_settled := false
var _dig_time := 0.0
var _dig_drop := 0.0
var _platform_drop := 0.0
var _deck_rest := Vector3.ZERO
var _mount_rest := Vector3.ZERO
var _deck_rest_ready := false
var _wheel_rest: Array[Vector3] = []
var _panic_left := 0.0
var _floor_snap := -1.0
var _holding_plant := false
var _plant_hold := Vector3.ZERO
var _plant_mask := -1
# Nitro and Silicon decks meet in small seams. The move starts this far above
# the floor, then snaps back, so a lip shorter than that passes under the box.
# Flatter than about 16 degrees, the body also rests a few centimeters up.
const _RIDE_CLEAR := 0.08
const _RIDE_REST := 0.03
var _ride_supported := false
const _PLANT_PORTION := 0.65
var _dead_visual := false
var _death_after_flash := false
var _hit_flash := 0.0
var _flash_mat: StandardMaterial3D
var _flash_meshes: Array[MeshInstance3D] = []
var _flash_overrides: Array = []
var _match_base_speed := -1.0
var _fit_ready := false
var _fit_defense := 0
var _fit_speed := 0
var _fit_cart: Node3D
var _fit_cart_pos := Vector3.ZERO
var _fit_cart_scale := Vector3.ONE
var _fit_box: CollisionShape3D
var _fit_box_pos := Vector3.ZERO
var _fit_box_size := Vector3.ONE
var _fit_wheel_pos: Array[Vector3] = []
var _fit_wheel_scale: Array[Vector3] = []
var _fit_inner: Array[float] = []
var _fit_radius := 1.0
var _fit_guns: Array[Node3D] = []
var _fit_gun_scale: Array[Vector3] = []
var _wheel_radius_rest := -1.0
var _facing_yaw := 0.0
var _has_facing := false
const _VIS_INTERVAL := 0.05
const _VIS_SNAP := 4.0
@export_storage var surface_paint: Dictionary = {}
@export_storage var surface_eraser: Dictionary = {}
@export_storage var body_cage: PackedVector3Array = PackedVector3Array()
const _ORBIT_PITCH_MIN := deg_to_rad(-12.0)
const _ORBIT_PITCH_MAX := deg_to_rad(75.0)
const _ORBIT_YAW_SPEED := 1.7
const _ORBIT_PITCH_SPEED := 1.15
const _ORBIT_DISTANCE_MIN := 2.6
const _ORBIT_DISTANCE_MAX := 20.0
const _ORBIT_ZOOM_RATIO := 0.88
const _ORBIT_PITCH_HOME := deg_to_rad(2.0)
const _CAMERA_RECENTER_AFTER := 3.0
const _CAMERA_RECENTER_SPEED := 0.8
const _CAMERA_RECENTER_RATE := 3.0
const _CAMERA_CLEARANCE := 0.2
const _CAMERA_GROUND_GAP := 0.75
# Orbit a point above the deck so a shape placed on the cart stays under the view.
const _CAMERA_LIFT := 0.7
const _CAMERA_OCCLUDER_MASK := 1 | 4
const _MAX_CLIMB := deg_to_rad(55.0)
const _FALL_STEP := 0.4
const _FALL_STEP_LIMIT := 8
const _LAND_RESTITUTION := 0.08
const _LAND_BOUNCE_CAP := 1.2
const _FLOOR_SNAP := 0.35
# The body pitches with the slope. Roll stays on the mesh, and only part of it,
# so a cross-slope cannot yaw the heading or rock the collision box.
const _ROLL_SHARE := 0.4
const _ROLL_BLEND := 5.0
var _surface_up := Vector3.UP
var _roll_angle := 0.0
var _chassis_rest_y := NAN
var _mount_rest_y := NAN

func _ready() -> void:
	_CartPaint.restore(self)
	if Engine.is_editor_hint():
		_fit_editor_camera_scale()
		return
	_silence_placed_map_cart()
	floor_max_angle = _MAX_CLIMB
	floor_snap_length = _FLOOR_SNAP
	_collect_wheels()
	if not _wheels.is_empty() and _wheels[0] is MeshInstance3D:
		var first := _wheels[0] as MeshInstance3D
		var local_radius := maxf(first.get_aabb().size.x, first.get_aabb().size.y) * 0.5
		_wheel_radius = absf(local_radius * first.global_basis.get_scale().y)
		if _wheel_radius < 0.01:
			_wheel_radius = 0.18
	var camera := get_node_or_null("Camera3D") as Camera3D
	if camera == null:
		camera = get_node_or_null("basecart/Camera3D") as Camera3D
	if camera and _is_local_driver():
		camera.current = true
		_bind_drive_camera(camera)
	elif camera:
		camera.current = false
	if _is_local_driver() and not _match_round_active():
		_add_speed_label()
	if get_tree().current_scene == self:
		_add_test_ground()
		_add_ugc_tools()
	_prepare_remote_follow()
	_arm_sfx()


func _collect_wheels() -> void:
	for wheel in [front_left, front_right, rear_left, rear_right]:
		if wheel and wheel not in _wheels:
			_wheels.append(wheel)
	if _wheels.size() == 4:
		return
	for path in ["basecart/Cart/Wheel_FL", "basecart/Cart/Wheel_FR", "basecart/Cart/Wheel_RL", "basecart/Cart/Wheel_RR", "Cart/Wheel_FL", "Cart/Wheel_FR", "Cart/Wheel_RL", "Cart/Wheel_RR"]:
		var wheel := get_node_or_null(path) as Node3D
		if wheel and wheel not in _wheels:
			_wheels.append(wheel)
	if _wheels.size() == 4:
		return
	var wanted := {"Wheel_FL": false, "Wheel_FR": false, "Wheel_RL": false, "Wheel_RR": false}
	_find_wheels(self, wanted)


func _find_wheels(node: Node, wanted: Dictionary) -> void:
	if wanted.has(node.name) and not wanted[node.name] and node is Node3D:
		wanted[node.name] = true
		var wheel := node as Node3D
		if wheel not in _wheels:
			_wheels.append(wheel)
	for child in node.get_children():
		_find_wheels(child, wanted)


func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		_fit_editor_camera_scale()
		return
	_tick_dig(delta)
	_tick_remote_plant(delta)
	_tick_hit_flash(delta)
	if not _in_match() or is_multiplayer_authority():
		return
	_vis_alpha = minf(_vis_alpha + delta / _VIS_INTERVAL, 1.0)
	position = _vis_from.lerp(_vis_to, _vis_alpha)
	quaternion = _rot_from.slerp(_rot_to, _vis_alpha)
	if _is_local_driver():
		_update_orbit(delta)
		_place_drive_camera()
	elif _spectate_view:
		_place_drive_camera()


func _physics_process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	if party_remote:
		velocity = Vector3.ZERO
		if _drive_camera != null and is_instance_valid(_drive_camera) and _drive_camera.current:
			_place_drive_camera()
		return
	if _holding_plant and _panic_left <= 0.0:
		global_position = _plant_hold
		velocity = Vector3.ZERO
		if _is_local_driver() and not _in_match():
			_update_orbit(delta)
		_place_drive_camera()
		return
	if _in_match() and not is_multiplayer_authority():
		_spin_wheels(net_speed, _measure_yaw_rate(delta), delta)
		if _spectate_view:
			_place_drive_camera()
		return
	if _is_local_driver() and not _in_match():
		_update_orbit(delta)
	var throttle := drive_throttle
	var steer := drive_steer
	if drive_locked:
		throttle = 0.0
		steer = 0.0
	elif _is_local_driver() and not _in_match():
		throttle = _drive_axis(Controls.key_back(), Controls.key_forward())
		steer = _drive_axis(Controls.key_right(), Controls.key_left())
	# Planning hunters can face a camper. Throttle stays off so the cart does not roll.
	if park_throttle:
		throttle = 0.0
	if _digging:
		throttle = 0.0
		steer = 0.0
	var launching := _panic_left > 0.0
	if launching:
		_panic_left = maxf(_panic_left - delta, 0.0)
		if _panic_left <= 0.0 and _floor_snap >= 0.0:
			floor_snap_length = _floor_snap

	var ride := 0.0 if _panic_left > 0.0 else _ride_clearance()
	var support := Vector3.ZERO
	if ride > 0.0:
		support = _deck_support_normal(ride + 0.35)
	_ride_supported = support.y > 0.05
	if not is_on_floor() and not _ride_supported:
		velocity.y -= _gravity * delta

	var forward := _forward()
	var speed := Vector3(velocity.x, 0.0, velocity.z).dot(forward)
	var rate := acceleration
	if absf(throttle) < 0.01:
		rate = coast_drag
	elif throttle * speed < 0.0:
		rate = brake_force
	speed = move_toward(speed, throttle * max_speed, rate * delta)
	if _digging or park_throttle:
		speed = 0.0

	# Stopped steer still yaws. Reverse keeps the old flip so the nose
	# swings the other way while rolling backward. Yaw is around world up
	# so a side bank cannot sweep the nose around a tilted axle.
	var yaw_rate := _steer_yaw_rate(speed, throttle, steer)
	if absf(yaw_rate) > 0.0001:
		global_rotate(Vector3.UP, yaw_rate * delta)

	forward = _forward()
	# The launch frame keeps the hop. Floor snap would pull a short hop
	# back onto the ground before the cart clears it.
	if not launching:
		velocity.x = forward.x * speed
		velocity.z = forward.z * speed
	var landed_from := global_position
	var incoming_y := velocity.y
	var was_airborne := not is_on_floor()
	_align_to_slope(delta, support)
	if ride > 0.0 and (_ride_supported or is_on_floor()):
		var step_normal := get_floor_normal() if is_on_floor() else support
		if step_normal.y > 0.96:
			_hold_ride(ride)
	_move_along_motion(delta)
	if ride > 0.0 and _panic_left <= 0.0:
		var floor_normal := get_floor_normal() if is_on_floor() else _deck_support_normal(ride + 0.35)
		if floor_normal.y > 0.96:
			_hold_ride(_RIDE_REST)
			_ride_supported = true
		elif is_on_floor() or floor_normal.y > 0.05:
			_ride_supported = true
	_settle_landing(incoming_y)
	_catch_missed_floor(landed_from, incoming_y)
	if was_airborne and is_on_floor():
		_align_to_slope(delta, support)

	var travel := Vector3(velocity.x, 0.0, velocity.z).dot(forward)
	net_speed = travel
	if _in_match():
		sync_position = position
		sync_rotation = quaternion
	if absf(throttle) > 0.01 or absf(steer) > 0.01:
		_saw_input = true
	_spin_wheels(travel, yaw_rate, delta)
	_place_drive_camera()
	# After move_and_slide, so a lava respawn or a bot floor catch is not
	# overwritten by this step.
	var lava_match := get_node_or_null("/root/Match")
	if lava_match and lava_match.has_method("rescue_lava_cart"):
		lava_match.call("rescue_lava_cart", self, delta)
	if lava_match and lava_match.has_method("keep_bot_grounded"):
		lava_match.call("keep_bot_grounded", self)
	if _speed_label:
		if _wheels.is_empty():
			_speed_label.text = "Wheels not found"
		elif not _saw_input:
			_speed_label.text = "WASD drive, arrows orbit, scroll zoom, B build"
		else:
			_speed_label.text = "speed %.1f" % travel


# Match and the plant button call this. The raised ride is still grounded.
func deck_grounded() -> bool:
	return is_on_floor() or _ride_supported


func _ride_clearance() -> float:
	var node: Node = self
	while node != null:
		var label := str(node.name)
		if label == "Nitro City" or label == "The Silicon Underground":
			return _RIDE_CLEAR
		var path := str(node.scene_file_path)
		if path.ends_with("/nitro_city.tscn") or path.ends_with("/the_silicon_underground.tscn"):
			return _RIDE_CLEAR
		node = node.get_parent()
	return 0.0


func _deck_support_normal(reach: float) -> Vector3:
	var hit := _deck_hit(reach)
	if hit.is_empty():
		return Vector3.ZERO
	var normal: Vector3 = hit["normal"]
	if normal.y < cos(_MAX_CLIMB):
		return Vector3.ZERO
	var feet := _feet_center()
	var point: Vector3 = hit["position"]
	var along := (feet - point).dot(normal.normalized())
	# A hard fall keeps real landing contact until the body is close.
	if velocity.y < -3.0 and along > _RIDE_CLEAR + 0.05:
		return Vector3.ZERO
	if along > reach:
		return Vector3.ZERO
	return normal.normalized()


func _hold_ride(clear: float) -> void:
	if velocity.y < -3.0:
		return
	var hit := _deck_hit(clear + 0.8)
	if hit.is_empty():
		return
	var normal: Vector3 = hit["normal"]
	if normal.y < cos(_MAX_CLIMB):
		return
	normal = normal.normalized()
	var feet := _feet_center()
	var point: Vector3 = hit["position"]
	var along := (feet - point).dot(normal)
	if velocity.y > 0.4 and along >= clear:
		return
	# World up only. A correction along the slope normal shoves the cart downhill.
	var dy := clampf((clear - along) / normal.y, -0.25, 0.25)
	if absf(dy) < 0.001:
		if velocity.y < 0.0:
			velocity.y = 0.0
		return
	global_position.y += dy
	if velocity.y < 0.0:
		velocity.y = 0.0


func _deck_hit(reach: float) -> Dictionary:
	var world := get_world_3d()
	if world == null or collision_mask == 0:
		return {}
	var up := _surface_up
	if up.y < 0.2:
		up = Vector3.UP
	var feet := _feet_center()
	var from := feet + up * 0.35
	var to := feet - up * reach
	var query := PhysicsRayQueryParameters3D.create(from, to, collision_mask)
	query.exclude = [get_rid()]
	query.collide_with_areas = false
	query.hit_from_inside = true
	return world.direct_space_state.intersect_ray(query)


func _feet_center() -> Vector3:
	var points := body_support_points()
	if points.is_empty():
		return global_position
	return points[0]


func drive_forward() -> Vector3:
	return _forward()


# Nose of the pitched chassis. Drive stays flat so a slope cannot steer,
# and the laser uses this so the beam rides the hill instead of entering it.
func aim_forward() -> Vector3:
	var nose := -global_basis.x
	if nose.length_squared() < 0.0001:
		return _forward()
	return nose.normalized()


# Deck center and the up the shapes sit on. The mount carries the pitch
# and the chassis bank, so a placed box stays flush with the bodywork.
func deck_surface() -> Dictionary:
	var shape_node := get_node_or_null("CollisionShape3D2") as CollisionShape3D
	if shape_node == null or not (shape_node.shape is BoxShape3D):
		return {}
	var box_shape := shape_node.shape as BoxShape3D
	var top_local := shape_node.transform * Vector3(0.0, box_shape.size.y * 0.5, 0.0)
	var point: Vector3 = global_transform * top_local
	# The 0.3 body scale shortens this axis. Normalize any real axis.
	var normal := global_basis.y
	var mount := get_node_or_null("UGCMount") as Node3D
	if mount != null:
		var banked := mount.global_basis.y
		if banked.length_squared() > 0.0001:
			normal = banked
	if normal.length_squared() < 0.0001:
		return {}
	return {"point": point, "normal": normal.normalized()}


func is_digging() -> bool:
	return _digging


func dig_complete() -> bool:
	return _dug


func has_planted() -> bool:
	return _planted


# The bury is a mesh offset, so the other browser cannot see it on the root pose.
func plant_net() -> Dictionary:
	if not _digging and not _planted:
		return {}
	return {
		"dg": 1 if _digging else 0,
		"pl": 1 if _planted else 0,
		"dt": _dig_time,
	}


func show_remote_plant(digging: bool, planted: bool, dig_time: float) -> void:
	if not party_remote:
		return
	_remote_plant_on = digging or planted
	_remote_plant_settled = planted and not digging
	if digging:
		_remote_plant_target = clampf(dig_time / 1.4, 0.0, 1.0)
		_dig_time = dig_time
	elif planted:
		_remote_plant_target = 1.0
		_dig_time = maxf(dig_time, 1.4)
	else:
		_remote_plant_target = 0.0


func _tick_remote_plant(delta: float) -> void:
	if not party_remote:
		return
	if not _remote_plant_on and _remote_plant_blend <= 0.0:
		return
	_remember_visual()
	_remember_wheels()
	if not _remote_plant_on:
		_remote_plant_blend = 0.0
		_remote_plant_target = 0.0
		_apply_plant_pose(0.0, true)
		return
	if _remote_plant_settled or _remote_plant_target - _remote_plant_blend > 0.35:
		_remote_plant_blend = _remote_plant_target
	elif _remote_plant_blend < _remote_plant_target:
		_remote_plant_blend = minf(_remote_plant_blend + delta / 1.4, _remote_plant_target)
	if not _remote_plant_settled:
		_dig_time += delta
	_apply_plant_pose(_remote_plant_blend, _remote_plant_settled or _remote_plant_blend >= 1.0)


func start_dig() -> void:
	if _digging or _dug or _planted:
		return
	# Off the floor, the plant hold would freeze the cart in the air.
	# A bot seated on the heightmap counts, because terrain collision
	# only follows the local cart.
	if not deck_grounded():
		var seated := false
		if velocity.y <= 1.0:
			var match_node := get_node_or_null("/root/Match")
			if match_node != null and match_node.has_method("feet_on_ground"):
				var reported = match_node.call("feet_on_ground", self)
				if reported is bool:
					seated = bool(reported)
		if not seated:
			return
	_remember_visual()
	_remember_platform()
	_remember_wheels()
	_lift_onto_active_floor()
	_hold_for_plant()
	_digging = true
	_dig_time = 0.0
	drive_throttle = 0.0
	drive_steer = 0.0
	velocity.x = 0.0
	velocity.z = 0.0
	_play_cart_sfx("sand")


func panic_hop() -> void:
	_remember_visual()
	_remember_wheels()
	_digging = false
	_dug = false
	_planted = false
	_dig_time = 0.0
	if _body_visual and is_instance_valid(_body_visual):
		_body_visual.position = _visual_rest_position
		_body_visual.rotation = _visual_rest_rotation
	_restore_loose_wheels()
	_sync_platform(0.0)
	_release_plant_hold()
	if _floor_snap < 0.0:
		_floor_snap = floor_snap_length
	floor_snap_length = 0.0
	_panic_left = 0.45
	var hop := _forward()
	velocity.y = 8.0
	velocity.x = hop.x * 9.0
	velocity.z = hop.z * 9.0
	_play_cart_sfx("rock")


func wake_drive_camera() -> void:
	var camera := get_node_or_null("Camera3D") as Camera3D
	if camera == null:
		camera = get_node_or_null("basecart/Camera3D") as Camera3D
	if camera:
		_bind_drive_camera(camera)


func set_view_active(on: bool, chase: bool = false) -> void:
	if not on:
		_spectate_view = false
		if _drive_camera != null and is_instance_valid(_drive_camera):
			_drive_camera.current = false
		return
	var camera := _drive_camera
	if camera == null or not is_instance_valid(camera):
		camera = get_node_or_null("Camera3D") as Camera3D
		if camera == null:
			camera = get_node_or_null("basecart/Camera3D") as Camera3D
		if camera == null:
			return
		_spectate_view = chase or not _is_local_driver()
		_bind_drive_camera(camera)
		return
	_spectate_view = chase or not _is_local_driver()
	camera.current = true
	_place_drive_camera()


func front_muzzle() -> Vector3:
	var shape_node := get_node_or_null("CollisionShape3D2") as CollisionShape3D
	var local := Vector3(-6.2, 0.4, 0.0)
	if shape_node and shape_node.shape is BoxShape3D:
		var box := shape_node.shape as BoxShape3D
		local = shape_node.position + Vector3(-box.size.x * 0.5 - 0.8, 0.0, 0.0)
	return global_transform * local


func placed_block_count() -> int:
	var mount := get_node_or_null("UGCMount")
	if mount == null:
		return 0
	var count := 0
	for child in mount.get_children():
		if child is Node3D:
			count += 1
	return count


func apply_defense_width(points: int) -> void:
	apply_loadout(points, _fit_speed)


func apply_speed_boost(points: int) -> void:
	apply_loadout(_fit_defense, points)


# Defense widens the car on the axle. Speed grows the tires. Both can be
# called again as the points change. The tread stays on the old ground line,
# and the added tire width grows away from the body.
func apply_loadout(defense_points: int, speed_points: int) -> void:
	_capture_fit()
	_fit_defense = maxi(defense_points, 0)
	_fit_speed = maxi(speed_points, 0)
	var width := pow(1.1, float(_fit_defense))
	var tire := pow(1.1, float(_fit_speed))
	var extra := (tire - 1.0) * _fit_radius
	if _fit_cart != null and is_instance_valid(_fit_cart):
		_fit_cart.scale = Vector3(_fit_cart_scale.x, _fit_cart_scale.y, _fit_cart_scale.z * width)
		_fit_cart.position = _fit_cart_pos + Vector3(0.0, extra * 2.0, 0.0)
	if _fit_box != null and is_instance_valid(_fit_box) and _fit_box.shape is BoxShape3D:
		var box := (_fit_box.shape as BoxShape3D).duplicate() as BoxShape3D
		box.size = _fit_box_size
		box.size.z *= width
		box.size.y += extra * 2.0
		_fit_box.shape = box
		_fit_box.position = _fit_box_pos + Vector3(0.0, extra, 0.0)
	_collect_wheels()
	for index in _wheels.size():
		var wheel := _wheels[index]
		if wheel == null or not is_instance_valid(wheel):
			continue
		if index >= _fit_wheel_pos.size():
			continue
		var rest: Vector3 = _fit_wheel_pos[index]
		var base_scale := Vector3.ONE
		if index < _fit_wheel_scale.size():
			base_scale = _fit_wheel_scale[index]
		var placed := rest
		placed.y = rest.y - extra
		if index < _fit_inner.size():
			var inner_off := _fit_inner[index] * base_scale.z
			placed.z = rest.z + inner_off * (1.0 - tire)
		wheel.position = placed
		wheel.scale = base_scale * tire
	if _match_base_speed < 0.0:
		_match_base_speed = max_speed
	max_speed = _match_base_speed + 10.0 * float(_fit_speed)
	if _wheel_radius_rest < 0.0:
		_wheel_radius_rest = _wheel_radius
	_wheel_radius = _wheel_radius_rest * tire
	for index in _fit_guns.size():
		var gun := _fit_guns[index]
		if gun == null or not is_instance_valid(gun) or index >= _fit_gun_scale.size():
			continue
		gun.scale = _fit_gun_scale[index] * tire


func _capture_fit() -> void:
	if _fit_ready:
		return
	_collect_wheels()
	_fit_cart = _largest_body_mesh()
	if _fit_cart != null:
		_fit_cart_pos = _fit_cart.position
		_fit_cart_scale = _fit_cart.scale
	_fit_box = get_node_or_null("CollisionShape3D2") as CollisionShape3D
	if _fit_box != null and _fit_box.shape is BoxShape3D:
		_fit_box_pos = _fit_box.position
		_fit_box_size = (_fit_box.shape as BoxShape3D).size
	_fit_radius = 1.0
	for wheel in _wheels:
		if wheel == null or not is_instance_valid(wheel):
			_fit_wheel_pos.append(Vector3.ZERO)
			_fit_wheel_scale.append(Vector3.ONE)
			_fit_inner.append(0.0)
			continue
		_fit_wheel_pos.append(wheel.position)
		_fit_wheel_scale.append(wheel.scale)
		var inner := 0.0
		if wheel is MeshInstance3D and (wheel as MeshInstance3D).mesh:
			var aabb := (wheel as MeshInstance3D).get_aabb()
			_fit_radius = aabb.size.y * 0.5
			var near := aabb.position.z
			var far := aabb.position.z + aabb.size.z
			inner = near if wheel.position.z >= 0.0 else far
		_fit_inner.append(inner)
	if _wheel_radius_rest < 0.0:
		_wheel_radius_rest = _wheel_radius
	if _match_base_speed < 0.0:
		_match_base_speed = max_speed
	_capture_guns(self)
	_fit_ready = true


func _capture_guns(node: Node) -> void:
	for child in node.get_children():
		var lowered := str(child.name).to_lower()
		var named := child != self and child.name != "UGCMount" and (lowered.contains("gun") or lowered.contains("turret"))
		if named and child is Node3D:
			var gun := child as Node3D
			_fit_guns.append(gun)
			_fit_gun_scale.append(gun.scale)
			continue
		_capture_guns(child)


func _on_map_root(root_name: String) -> bool:
	return root_name == "The Caldera of Chicken Little" or root_name == "The Silicon Underground" or root_name == "Nitro City"


func _silence_placed_map_cart() -> void:
	if name != "basecart":
		return
	var host := get_parent()
	if host == null or not _on_map_root(str(host.name)):
		return
	if _match_waiting():
		play_driver = false


func _match_round_active() -> bool:
	var match_node := get_node_or_null("/root/Match")
	return match_node != null and match_node.has_method("driving_round") and bool(match_node.call("driving_round"))


func _match_waiting() -> bool:
	var match_node := get_node_or_null("/root/Match")
	return match_node != null and match_node.has_method("waiting_for_map") and bool(match_node.call("waiting_for_map"))


func _arm_sfx() -> void:
	if Engine.is_editor_hint():
		return
	var sfx := get_node_or_null("/root/Sfx")
	if sfx != null and sfx.has_method("attach"):
		sfx.call("attach", self)


func _play_cart_sfx(kind: String) -> void:
	if Engine.is_editor_hint():
		return
	var sfx := get_node_or_null("/root/Sfx")
	if sfx != null and sfx.has_method(kind):
		sfx.call(kind, self)


func _remember_visual() -> void:
	if _body_visual and is_instance_valid(_body_visual):
		return
	_body_visual = _largest_body_mesh()
	if _body_visual == null:
		return
	_visual_rest_position = _body_visual.position
	_visual_rest_rotation = _body_visual.rotation
	_dig_drop = _body_sink_distance(_body_visual)


func _body_sink_distance(body: Node3D) -> float:
	var parent := body.get_parent() as Node3D
	var span := _vertical_span(body as MeshInstance3D, parent)
	var min_y: float = span.x
	var max_y: float = span.y
	var height: float = maxf(max_y - min_y, 0.0)
	if height <= 0.0:
		return 0.0
	# The tire meshes hang below the box that rests on the ground. Measuring
	# from those tires buries the body completely. Keep 35% of the body
	# above the contact, so 65% stays covered.
	var surface_y: float = _support_y(parent)
	if is_nan(surface_y):
		surface_y = min_y
	var target_top: float = surface_y + height * (1.0 - _PLANT_PORTION)
	return maxf(max_y - target_top, 0.0)


func _vertical_span(mesh_node: MeshInstance3D, parent: Node3D) -> Vector2:
	if mesh_node == null or mesh_node.mesh == null or parent == null:
		return Vector2(0.0, 0.0)
	var aabb := mesh_node.get_aabb()
	var low := aabb.position
	var high := aabb.position + aabb.size
	var into: Transform3D = parent.global_transform.affine_inverse() * mesh_node.global_transform
	var min_y := INF
	var max_y := -INF
	for ix in 2:
		for iy in 2:
			for iz in 2:
				var corner := Vector3(
					low.x if ix == 0 else high.x,
					low.y if iy == 0 else high.y,
					low.z if iz == 0 else high.z)
				var parent_y := (into * corner).y
				min_y = minf(min_y, parent_y)
				max_y = maxf(max_y, parent_y)
	return Vector2(min_y, max_y)


# Bottom of the deck box in the body parent's space. That box is what
# the cart stands on.
func _support_y(parent: Node3D) -> float:
	if parent == null:
		return NAN
	var shape_node := get_node_or_null("CollisionShape3D2") as CollisionShape3D
	if shape_node == null or not (shape_node.shape is BoxShape3D):
		return NAN
	var box := shape_node.shape as BoxShape3D
	var bottom := Vector3(0.0, -box.size.y * 0.5, 0.0)
	var world: Vector3 = shape_node.global_transform * bottom
	return (parent.global_transform.affine_inverse() * world).y


func _remember_platform() -> void:
	if _deck_rest_ready:
		return
	var shape := get_node_or_null("CollisionShape3D2") as Node3D
	if shape:
		_deck_rest = shape.position
	var mount := get_node_or_null("UGCMount") as Node3D
	if mount:
		_mount_rest = mount.position
	_deck_rest_ready = true


func _sync_platform(drop: float) -> void:
	_remember_platform()
	_platform_drop = drop
	var shape := get_node_or_null("CollisionShape3D2") as Node3D
	if shape:
		shape.position = _deck_rest + _drop_in_parent(shape, drop)
	var mount := get_node_or_null("UGCMount") as Node3D
	if mount:
		mount.position = _mount_rest + _drop_in_parent(mount, drop)


# A missed lower floor leaves the wheels on a collision below the cave mesh.
# Lift back to that mesh first, then the usual 65% bury stays the same depth
# it has on the upper floor.
func plant_floor_lift(feet_y: float, floor_y: float) -> float:
	if not is_finite(feet_y) or not is_finite(floor_y):
		return 0.0
	var gap := floor_y - feet_y
	if gap <= 0.35:
		return 0.0
	return gap + 0.01


func _lift_onto_active_floor() -> void:
	var match_node := get_node_or_null("/root/Match")
	if match_node == null or not match_node.has_method("floor_height"):
		return
	# Sample under each corner. A slope makes the downhill corner far below
	# the height at the cart origin, and lifting that would change the upper
	# floor bury. Only a corner that has fallen through the floor under it moves.
	var points := body_support_points()
	var lift := 0.0
	for index in points.size():
		var point: Vector3 = points[index]
		var sampled: Variant = match_node.call("floor_height", point, point.y)
		if not sampled is float:
			continue
		lift = maxf(lift, plant_floor_lift(point.y, float(sampled)))
	if lift <= 0.0:
		return
	global_position.y += lift


func _hold_for_plant() -> void:
	if _holding_plant:
		return
	_holding_plant = true
	_plant_hold = global_position
	_plant_mask = collision_mask
	# Terrain shares layer 1 with the carts. Ignore it while the body sits
	# in the ground, or the floor pushes the cart back out.
	collision_mask = 0


func _release_plant_hold() -> void:
	_holding_plant = false
	if _plant_mask >= 0:
		collision_mask = _plant_mask
		_plant_mask = -1


func _remember_wheels() -> void:
	if not _wheel_rest.is_empty():
		return
	_collect_wheels()
	for wheel in _wheels:
		if wheel and is_instance_valid(wheel):
			_wheel_rest.append(wheel.position)
		else:
			_wheel_rest.append(Vector3.ZERO)


func _wheel_under_body(wheel: Node) -> bool:
	if _body_visual == null:
		return false
	var cursor := wheel.get_parent()
	while cursor:
		if cursor == _body_visual:
			return true
		cursor = cursor.get_parent()
	return false


func _drop_in_parent(node: Node3D, drop: float) -> Vector3:
	var source: Node3D = null
	if _body_visual:
		source = _body_visual.get_parent() as Node3D
	var parent: Node3D = node.get_parent() as Node3D
	if source == null or parent == null:
		return Vector3(0.0, -drop, 0.0)
	var world_delta: Vector3 = source.global_transform.basis * Vector3(0.0, -drop, 0.0)
	return parent.global_transform.basis.inverse() * world_delta


func _sink_loose_wheels(drop: float) -> void:
	for index in _wheels.size():
		var wheel := _wheels[index]
		if wheel == null or not is_instance_valid(wheel) or _wheel_under_body(wheel):
			continue
		if index >= _wheel_rest.size():
			continue
		wheel.position = _wheel_rest[index] + _drop_in_parent(wheel, drop)


func _restore_loose_wheels() -> void:
	for index in _wheels.size():
		var wheel := _wheels[index]
		if wheel == null or not is_instance_valid(wheel) or _wheel_under_body(wheel):
			continue
		if index >= _wheel_rest.size():
			continue
		wheel.position = _wheel_rest[index]


func _apply_plant_pose(blend: float, settled: bool) -> void:
	var drop := _dig_drop * blend
	if _body_visual and is_instance_valid(_body_visual):
		_body_visual.position = _visual_rest_position + _drop_in_parent(_body_visual, drop)
		if settled:
			_body_visual.rotation = _visual_rest_rotation
		else:
			var yaw := sin(_dig_time * 8.0) * 0.12 * blend
			_body_visual.rotation = _visual_rest_rotation + Vector3(sin(_dig_time * 11.0) * 0.05 * blend, yaw, sin(_dig_time * 6.0) * 0.04 * blend)
	_sink_loose_wheels(drop)
	_sync_platform(drop)


func _tick_dig(delta: float) -> void:
	if not _digging:
		return
	_remember_visual()
	_remember_wheels()
	_dig_time += delta
	var blend := clampf(_dig_time / 1.4, 0.0, 1.0)
	_apply_plant_pose(blend, blend >= 1.0)
	if blend >= 1.0:
		_digging = false
		_dug = true
		_planted = true


func body_mesh() -> MeshInstance3D:
	return _largest_body_mesh()


func body_muzzle() -> Vector3:
	var body := _largest_body_mesh()
	if body == null or body.mesh == null:
		return front_muzzle()
	var aabb := body.get_aabb()
	var center: Vector3 = body.to_global(aabb.get_center())
	var forward := aim_forward()
	var best := center.dot(forward)
	var low := aabb.position
	var high := aabb.position + aabb.size
	for ix in 2:
		for iy in 2:
			for iz in 2:
				var corner := Vector3(
					low.x if ix == 0 else high.x,
					low.y if iy == 0 else high.y,
					low.z if iz == 0 else high.z)
				var world: Vector3 = body.to_global(corner)
				var along := world.dot(forward)
				if along > best:
					best = along
	# Middle of the nose, a little above the deck so a pitched beam clears the slope.
	return center + forward * (best - center.dot(forward) + 0.35) + global_basis.y.normalized() * 0.18


func body_crown_local() -> float:
	var body := _largest_body_mesh()
	if body == null:
		return 1.6
	var aabb := body.get_aabb()
	var top: Vector3 = body.to_global(aabb.position + Vector3(aabb.size.x * 0.5, aabb.size.y, aabb.size.z * 0.5))
	return to_local(top).y


func flash_hit() -> void:
	if _dead_visual:
		return
	if _hit_flash <= 0.0:
		_remember_flash_meshes()
	_hit_flash = 0.2
	_paint_flash()


func present_death() -> void:
	if _dead_visual:
		return
	if _hit_flash > 0.0:
		_death_after_flash = true
		return
	_dead_visual = true
	var pending: Array[Node] = [self]
	while not pending.is_empty():
		var node: Node = pending.pop_back()
		if node is MeshInstance3D:
			var mesh_node := node as MeshInstance3D
			var mat := StandardMaterial3D.new()
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			mat.albedo_color = Color(0.55, 0.55, 0.55, 0.16)
			mat.cull_mode = BaseMaterial3D.CULL_DISABLED
			mesh_node.material_override = mat
			mesh_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		for child in node.get_children():
			pending.append(child)
	var tag := get_node_or_null("DeadTag") as Label3D
	if tag == null:
		tag = Label3D.new()
		tag.name = "DeadTag"
		tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		tag.fixed_size = true
		tag.font_size = 42
		tag.outline_size = 8
		tag.position = Vector3(0.0, body_crown_local() + 0.45, 0.0)
		var match := get_node_or_null("/root/Match")
		if match != null and match.has_method("game_font"):
			var used: Variant = match.call("game_font")
			if used is Font:
				tag.font = used as Font
		add_child(tag)
	tag.text = "dead"
	tag.modulate = Color(0.78, 0.78, 0.78, 1.0)
	tag.visible = true


func _tick_hit_flash(delta: float) -> void:
	if _hit_flash <= 0.0:
		return
	_hit_flash = maxf(_hit_flash - delta, 0.0)
	if _hit_flash > 0.0:
		return
	_restore_flash_materials()
	if _death_after_flash:
		_death_after_flash = false
		present_death()


func _remember_flash_meshes() -> void:
	_flash_meshes.clear()
	_flash_overrides.clear()
	var pending: Array[Node] = [self]
	while not pending.is_empty():
		var node: Node = pending.pop_back()
		if node is MeshInstance3D:
			var mesh_node := node as MeshInstance3D
			_flash_meshes.append(mesh_node)
			_flash_overrides.append(mesh_node.material_override)
		for child in node.get_children():
			pending.append(child)


func _paint_flash() -> void:
	if _flash_mat == null:
		_flash_mat = StandardMaterial3D.new()
		_flash_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_flash_mat.albedo_color = Color(1.0, 0.08, 0.06)
		_flash_mat.emission_enabled = true
		_flash_mat.emission = Color(1.0, 0.04, 0.03)
		_flash_mat.emission_energy_multiplier = 2.4
	for mesh_node in _flash_meshes:
		if mesh_node and is_instance_valid(mesh_node):
			mesh_node.material_override = _flash_mat


func _restore_flash_materials() -> void:
	for index in _flash_meshes.size():
		var mesh_node := _flash_meshes[index]
		if mesh_node == null or not is_instance_valid(mesh_node):
			continue
		mesh_node.material_override = _flash_overrides[index]
	_flash_meshes.clear()
	_flash_overrides.clear()


func _largest_body_mesh() -> MeshInstance3D:
	var best: MeshInstance3D
	var best_count := -1
	var pending: Array[Node] = [self]
	while not pending.is_empty():
		var node: Node = pending.pop_back()
		var lowered := str(node.name).to_lower()
		if node != self and (lowered.begins_with("wheel") or lowered.contains("tire")):
			continue
		if node is MeshInstance3D and (node as MeshInstance3D).mesh:
			var mesh := (node as MeshInstance3D).mesh
			if mesh.get_surface_count() > 0:
				var arrays: Array = mesh.surface_get_arrays(0)
				var raw = arrays[Mesh.ARRAY_VERTEX]
				var count := 0
				if raw is PackedVector3Array:
					count = (raw as PackedVector3Array).size()
				if count > best_count:
					best_count = count
					best = node as MeshInstance3D
		for child in node.get_children():
			pending.append(child)
	return best


func _prepare_remote_follow() -> void:
	if Engine.is_editor_hint() or not _in_match() or is_multiplayer_authority():
		return
	# The server owns the body. Layer 4 lets the camera dodge this cart
	# without the client physics step shoving it.
	collision_layer = 4
	collision_mask = 0
	velocity = Vector3.ZERO
	sync_position = position
	sync_rotation = quaternion
	_vis_from = position
	_vis_to = position
	_rot_from = quaternion
	_rot_to = quaternion
	var motion := get_node_or_null("MotionSync") as MultiplayerSynchronizer
	if motion and not motion.synchronized.is_connected(_on_motion_sync):
		motion.synchronized.connect(_on_motion_sync)


func _on_motion_sync() -> void:
	if position.distance_squared_to(sync_position) > _VIS_SNAP * _VIS_SNAP:
		position = sync_position
		quaternion = sync_rotation
		_vis_from = sync_position
		_vis_to = sync_position
		_rot_from = sync_rotation
		_rot_to = sync_rotation
		_vis_alpha = 1.0
		return
	_vis_from = position
	_vis_to = sync_position
	_rot_from = quaternion
	_rot_to = sync_rotation
	_vis_alpha = 0.0


func _in_match() -> bool:
	var net := get_node_or_null("/root/Network")
	return net != null and net.active


func _is_local_driver() -> bool:
	if not play_driver:
		return false
	if not _in_match():
		return true
	return owner_id == multiplayer.get_unique_id()


func _update_orbit(delta: float) -> void:
	var yaw_in := _drive_axis(Controls.key_cam_left(), Controls.key_cam_right())
	var pitch_in := _drive_axis(Controls.key_cam_down(), Controls.key_cam_up())
	var steering_camera := absf(yaw_in) > 0.01 or absf(pitch_in) > 0.01
	if steering_camera:
		_camera_idle = 0.0
	elif _cart_driving():
		_camera_idle += delta
	_orbit_yaw += yaw_in * _ORBIT_YAW_SPEED * delta
	_orbit_pitch = clampf(_orbit_pitch + pitch_in * _ORBIT_PITCH_SPEED * delta, _ORBIT_PITCH_MIN, _ORBIT_PITCH_MAX)
	# Build mode is the edit session. The sandbox starts there, and the
	# orbit stays where the player left it until they leave build mode.
	if _in_edit_mode():
		_camera_idle = 0.0
		return
	if not _cart_driving() or _camera_idle < _CAMERA_RECENTER_AFTER:
		return
	var blend := 1.0 - exp(-_CAMERA_RECENTER_RATE * delta)
	_orbit_yaw = lerp_angle(_orbit_yaw, _behind_yaw(), blend)
	_orbit_pitch = lerpf(_orbit_pitch, _ORBIT_PITCH_HOME, blend)


func _cart_driving() -> bool:
	return Vector2(velocity.x, velocity.z).length_squared() > _CAMERA_RECENTER_SPEED * _CAMERA_RECENTER_SPEED


func _in_edit_mode() -> bool:
	if _edit_tools == null or not is_instance_valid(_edit_tools):
		_edit_tools = _find_edit_tools()
	if _edit_tools == null or not _edit_tools.has_method("is_build_mode"):
		return false
	return bool(_edit_tools.call("is_build_mode"))


func _find_edit_tools() -> Node:
	var hosts: Array[Node] = []
	var parent := get_parent()
	if parent:
		hosts.append(parent)
	var scene := get_tree().current_scene if get_tree() else null
	if scene and scene not in hosts:
		hosts.append(scene)
	if scene and scene.get_parent() and scene.get_parent() not in hosts:
		hosts.append(scene.get_parent())
	for host in hosts:
		if host.has_method("is_build_mode"):
			return host
		var named := host.get_node_or_null("UGCTools")
		if named and named.has_method("is_build_mode"):
			return named
		for child in host.get_children():
			if child.has_method("is_build_mode"):
				return child
	return null


func _steer_yaw_rate(speed: float, throttle: float, steer: float) -> float:
	if absf(steer) <= 0.01:
		return 0.0
	var turn_sign := speed if absf(speed) > 0.15 else (throttle if absf(throttle) > 0.01 else 1.0)
	return steer * steer_speed * signf(turn_sign)


func _measure_yaw_rate(delta: float) -> float:
	var facing := _flat_yaw()
	var rate := 0.0
	if _has_facing and delta > 0.00001:
		rate = angle_difference(_facing_yaw, facing) / delta
	_facing_yaw = facing
	_has_facing = true
	return rate


func _flat_yaw() -> float:
	var forward := -global_transform.basis.x
	forward.y = 0.0
	if forward.length_squared() < 0.0001:
		return _facing_yaw
	forward = forward.normalized()
	return atan2(forward.x, forward.z)


func _spin_wheels(travel: float, yaw_rate: float, delta: float) -> void:
	# Positive local Z rolls the bottom of the tire toward +X.
	# A right yaw rolls the left tires forward. The inside tires are not
	# spun backward, so a stop-and-turn moves only the outside pair.
	if _wheel_radius < 0.001:
		return
	for wheel in _wheels:
		var side := _wheel_travel(travel, yaw_rate, wheel)
		wheel.rotate_object_local(Vector3(0.0, 0.0, 1.0), side / _wheel_radius * delta)


func _wheel_travel(travel: float, yaw_rate: float, wheel: Node3D) -> float:
	var boost := -yaw_rate * _wheel_lateral(wheel)
	if travel >= 0.0:
		return travel + maxf(boost, 0.0)
	return travel + minf(boost, 0.0)


func _wheel_lateral(wheel: Node3D) -> float:
	var left := global_transform.basis.z
	left.y = 0.0
	if left.length_squared() < 0.0001:
		return 0.0
	left = left.normalized()
	var offset := wheel.global_position - global_position
	offset.y = 0.0
	return offset.dot(left)


func _add_ugc_tools() -> void:
	var host := get_parent()
	if host == null or host.get_node_or_null("UGCTools"):
		return
	var tools: Node = preload("res://ugc/ugc_tool_controller.gd").new()
	tools.name = "UGCTools"
	host.add_child.call_deferred(tools)


func _drive_axis(negative_key: Key, positive_key: Key) -> float:
	# Physical keys only. Arrow keys are the orbit, so the ui_* actions
	# (which bind WASD and the arrows together) must not drive the cart.
	# One key on both sides of an axis would cancel itself and freeze the cart.
	if int(positive_key) != KEY_NONE and int(positive_key) == int(negative_key):
		return 1.0 if Input.is_physical_key_pressed(positive_key) else 0.0
	var positive := Input.is_physical_key_pressed(positive_key)
	var negative := Input.is_physical_key_pressed(negative_key)
	return float(positive) - float(negative)


func _unhandled_input(event: InputEvent) -> void:
	if Engine.is_editor_hint() or not _is_local_driver() or _drive_camera == null or not (event is InputEventMouseButton):
		return
	var button := event as InputEventMouseButton
	if not button.pressed:
		return
	# Scroll up shortens the orbit radius. Scroll down lengthens it.
	var direction := 0.0
	if button.button_index == MOUSE_BUTTON_WHEEL_UP:
		direction = 1.0
	elif button.button_index == MOUSE_BUTTON_WHEEL_DOWN:
		direction = -1.0
	else:
		return
	var notches := absf(button.factor)
	if notches < 0.001:
		notches = 1.0
	_orbit_distance = clampf(_orbit_distance * pow(_ORBIT_ZOOM_RATIO, direction * notches), _ORBIT_DISTANCE_MIN, _ORBIT_DISTANCE_MAX)
	_camera_idle = 0.0
	_place_drive_camera()
	get_viewport().set_input_as_handled()


func stay_upright() -> void:
	_surface_up = Vector3.UP
	_roll_angle = 0.0
	_apply_surface_basis(_surface_up)
	_apply_chassis_roll(0.0)


# The nose follows the slope ahead. A cross-slope only banks the mesh,
# and the heading stays on world up so the bank cannot steer the cart.
# In the air both ease upright. Past 55 degrees the floor is a wall.
func _align_to_slope(delta: float, support: Vector3 = Vector3.ZERO) -> void:
	var target_up := Vector3.UP
	var floor_up := Vector3.UP
	if is_on_floor():
		var normal := get_floor_normal()
		if normal.length_squared() > 0.0001 and normal.y > 0.05:
			floor_up = _clamped_floor_up(normal)
			target_up = _pitch_only_up(floor_up)
	elif support.y > 0.05:
		floor_up = _clamped_floor_up(support)
		target_up = _pitch_only_up(floor_up)
	var blend: float = 1.0 - exp(-12.0 * delta)
	if _surface_up.dot(target_up) > 0.9999:
		_surface_up = target_up
	else:
		_surface_up = _surface_up.slerp(target_up, blend).normalized()
	_apply_surface_basis(_surface_up)
	_ease_roll(floor_up, delta)


# Drop the left-right lean so the collision box stays level across the axle.
func _pitch_only_up(full_up: Vector3) -> Vector3:
	var heading := _forward()
	var side := Vector3(-heading.z, 0.0, heading.x)
	if side.length_squared() < 0.0001:
		return full_up
	side = side.normalized()
	var pitched := full_up - side * full_up.dot(side)
	if pitched.length_squared() < 0.0001 or pitched.y <= 0.05:
		return Vector3.UP
	return _clamped_floor_up(pitched)


func _ease_roll(full_up: Vector3, delta: float) -> void:
	var target := _roll_angle_for(full_up) * _ROLL_SHARE
	var blend := 1.0 - exp(-_ROLL_BLEND * delta)
	_roll_angle = lerpf(_roll_angle, target, blend)
	if absf(_roll_angle) < 0.00005:
		_roll_angle = 0.0
	_apply_chassis_roll(_roll_angle)


# The floor normal leans toward the downhill side. Positive local X drops
# the +Z side, which is the same side that lean points at.
func _roll_angle_for(full_up: Vector3) -> float:
	var local_up: Vector3 = global_basis.inverse() * full_up
	return atan2(local_up.z, maxf(local_up.y, 0.05))


func _apply_chassis_roll(angle: float) -> void:
	# Roll is visual only. Raise the pivot by the downhill drop so the low
	# tires stay on the collision face instead of cutting into the ground.
	var rise := absf(sin(angle)) * _axle_half()
	var chassis := get_node_or_null("basecart") as Node3D
	if chassis:
		if is_nan(_chassis_rest_y):
			_chassis_rest_y = chassis.position.y
		chassis.rotation.x = angle
		chassis.position.y = _chassis_rest_y + rise
	var mount := get_node_or_null("UGCMount") as Node3D
	if mount:
		if is_nan(_mount_rest_y):
			_mount_rest_y = mount.position.y
		mount.rotation.x = angle
		mount.position.y = _mount_rest_y + rise


func _axle_half() -> float:
	var shape_node := get_node_or_null("CollisionShape3D2") as CollisionShape3D
	if shape_node == null or not (shape_node.shape is BoxShape3D):
		return 4.0
	var box := shape_node.shape as BoxShape3D
	return box.size.z * 0.5


func _clamped_floor_up(normal: Vector3) -> Vector3:
	var up := normal.normalized()
	var lift := clampf(up.dot(Vector3.UP), -1.0, 1.0)
	var incline := acos(lift)
	if incline <= _MAX_CLIMB or incline < 0.0001:
		return up
	return Vector3.UP.slerp(up, _MAX_CLIMB / incline).normalized()


func _apply_surface_basis(surface_up: Vector3) -> void:
	var scl := global_basis.get_scale().x
	if scl < 0.0001:
		scl = 0.3
	var heading := -global_transform.basis.x
	heading.y = 0.0
	if heading.length_squared() < 0.0001:
		heading = Vector3.LEFT
	else:
		heading = heading.normalized()
	var up := surface_up.normalized()
	if up.y < 0.05:
		up = Vector3.UP
	# Keep the nose's flat heading. Projecting the axle onto a side slope
	# used to yaw it, and the next frame kept that yaw.
	var nose_y := -(heading.x * up.x + heading.z * up.z) / up.y
	var nose := Vector3(heading.x, nose_y, heading.z)
	if nose.length_squared() < 0.0001:
		nose = heading
	else:
		nose = nose.normalized()
	var axis_x := -nose * scl
	var axis_y := up * scl
	var axis_z := (-nose).cross(up)
	if axis_z.length_squared() < 0.0001:
		return
	axis_z = axis_z.normalized() * scl
	var origin := global_position
	global_transform = Transform3D(Basis(axis_x, axis_y, axis_z), origin)


# One move_and_slide can jump a thin ground mesh when the fall is long.
# Short sweeps stay on the collision, and a downward ray puts the body back
# on a floor the sweep still missed.
func _move_along_motion(delta: float) -> void:
	var speed := velocity.length()
	var motion := speed * delta
	if motion <= _FALL_STEP or speed < 0.001:
		move_and_slide()
		return
	var full := velocity
	var left := 1.0
	var taken := 0
	var hit := false
	while left > 0.0001 and taken < _FALL_STEP_LIMIT:
		taken += 1
		var portion := left
		var planned := speed * delta * left
		if planned > _FALL_STEP:
			portion = _FALL_STEP / (speed * delta)
			if portion > left:
				portion = left
		velocity = full * portion
		var step_y := velocity.y
		move_and_slide()
		if get_slide_collision_count() > 0 or is_on_floor():
			hit = true
			if portion > 0.0001:
				var slid := velocity / portion
				if step_y < 0.0 and slid.y > 0.0:
					slid.y = 0.0
				velocity = slid
			break
		left -= portion
	if not hit:
		velocity = full


func _settle_landing(incoming_y: float) -> void:
	if not is_on_floor() or incoming_y >= -1.5 or velocity.y <= 0.0:
		return
	var rebound := minf(-incoming_y * _LAND_RESTITUTION, _LAND_BOUNCE_CAP)
	if velocity.y > rebound:
		velocity.y = rebound


func _catch_missed_floor(start: Vector3, incoming_y: float) -> void:
	if is_on_floor() or incoming_y >= -4.0 or collision_mask == 0:
		return
	var world := get_world_3d()
	if world == null:
		return
	var feet := _body_feet_drop()
	var from_y := maxf(start.y, global_position.y) + feet + 1.0
	var from := Vector3(global_position.x, from_y, global_position.z)
	var to := Vector3(global_position.x, global_position.y - feet - 1.5, global_position.z)
	var query := PhysicsRayQueryParameters3D.create(from, to, collision_mask)
	query.exclude = [get_rid()]
	query.collide_with_areas = false
	query.hit_from_inside = true
	var hit: Dictionary = world.direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return
	var normal: Vector3 = hit["normal"]
	if normal.y < cos(_MAX_CLIMB):
		return
	var point: Vector3 = hit["position"]
	var feet_y := global_position.y - feet
	var start_feet := start.y - feet
	if point.y <= feet_y + 0.03 or point.y > start_feet + 0.2:
		return
	global_position.y += point.y - feet_y + 0.05
	var saved_x := velocity.x
	var saved_z := velocity.z
	velocity.x = 0.0
	velocity.z = 0.0
	velocity.y = -2.0
	move_and_slide()
	velocity.x = saved_x
	velocity.z = saved_z
	_settle_landing(incoming_y)


# Bottom of the deck box in world space: center and the four corners.
# The tires sit on this face, so a corner under the heightmap is a clip.
func body_support_points() -> PackedVector3Array:
	var points := PackedVector3Array()
	var shape_node := get_node_or_null("CollisionShape3D2") as CollisionShape3D
	if shape_node == null or not (shape_node.shape is BoxShape3D):
		points.append(global_position + Vector3(0.0, -0.4, 0.0))
		return points
	var box := shape_node.shape as BoxShape3D
	var center := shape_node.position
	var y := -box.size.y * 0.5
	var hx := box.size.x * 0.5
	var hz := box.size.z * 0.5
	var locals: Array[Vector3] = [
		center + Vector3(0.0, y, 0.0),
		center + Vector3(-hx, y, -hz),
		center + Vector3(-hx, y, hz),
		center + Vector3(hx, y, -hz),
		center + Vector3(hx, y, hz),
	]
	for local in locals:
		points.append(global_transform * local)
	return points


func _body_feet_drop() -> float:
	var shape_node := get_node_or_null("CollisionShape3D2") as CollisionShape3D
	if shape_node == null or shape_node.shape == null:
		return 0.4
	var box := shape_node.shape as BoxShape3D
	if box == null:
		return 0.4
	var bottom_local := shape_node.position.y - box.size.y * 0.5
	var scale_y := absf(global_basis.get_scale().y)
	if scale_y < 0.0001:
		scale_y = 0.3
	return -bottom_local * scale_y


func _forward() -> Vector3:
	# Front axle sits on -X in the model.
	var forward := -global_transform.basis.x
	forward.y = 0.0
	if forward.length_squared() < 0.0001:
		return Vector3.LEFT
	return forward.normalized()


func _add_test_ground() -> void:
	var ground := StaticBody3D.new()
	ground.name = "TestGround"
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

	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-50.0, 30.0, 0.0)
	ground.add_child(light)

	var marker_material := StandardMaterial3D.new()
	marker_material.albedo_color = Color(0.75, 0.45, 0.2)
	for i in range(1, 9):
		var marker := MeshInstance3D.new()
		var cube := BoxMesh.new()
		cube.size = Vector3(0.4, 0.5, 0.4)
		marker.mesh = cube
		marker.position = Vector3(-2.0 * i, 0.25, 0.0)
		marker.material_override = marker_material
		ground.add_child(marker)

	get_parent().add_child(ground)


func _fit_editor_camera_scale() -> void:
	# Editor preview inherits this body's scale. Match the camera's scale to
	# the inverse once per scale change so the viewport frustum stays square.
	var camera := get_node_or_null("Camera3D") as Camera3D
	if camera == null:
		camera = get_node_or_null("basecart/Camera3D") as Camera3D
	if camera == null or camera.top_level:
		return
	var inv := Vector3(
		1.0 / maxf(absf(scale.x), 0.0001),
		1.0 / maxf(absf(scale.y), 0.0001),
		1.0 / maxf(absf(scale.z), 0.0001)
	)
	if camera.scale.abs().distance_squared_to(inv) < 0.000001:
		_editor_cam_inv = inv
		_editor_cam_inv_set = true
		return
	if _editor_cam_inv_set and _editor_cam_inv.distance_squared_to(inv) < 0.0000001:
		return
	_editor_cam_inv = inv
	_editor_cam_inv_set = true
	camera.scale = inv


func apply_cart_paint_snapshot(data: Dictionary) -> void:
	_CartPaint.apply_snapshot(self, data)


func ugc_mount() -> Node3D:
	if _ugc_mount and is_instance_valid(_ugc_mount):
		return _ugc_mount
	var existing := get_node_or_null("UGCMount") as Node3D
	if existing:
		_ugc_mount = existing
		return existing
	var mount := Node3D.new()
	mount.name = "UGCMount"
	# Inverse the body scale once so a box parented here keeps world
	# scale 1 and still moves with the cart. Changing this later rescales
	# every box already on the deck.
	var body_scale := global_basis.get_scale().abs()
	mount.scale = Vector3(
		1.0 / maxf(body_scale.x, 0.0001),
		1.0 / maxf(body_scale.y, 0.0001),
		1.0 / maxf(body_scale.z, 0.0001)
	)
	add_child(mount)
	_ugc_mount = mount
	if _platform_drop != 0.0:
		mount.position = _mount_rest + _drop_in_parent(mount, _platform_drop)
	return mount


func deck_placement(world_point: Vector3, world_normal: Vector3, box_size: Vector3) -> Dictionary:
	var shape_node := get_node_or_null("CollisionShape3D2") as CollisionShape3D
	if shape_node == null or not (shape_node.shape is BoxShape3D):
		return {}
	var surface := deck_surface()
	if surface.is_empty() or world_normal.length_squared() < 0.0000001:
		return {}
	var up: Vector3 = surface.normal
	if world_normal.normalized().dot(up) < 0.75:
		return {}
	var box_shape := shape_node.shape as BoxShape3D
	var half := box_shape.size * 0.5
	var local_point: Vector3 = global_transform.affine_inverse() * world_point
	var in_shape: Vector3 = shape_node.transform.affine_inverse() * local_point
	if absf(in_shape.x) > half.x + 0.02 or absf(in_shape.z) > half.z + 0.02:
		return {}
	if in_shape.y < half.y - 0.35:
		return {}
	var cart_scale := global_basis.get_scale().abs()
	var margin := Vector3(
		box_size.x * 0.5 / maxf(cart_scale.x, 0.0001),
		box_size.y * 0.5 / maxf(cart_scale.y, 0.0001),
		box_size.z * 0.5 / maxf(cart_scale.z, 0.0001)
	)
	var limit_x := half.x - margin.x
	var limit_z := half.z - margin.z
	if limit_x < 0.0 or limit_z < 0.0:
		return {}
	var placed_shape := Vector3(
		clampf(in_shape.x, -limit_x, limit_x),
		half.y + margin.y,
		clampf(in_shape.z, -limit_z, limit_z)
	)
	var placed_world: Vector3 = global_transform * (shape_node.transform * placed_shape)
	return {"position": placed_world}


func _deck_pivot_world() -> Vector3:
	var shape_node := get_node_or_null("CollisionShape3D2") as CollisionShape3D
	if shape_node and shape_node.shape is BoxShape3D:
		var box_shape := shape_node.shape as BoxShape3D
		var top := Vector3(0.0, box_shape.size.y * 0.5, 0.0)
		return global_transform * (shape_node.transform * top)
	return global_position


func _bind_drive_camera(camera: Camera3D) -> void:
	# top_level drops the body scale so the frustum cannot shear.
	_drive_camera = camera
	camera.top_level = true
	camera.scale = Vector3.ONE
	camera.current = true
	camera.fov = 60.0
	camera.near = 0.05
	camera.far = 4500.0
	# Spawn facing is not world +X. Sit on the cart's back, basis +X.
	_orbit_yaw = _behind_yaw()
	_place_drive_camera()


func _behind_yaw() -> float:
	# Opening yaw PI/2 looks along world +X, the identity cart's back.
	var backward := global_transform.basis.x
	backward.y = 0.0
	if backward.length_squared() < 0.0001:
		return PI * 0.5
	backward = backward.normalized()
	return atan2(backward.x, backward.z)


func _place_drive_camera() -> void:
	if _drive_camera == null:
		return
	if _spectate_view:
		_orbit_yaw = _behind_yaw()
		_orbit_pitch = _ORBIT_PITCH_HOME
	_orbit_pitch = clampf(_orbit_pitch, _ORBIT_PITCH_MIN, _ORBIT_PITCH_MAX)
	# yaw 0 puts the eye on the deck pivot's +Z. Increasing yaw swings the
	# eye toward +X, which is screen-right from that pose.
	var pivot := _deck_pivot_world() + Vector3.UP * _CAMERA_LIFT
	var horizontal := cos(_orbit_pitch)
	var offset := Vector3(horizontal * sin(_orbit_yaw), sin(_orbit_pitch), horizontal * cos(_orbit_yaw)) * _orbit_distance
	var eye := _camera_clear_point(pivot, pivot + offset)
	_drive_camera.global_position = _camera_above_ground(eye)
	if _drive_camera.global_position.distance_squared_to(pivot) > 0.0001:
		_drive_camera.look_at(pivot, Vector3.UP)


# A live player who never finished loading stays in the match as a puppet.
# Their body is on the camera mask, and a cart parked on the hunter would
# pin the orbit against that body.
func _camera_excludes() -> Array[RID]:
	var skip: Array[RID] = []
	var mine := get_rid()
	if mine.is_valid():
		skip.append(mine)
	var tree := get_tree()
	if tree == null:
		return skip
	var scene := tree.current_scene
	if scene == null:
		return skip
	for child in scene.get_children():
		if child == self or not (child is CollisionObject3D):
			continue
		if not bool(child.get("party_remote")):
			continue
		var body := child as CollisionObject3D
		var rid := body.get_rid()
		if rid.is_valid():
			skip.append(rid)
	return skip


func _camera_clear_point(pivot: Vector3, desired: Vector3) -> Vector3:
	var motion := desired - pivot
	var distance := motion.length()
	if distance < 0.001:
		return desired
	var world := get_world_3d()
	if world == null:
		return desired
	var shape := SphereShape3D.new()
	shape.radius = 0.18
	var params := PhysicsShapeQueryParameters3D.new()
	params.shape = shape
	params.transform = Transform3D(Basis.IDENTITY, pivot)
	params.motion = motion
	params.collision_mask = _CAMERA_OCCLUDER_MASK
	params.exclude = _camera_excludes()
	params.collide_with_areas = false
	var fractions := world.direct_space_state.cast_motion(params)
	if fractions.size() < 2 or fractions[0] >= 0.999:
		return desired
	var allowed := maxf(fractions[0] * distance - _CAMERA_CLEARANCE, 0.35)
	return pivot + motion * (allowed / distance)


# The low orbit looks up at the sky, so the eye can ask to sit under the
# floor. Keep it above the ground the physics body hit.
func _camera_above_ground(eye: Vector3) -> Vector3:
	var world := get_world_3d()
	if world == null:
		return eye
	var query := PhysicsRayQueryParameters3D.create(eye + Vector3.UP * 8.0, eye + Vector3.DOWN * 4.0)
	query.collision_mask = 1
	query.exclude = [get_rid()]
	query.collide_with_areas = false
	var hit: Dictionary = world.direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return eye
	var point: Vector3 = hit["position"]
	var floor_y: float = point.y + _CAMERA_GROUND_GAP
	if eye.y < floor_y:
		eye.y = floor_y
	return eye


func _add_speed_label() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 5
	_speed_label = Label.new()
	_speed_label.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_speed_label.offset_left = -720.0
	_speed_label.offset_top = 16.0
	_speed_label.offset_right = -16.0
	_speed_label.offset_bottom = 48.0
	_speed_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_speed_label.add_theme_font_size_override("font_size", 22)
	_speed_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_speed_label.focus_mode = Control.FOCUS_NONE
	_speed_label.text = "WASD drive, arrows orbit, scroll zoom, B build"
	layer.add_child(_speed_label)
	add_child(layer)

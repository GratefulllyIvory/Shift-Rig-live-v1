extends RefCounted

# One steering brain for all three roles. The local match calls tick_round.
# With no target inside twice the laser range, a bot commits to one path
# ahead, to the right, or to the left, drives that path, then picks another.
# A target inside that range is chased, fled, or stalked. The dedicated
# server still calls tick(). Every drive path steers off lava, walls, and cliffs.

const HIDER_PANIC := 12.0
const HIDE_CROWD := 48.0
const HIDE_HOLD := 4.0
const HIDE_WAIT := 3.2
const HIDE_RETARGET := 4.5
const GHOST_RETARGET := 2.0
const WANDER_RADIUS := 8.0
const GHOST_ORBIT := 7.0
const TURN_FULL := 0.7
const HUNT_AGGRO := 96.0

var role := 0
var home := Vector3.ZERO
var wander := Vector3.ZERO
var phase := 0.0
var stuck_time := 0.0
var stuck_pos := Vector3.ZERO
var stuck_ready := false
var nest := Vector3.ZERO
var nest_set := false
var roam := 0.0
var hold_time := 0.0
var retarget_wait := 0.0
var fled := false
var strategy := 0
var attack_wait := 0.0
var strike_ready := false
var search_point := Vector3.ZERO
var search_set := false
var search_wait := 0.0
var search_radius := 28.0
var swerve_phase := 0.0
var build_step := 0
var build_wait := 0.0
var build_done := false
var cover_fresh := false
var dress_wait := 0.0
var search_gap := 100000.0
var leg_point := Vector3.ZERO
var leg_set := false
var leg_next := 0
var avoid_left := 0.0
var avoid_flip := 1.0
var shot_phase := 0
var sight_until: Dictionary = {}
var sight_open: Dictionary = {}


func setup(next_role: int, next_home: Vector3) -> void:
	role = next_role
	home = next_home
	wander = next_home
	phase = randf() * TAU
	strategy = randi() % 3
	attack_wait = 0.0
	if next_role == 2:
		attack_wait = 2.2 + float(strategy) * 0.8 + randf() * 1.6
	build_wait = 0.35 + randf() * 0.7
	search_radius = 26.0 + float(strategy) * 8.0


func replan_hide() -> void:
	var previous := strategy
	strategy = randi() % 3
	if strategy == previous:
		strategy = (previous + 1) % 3
	cover_fresh = true
	nest_set = false
	hold_time = 0.0
	retarget_wait = 0.0


func may_fire() -> bool:
	if role != 2:
		return true
	return strike_ready


func tick_round(delta: float, fighter, fighters: Array, hunting: bool) -> void:
	if fighter == null or fighter.cart == null:
		return
	var team := int(fighter.team)
	if team == 0:
		_hunt_round(delta, fighter, fighters, hunting)
	elif team == 1:
		_hide_round(delta, fighter, fighters, hunting)
	else:
		_ghost_round(delta, fighter, fighters, hunting)


func tick(_delta: float, cart, carts: Array) -> void:
	if cart == null:
		return
	if role == 0:
		_hunt(cart, carts)
	elif role == 1:
		_hide(cart, carts)
	else:
		_haunt(cart, carts)


func _hunt(cart, carts: Array) -> void:
	var target = _nearest(cart, carts, 1)
	if target == null:
		_drive(cart, home, 0.35)
		return
	_drive(cart, target.global_position, 1.0)


func _hide(cart, carts: Array) -> void:
	var threat = _nearest(cart, carts, 0)
	if threat:
		var away: Vector3 = cart.global_position - threat.global_position
		away.y = 0.0
		if away.length() < HIDER_PANIC and away.length_squared() > 0.01:
			_drive(cart, cart.global_position + away.normalized() * 10.0, 1.0)
			return
	if cart.global_position.distance_to(wander) < 1.6:
		wander = home + Vector3(randf_range(-WANDER_RADIUS, WANDER_RADIUS), 0.0, randf_range(-WANDER_RADIUS, WANDER_RADIUS))
	_drive(cart, wander, 0.55)


func _haunt(cart, carts: Array) -> void:
	var center := home
	var count := 0
	for other in carts:
		if other == cart or int(other.team) != 1:
			continue
		center += other.global_position
		count += 1
	if count > 0:
		center /= float(count + 1)
	var angle := Time.get_ticks_msec() * 0.00035 + phase
	var target := center + Vector3(cos(angle) * GHOST_ORBIT, 0.0, sin(angle) * GHOST_ORBIT)
	_drive(cart, target, 0.5)


func _nearest_role(cart, fighters: Array, team: int, reach: float):
	var best = null
	var best_distance := 100000.0
	var cart_pos: Vector3 = cart.global_position
	for other in fighters:
		if not other.alive or bool(other.get("dummy")) or int(other.team) != team:
			continue
		if other.cart == null or not is_instance_valid(other.cart) or other.cart == cart:
			continue
		var other_pos: Vector3 = other.cart.global_position
		var gap := other_pos - cart_pos
		gap.y = 0.0
		var distance := gap.length()
		if distance > reach or distance >= best_distance:
			continue
		best_distance = distance
		best = other
	return best


func _nearest(cart, carts: Array, team: int):
	var best = null
	var best_distance := 100000.0
	for other in carts:
		if other == cart or int(other.team) != team:
			continue
		var offset: Vector3 = other.global_position - cart.global_position
		offset.y = 0.0
		var distance := offset.length()
		if distance < best_distance:
			best_distance = distance
			best = other
	return best


func _hunt_round(delta: float, fighter, fighters: Array, hunting: bool) -> void:
	var cart = fighter.cart
	if not hunting:
		shot_phase = 0
		cart.drive_throttle = 0.0
		cart.drive_steer = 0.0
		return
	var reach := _aggro_range(cart)
	var target = _nearest_role(cart, fighters, 1, reach)
	if target == null:
		target = _nearest_role(cart, fighters, 2, reach)
	if target == null or target.cart == null:
		shot_phase = 0
		_run_leg(delta, cart)
		return
	leg_set = false
	var cart_pos: Vector3 = cart.global_position
	var prey_pos: Vector3 = target.cart.global_position
	var flat := prey_pos - cart_pos
	flat.y = 0.0
	var distance := flat.length()
	var aim := _lead_point(target.cart, 0.28)
	var throttle := 1.0
	# Inside the aggression radius, close in and keep the nose on the body
	# so the shot can land. Up close, ease off instead of orbiting.
	if distance <= reach:
		throttle = 0.92
		if distance < 9.0:
			aim = prey_pos
			throttle = 0.4
	aim += _separate(cart, fighters, 0, 5.5)
	_drive_or_unstick(delta, cart, aim, throttle)


func _search_range() -> float:
	if strategy == 1:
		return 56.0
	if strategy == 2:
		return 34.0
	return 46.0


func _patrol_search(delta: float, cart, fighters: Array) -> void:
	search_wait = maxf(search_wait - delta, 0.0)
	var cart_pos: Vector3 = cart.global_position
	var gap := 100000.0
	if search_set:
		gap = Vector2(cart_pos.x - search_point.x, cart_pos.z - search_point.z).length()
	var arrived := search_set and gap < 8.0
	var stalled := search_set and search_wait <= 0.0 and gap > search_gap - 4.0
	if not search_set or arrived or stalled:
		if arrived:
			search_radius = minf(search_radius + 12.0, 150.0)
		search_point = _next_search(cart, fighters)
		search_set = true
		search_wait = 10.0 + float(strategy) * 1.5
		search_gap = Vector2(cart_pos.x - search_point.x, cart_pos.z - search_point.z).length()
	elif search_wait <= 0.0:
		search_wait = 6.0
	_drive_or_unstick(delta, cart, search_point, 0.72)


func _next_search(cart, fighters: Array) -> Vector3:
	var session = _session(cart)
	var cart_pos: Vector3 = cart.global_position
	var origin := home
	if cart_pos.distance_to(home) > 40.0:
		origin = cart_pos
	var reach := minf(search_radius, 42.0)
	var best := origin
	var best_score := -100000.0
	for step in 8:
		var angle := phase + float(step) * TAU / 8.0 + search_radius * 0.02
		var spot := origin + Vector3(cos(angle) * reach, 0.0, sin(angle) * reach)
		var score := minf(_point_team_distance(spot, fighters, 0), 36.0)
		var nose: Vector3 = cart.call("drive_forward")
		nose.y = 0.0
		var to_spot := spot - cart_pos
		to_spot.y = 0.0
		if nose.length_squared() > 0.0001 and to_spot.length_squared() > 1.0:
			var facing := nose.normalized().dot(to_spot.normalized())
			score += facing * 28.0
			if facing < 0.0:
				score -= 40.0
		var heard := _whistle_pull(spot, fighters)
		if heard < 28.0:
			score += 22.0
		if _spot_lava(session, spot):
			score -= 200.0
		if score > best_score:
			best_score = score
			best = spot
	return best


# A whistle is a sound. The search leans toward that area and still needs a
# line of sight before the hunter commits to a chase.
func _whistle_pull(spot: Vector3, fighters: Array) -> float:
	var best := 100000.0
	for other in fighters:
		if not other.alive or bool(other.get("dummy")) or int(other.team) != 1:
			continue
		if int(other.whistles) <= 0:
			continue
		if other.cart == null or not is_instance_valid(other.cart):
			continue
		var pos: Vector3 = other.cart.global_position
		var gap := Vector2(spot.x - pos.x, spot.z - pos.z).length()
		if gap < best:
			best = gap
	return best


func _hide_round(delta: float, fighter, fighters: Array, hunting: bool) -> void:
	var cart = fighter.cart
	var planted := false
	var digging := false
	if cart.has_method("has_planted"):
		planted = bool(cart.has_planted())
	if cart.has_method("is_digging"):
		digging = bool(cart.is_digging())
	if bool(fighter.panicked):
		if not fled:
			replan_hide()
			fled = true
	else:
		fled = false
	if (planted or digging) and not bool(fighter.panicked):
		roam = 0.0
		hold_time = 0.0
		cart.drive_throttle = 0.0
		cart.drive_steer = 0.0
		return
	roam += delta
	retarget_wait = maxf(retarget_wait - delta, 0.0)
	var cart_pos: Vector3 = cart.global_position
	var hunter_gap_now: float = _nearest_team_distance(cart, fighters, 0)
	if hunter_gap_now > _aggro_range(cart) and not bool(fighter.panicked):
		_hide_leg(delta, cart)
		return
	var nest_gap := 1000.0
	if nest_set:
		nest_gap = Vector2(cart_pos.x - nest.x, cart_pos.z - nest.z).length()
	var nest_clear := 100000.0
	if nest_set:
		nest_clear = _point_team_distance(nest, fighters, 0)
	var hunter_gap: float = _nearest_team_distance(cart, fighters, 0)
	var shift := not nest_set
	if nest_set and retarget_wait <= 0.0 and nest_gap > 12.0 and nest_clear < 18.0:
		shift = true
	if shift:
		nest = _hide_pocket(cart, fighters)
		nest_set = true
		retarget_wait = HIDE_RETARGET
		hold_time = 0.0
		nest_gap = Vector2(cart_pos.x - nest.x, cart_pos.z - nest.z).length()
		nest_clear = _point_team_distance(nest, fighters, 0)
	# Arrived and the pocket is clear. Stay so the match can plant and build.
	# A hunter on the pocket sends them onward. Panic still flees below.
	if nest_gap < HIDE_HOLD and not bool(fighter.panicked) and hunter_gap >= 16.0:
		cart.drive_throttle = 0.0
		cart.drive_steer = 0.0
		return
	if nest_gap < HIDE_HOLD and not bool(fighter.panicked) and hunter_gap < 16.0 and retarget_wait <= 0.0:
		nest = _hide_pocket(cart, fighters)
		nest_set = true
		retarget_wait = HIDE_RETARGET
		hold_time = 0.0
		nest_gap = Vector2(cart_pos.x - nest.x, cart_pos.z - nest.z).length()
	if bool(fighter.panicked) and hunter_gap < HIDE_CROWD and nest_gap < HIDE_HOLD:
		nest = _hide_pocket(cart, fighters)
		nest_set = true
		retarget_wait = HIDE_RETARGET
		hold_time = 0.0
	hold_time = 0.0
	var throttle := 0.85
	if nest_gap < 14.0:
		throttle = 0.62
	if hunting or bool(fighter.panicked):
		throttle = 1.0
		if nest_gap < 14.0:
			throttle = 0.72
	_drive_or_unstick(delta, cart, nest, throttle)


func _hide_pocket(cart, fighters: Array) -> Vector3:
	var cart_pos: Vector3 = cart.global_position
	var away := _flee_vector(cart, fighters, 0)
	var personal := Vector3(cos(phase), 0.0, sin(phase))
	if away.length_squared() < 0.01:
		away = personal
	else:
		away = away.normalized() + personal * 0.8
	away = away.normalized()
	var side := Vector3.UP.cross(away)
	if side.length_squared() < 0.0001:
		side = Vector3.RIGHT
	side = side.normalized()
	var session = _session(cart)
	var best := cart_pos + away * 64.0
	var best_score := -100000.0
	var reaches: Array[float] = [56.0, 68.0, 80.0]
	if strategy == 0:
		reaches = [64.0, 88.0, 112.0]
	elif strategy == 1:
		reaches = [50.0, 62.0, 74.0]
	var slides: Array[float] = [-16.0, 0.0, 16.0]
	for reach in reaches:
		for slide in slides:
			var spot := cart_pos + away * reach + side * slide
			var score := _hide_score(spot, cart, fighters, session)
			if score > best_score:
				best_score = score
				best = spot
	for step in 6:
		var angle := phase + float(step) * TAU / 6.0
		var reach := 64.0
		if strategy == 0:
			reach = 96.0
		elif strategy == 1:
			reach = 58.0
		var dir := Vector3(cos(angle), 0.0, sin(angle))
		var spot := cart_pos + dir * reach
		var score := _hide_score(spot, cart, fighters, session)
		if score > best_score:
			best_score = score
			best = spot
	return best


func _hide_score(spot: Vector3, cart, fighters: Array, session) -> float:
	var clear := _point_team_distance(spot, fighters, 0)
	var score := minf(clear, 96.0)
	if strategy == 1 or strategy == 2:
		var ideal := 62.0
		if strategy == 2:
			ideal = 58.0
		score = 48.0 - absf(minf(clear, 120.0) - ideal) * 0.85
		if clear < HIDE_CROWD:
			score -= 36.0
		if _hunter_sees_point(spot, fighters) and clear < 72.0:
			score -= 28.0
	elif clear < HIDE_CROWD:
		score *= 0.35
	score -= _hider_crowd(spot, cart, fighters)
	if strategy == 0:
		score += _level_bonus(session, spot, fighters)
	var cover := _prop_bonus(session, spot)
	if strategy == 2:
		score += cover
	else:
		score += cover * 0.65
	if _spot_lava(session, spot):
		score -= 200.0
	return score


func _level_bonus(session, spot: Vector3, fighters: Array) -> float:
	if session == null or not session.has_method("bot_stand_height"):
		return 0.0
	var reported = session.call("bot_stand_height", spot)
	var stand := NAN
	if reported is float or reported is int:
		stand = float(reported)
	if not is_finite(stand):
		return 0.0
	var hunter_y := _team_mean_y(fighters, 0)
	var gap := absf(stand - hunter_y)
	if gap > 20.0:
		return 60.0
	if gap > 8.0:
		return 42.0
	return 0.0


func _prop_bonus(session, spot: Vector3) -> float:
	if session == null or not session.has_method("nearest_prop_gap"):
		return 0.0
	var reported = session.call("nearest_prop_gap", spot)
	var gap := 100000.0
	if reported is float or reported is int:
		gap = float(reported)
	if gap < 18.0:
		return 30.0
	if gap < 40.0:
		return 12.0
	return 0.0


func _team_mean_y(fighters: Array, team: int) -> float:
	var total := 0.0
	var count := 0
	for other in fighters:
		if not other.alive or bool(other.get("dummy")) or int(other.team) != team:
			continue
		if other.cart == null or not is_instance_valid(other.cart):
			continue
		var pos: Vector3 = other.cart.global_position
		total += pos.y
		count += 1
	if count == 0:
		return 0.0
	return total / float(count)


func _hunter_sees_point(spot: Vector3, fighters: Array) -> bool:
	for other in fighters:
		if not other.alive or bool(other.get("dummy")) or int(other.team) != 0:
			continue
		if other.cart == null or not is_instance_valid(other.cart):
			continue
		var origin: Vector3 = other.cart.global_position
		var gap := spot - origin
		gap.y = 0.0
		var distance := gap.length()
		if distance > 72.0 or distance < 0.5:
			continue
		var forward: Vector3 = other.cart.call("drive_forward")
		forward.y = 0.0
		if forward.length_squared() < 0.0001:
			continue
		if forward.normalized().dot(gap.normalized()) > 0.45:
			return true
	return false


func _hider_crowd(spot: Vector3, cart, fighters: Array) -> float:
	var penalty := 0.0
	for other in fighters:
		if not other.alive or bool(other.get("dummy")) or int(other.team) != 1:
			continue
		if other.cart == null or not is_instance_valid(other.cart) or other.cart == cart:
			continue
		var other_pos: Vector3 = other.cart.global_position
		var gap := spot.distance_to(other_pos)
		if gap < 18.0:
			penalty += (18.0 - gap) * 1.5
	return penalty


func _nearest_team_distance(cart, fighters: Array, team: int) -> float:
	var cart_pos: Vector3 = cart.global_position
	return _point_team_distance(cart_pos, fighters, team)


func _point_team_distance(point: Vector3, fighters: Array, team: int) -> float:
	var best := 100000.0
	for other in fighters:
		if not other.alive or bool(other.get("dummy")) or int(other.team) != team:
			continue
		if other.cart == null or not is_instance_valid(other.cart):
			continue
		var other_pos: Vector3 = other.cart.global_position
		var distance := point.distance_to(other_pos)
		if distance < best:
			best = distance
	return best


func _ghost_round(delta: float, fighter, fighters: Array, hunting: bool) -> void:
	if hunting and not strike_ready:
		attack_wait = maxf(attack_wait - delta, 0.0)
		if attack_wait <= 0.0:
			strike_ready = true
	if hunting:
		_ghost_hunt(delta, fighter, fighters)
	else:
		_ghost_plan(delta, fighter, fighters)


func _ghost_plan(delta: float, fighter, fighters: Array) -> void:
	var cart = fighter.cart
	var cart_pos: Vector3 = cart.global_position
	var threat: float = _nearest_team_distance(cart, fighters, 0)
	retarget_wait = maxf(retarget_wait - delta, 0.0)
	var crowded := false
	if nest_set and cart_pos.distance_to(nest) < 10.0:
		if strategy == 2 and threat < 12.0:
			crowded = true
		elif strategy == 0 and threat < 8.0 and cart_pos.distance_to(nest) < 6.0:
			crowded = true
		elif strategy == 1 and threat < 6.0:
			crowded = true
	# A crowded nest waits out GHOST_RETARGET before it is scored again.
	# Strategy 1 treats a hunter inside 6 m as crowded, including the pocket it holds.
	if not nest_set or (crowded and retarget_wait <= 0.0):
		nest = _ghost_blend_spot(cart, fighters)
		nest_set = true
		retarget_wait = GHOST_RETARGET
	if cart_pos.distance_to(nest) < 3.0 and threat > 10.0:
		cart.drive_throttle = 0.0
		cart.drive_steer = 0.0
		return
	_drive_or_unstick(delta, cart, nest, 0.55)


# Stalk a hunter into a pocket, then hold still and face them. The match
# fires once the nose is on the body and the short hunt delay has elapsed.
func _ghost_hunt(delta: float, fighter, fighters: Array) -> void:
	var cart = fighter.cart
	var cart_pos: Vector3 = cart.global_position
	var target = _nearest_role(cart, fighters, 0, _aggro_range(cart))
	if target == null or target.cart == null:
		_run_leg(delta, cart)
		return
	leg_set = false
	var prey = target.cart
	var prey_pos: Vector3 = prey.global_position
	var prey_forward: Vector3 = prey.call("drive_forward")
	prey_forward.y = 0.0
	if prey_forward.length_squared() < 0.0001:
		prey_forward = Vector3(cos(phase), 0.0, sin(phase))
	prey_forward = prey_forward.normalized()
	var side := Vector3.UP.cross(prey_forward)
	if side.length_squared() < 0.0001:
		side = Vector3.RIGHT
	side = side.normalized()
	var flank := 1.0
	if sin(phase) < 0.0:
		flank = -1.0
	var hold_dist := 20.0
	if strategy == 1:
		hold_dist = 16.0
	elif strategy == 2:
		hold_dist = 24.0
	var pocket := prey_pos - prey_forward * hold_dist + side * 7.0 * flank
	if strategy == 1:
		pocket = prey_pos + prey_forward * hold_dist + side * 5.0 * flank
	var to_ghost := cart_pos - prey_pos
	to_ghost.y = 0.0
	var distance := to_ghost.length()
	var spotted := false
	if distance > 0.5:
		spotted = prey_forward.dot(to_ghost.normalized()) > 0.4 and distance < 26.0
	if spotted:
		var slip := pocket + side * 12.0 * flank
		_drive_or_unstick(delta, cart, slip, 0.82)
		return
	var pocket_gap := Vector2(cart_pos.x - pocket.x, cart_pos.z - pocket.z).length()
	if pocket_gap < 5.0 and distance > 9.0 and distance < 36.0:
		# Lay in the pocket and yaw onto the hunter.
		_drive_or_unstick(delta, cart, prey_pos, 0.0)
		return
	var throttle := 0.8
	if pocket_gap < 12.0:
		throttle = 0.58
	_drive_or_unstick(delta, cart, pocket, throttle)


func _ghost_blend_spot(cart, fighters: Array) -> Vector3:
	var session = _session(cart)
	if strategy == 0:
		return _spot_near_team(cart, fighters, session, 1, 14.0, 22.0)
	if strategy == 1:
		return _spot_in_front(cart, fighters, session)
	return _quiet_scored(cart, fighters, session)


func _spot_near_team(cart, fighters: Array, session, team: int, near_d: float, far_d: float) -> Vector3:
	var cart_pos: Vector3 = cart.global_position
	var anchor := cart_pos
	var found := false
	var best_d := 100000.0
	for other in fighters:
		if not other.alive or bool(other.get("dummy")) or int(other.team) != team:
			continue
		if other.cart == null or not is_instance_valid(other.cart):
			continue
		var pos: Vector3 = other.cart.global_position
		var gap := Vector2(pos.x - cart_pos.x, pos.z - cart_pos.z).length()
		if gap < best_d:
			best_d = gap
			anchor = pos
			found = true
	if not found:
		return _quiet_scored(cart, fighters, session)
	var best := anchor
	var best_score := -100000.0
	for step in 8:
		var angle := phase + float(step) * TAU / 8.0
		var reach := lerpf(near_d, far_d, float(step % 3) / 2.0)
		var spot := anchor + Vector3(cos(angle) * reach, 0.0, sin(angle) * reach)
		var score := _blend_score(spot, session, fighters)
		if score > best_score:
			best_score = score
			best = spot
	return best


func _spot_in_front(cart, fighters: Array, session) -> Vector3:
	var best: Vector3 = cart.global_position
	var best_score := -100000.0
	var any := false
	for other in fighters:
		if not other.alive or bool(other.get("dummy")) or int(other.team) != 0:
			continue
		if other.cart == null or not is_instance_valid(other.cart):
			continue
		any = true
		var pos: Vector3 = other.cart.global_position
		var forward: Vector3 = other.cart.call("drive_forward")
		forward.y = 0.0
		if forward.length_squared() < 0.0001:
			forward = Vector3(cos(phase), 0.0, sin(phase))
		forward = forward.normalized()
		var side := Vector3.UP.cross(forward)
		if side.length_squared() < 0.0001:
			side = Vector3.RIGHT
		side = side.normalized()
		for reach_i in 3:
			var reach := 18.0 + float(reach_i) * 6.0
			var spot := pos + forward * reach + side * sin(phase + float(reach_i)) * 4.0
			var score := _blend_score(spot, session, fighters) + 8.0
			if score > best_score:
				best_score = score
				best = spot
	if not any:
		return _quiet_scored(cart, fighters, session)
	return best


func _quiet_scored(cart, fighters: Array, session) -> Vector3:
	var cart_pos: Vector3 = cart.global_position
	var away := _flee_vector(cart, fighters, 0)
	if away.length_squared() < 0.01:
		away = Vector3(cos(phase), 0.0, sin(phase))
	away = away.normalized()
	var side := Vector3.UP.cross(away)
	if side.length_squared() < 0.0001:
		side = Vector3.RIGHT
	side = side.normalized()
	var best := cart_pos + away * 20.0
	var best_score := -100000.0
	for step in 5:
		var reach := 16.0 + float(step) * 3.0
		var slide := float(step - 2) * 6.0
		var spot := cart_pos + away * reach + side * slide
		var score := _blend_score(spot, session, fighters)
		if score > best_score:
			best_score = score
			best = spot
	return best


func _blend_score(spot: Vector3, session, fighters: Array) -> float:
	var clear := _point_team_distance(spot, fighters, 0)
	var score := minf(clear, 40.0)
	if strategy == 1:
		if clear < 10.0:
			score -= 40.0
		elif clear < 34.0:
			score += 16.0
	elif clear < 14.0:
		score -= 30.0
	if _spot_lava(session, spot):
		score -= 200.0
	return score


func _visible_mark(cart, fighters: Array, team: int, reach: float):
	var best = null
	var best_score := 100000.0
	var cart_pos: Vector3 = cart.global_position
	for other in fighters:
		if not other.alive or bool(other.get("dummy")) or int(other.team) != team:
			continue
		if other.cart == null or not is_instance_valid(other.cart) or other.cart == cart:
			continue
		var other_pos: Vector3 = other.cart.global_position
		var gap := other_pos - cart_pos
		gap.y = 0.0
		var distance := gap.length()
		if distance > reach:
			continue
		if distance > 16.0 and not _has_line(cart, other.cart):
			continue
		var score := distance - float(3 - int(other.hearts)) * 6.0
		score += _pile_penalty(cart, other, fighters, distance)
		if score < best_score:
			best_score = score
			best = other
	return best


func _pile_penalty(cart, mark, fighters: Array, distance: float) -> float:
	var closer := 0
	for mate in fighters:
		if mate.cart == cart or not mate.alive or bool(mate.get("dummy")):
			continue
		if int(mate.team) != role:
			continue
		if mate.cart == null or not is_instance_valid(mate.cart):
			continue
		var mark_pos: Vector3 = mark.cart.global_position
		var mate_pos: Vector3 = mate.cart.global_position
		var mate_gap := mark_pos - mate_pos
		mate_gap.y = 0.0
		if mate_gap.length() + 2.0 < distance:
			closer += 1
	return float(closer) * 18.0


func _has_line(cart, other) -> bool:
	var id: int = int(other.get_instance_id())
	var now := Time.get_ticks_msec()
	if sight_until.has(id) and now < int(sight_until[id]):
		return bool(sight_open.get(id, false))
	var from: Vector3 = cart.global_position + Vector3(0.0, 1.4, 0.0)
	var to: Vector3 = other.global_position + Vector3(0.0, 1.4, 0.0)
	if cart is Node3D:
		var body := cart as Node3D
		from = body.global_position + body.global_basis.y.normalized() * 1.35
	if other is Node3D:
		var prey := other as Node3D
		to = prey.global_position + prey.global_basis.y.normalized() * 1.35
	var open := false
	var world: World3D = cart.get_world_3d()
	if world != null:
		var query := PhysicsRayQueryParameters3D.create(from, to)
		query.collision_mask = 1
		query.exclude = [cart.get_rid()]
		var hit := world.direct_space_state.intersect_ray(query)
		if hit.is_empty():
			open = true
		else:
			var hit_pos: Vector3 = hit.position
			open = hit_pos.distance_to(to) < 2.2
	var hold := 240 + (int(phase * 50.0) % 90)
	sight_until[id] = now + hold
	sight_open[id] = open
	return open


func _lead_point(prey, seconds: float) -> Vector3:
	var body: CharacterBody3D = prey as CharacterBody3D
	var aim: Vector3 = prey.global_position
	if body == null:
		return aim
	aim += Vector3(body.velocity.x, 0.0, body.velocity.z) * seconds
	return aim


func _flee_vector(cart, fighters: Array, team: int) -> Vector3:
	var away := Vector3.ZERO
	for other in fighters:
		if not other.alive or bool(other.get("dummy")) or int(other.team) != team:
			continue
		if other.cart == null or not is_instance_valid(other.cart) or other.cart == cart:
			continue
		var cart_pos: Vector3 = cart.global_position
		var other_pos: Vector3 = other.cart.global_position
		var gap := cart_pos - other_pos
		gap.y = 0.0
		var distance := gap.length()
		if distance < 0.4:
			distance = 0.4
		if distance > 48.0:
			continue
		away += gap.normalized() * (48.0 / distance)
	return away


func _separate(cart, fighters: Array, team: int, radius: float) -> Vector3:
	var push := Vector3.ZERO
	for other in fighters:
		if not other.alive or bool(other.get("dummy")) or int(other.team) != team:
			continue
		if other.cart == null or not is_instance_valid(other.cart) or other.cart == cart:
			continue
		var cart_pos: Vector3 = cart.global_position
		var other_pos: Vector3 = other.cart.global_position
		var gap := cart_pos - other_pos
		gap.y = 0.0
		var distance := gap.length()
		if distance < 0.2 or distance > radius:
			continue
		push += gap.normalized() * (radius - distance)
	return push


func _aggro_range(cart) -> float:
	var session = _session(cart)
	if session != null:
		var script = session.get_script()
		if script is Script:
			var constants: Dictionary = (script as Script).get_script_constant_map()
			if constants.has("LASER_RANGE"):
				return float(constants["LASER_RANGE"]) * 2.0
	return HUNT_AGGRO


func _run_leg(delta: float, cart) -> void:
	if not leg_set or _leg_arrived(cart) or _leg_blocked(cart):
		_pick_leg(cart, Vector3.ZERO)
	if not leg_set:
		cart.drive_throttle = 0.0
		cart.drive_steer = 0.0
		return
	_drive_leg(delta, cart, leg_point, 0.82)


func _hide_leg(delta: float, cart) -> void:
	var arrived := leg_set and _leg_arrived(cart)
	if arrived:
		nest = leg_point
		nest_set = true
		hold_time += delta
		if hold_time < 2.5:
			cart.drive_throttle = 0.0
			cart.drive_steer = 0.0
			return
		hold_time = 0.0
		leg_set = false
	if not leg_set or _leg_blocked(cart):
		_pick_leg(cart, Vector3.ZERO)
		if leg_set:
			nest = leg_point
			nest_set = true
	if not leg_set:
		cart.drive_throttle = 0.0
		cart.drive_steer = 0.0
		return
	_drive_leg(delta, cart, leg_point, 0.8)


func _pick_leg(cart, prefer: Vector3) -> void:
	var dirs := _nose_dirs(cart)
	var reach := _aggro_range(cart)
	var order: Array[int] = [leg_next, (leg_next + 1) % 3, (leg_next + 2) % 3]
	prefer.y = 0.0
	if prefer.length_squared() > 0.01:
		prefer = prefer.normalized()
		var best_i := 0
		var best_dot := -2.0
		for index in 3:
			var facing := dirs[index].dot(prefer)
			if facing > best_dot:
				best_dot = facing
				best_i = index
		order[0] = best_i
		order[1] = (best_i + 1) % 3
		order[2] = (best_i + 2) % 3
	var chosen := -1
	var chosen_len := 0.0
	for index in order:
		var safe := _reach_clear(cart, dirs[index], reach)
		if safe > chosen_len:
			chosen_len = safe
			chosen = index
		if index == order[0] and safe >= 24.0:
			break
	if chosen < 0 or chosen_len < 8.0:
		leg_set = false
		leg_next = (leg_next + 1) % 3
		return
	var step: Vector3 = dirs[chosen]
	var origin: Vector3 = cart.global_position
	leg_point = origin + step * chosen_len
	leg_point.y = origin.y
	leg_set = true
	leg_next = (chosen + 1) % 3


func _nose_dirs(cart) -> Array[Vector3]:
	var forward: Vector3 = cart.call("drive_forward")
	forward.y = 0.0
	if forward.length_squared() < 0.0001:
		forward = Vector3.FORWARD
	else:
		forward = forward.normalized()
	var left := Vector3.UP.cross(forward)
	if left.length_squared() < 0.0001:
		left = Vector3.RIGHT
	left = left.normalized()
	var dirs: Array[Vector3] = [forward, -left, left]
	return dirs


func _leg_arrived(cart) -> bool:
	if not leg_set:
		return true
	var pos: Vector3 = cart.global_position
	return Vector2(pos.x - leg_point.x, pos.z - leg_point.z).length() <= 4.0


func _leg_blocked(cart) -> bool:
	if not leg_set:
		return false
	var pos: Vector3 = cart.global_position
	var aim := leg_point - pos
	aim.y = 0.0
	if aim.length() <= 8.0:
		return false
	return _reach_clear(cart, aim.normalized(), 8.0) < 6.0


func _reach_clear(cart, dir: Vector3, max_reach: float) -> float:
	if dir.length_squared() < 0.0001:
		return 0.0
	dir.y = 0.0
	if dir.length_squared() < 0.0001:
		return 0.0
	dir = dir.normalized()
	var pos: Vector3 = cart.global_position
	var safe := 0.0
	var walked := 8.0
	while walked <= max_reach + 0.1:
		var spot := pos + dir * walked
		if not _step_ok(cart, pos + dir * safe, spot):
			break
		safe = walked
		walked += 8.0
	return safe


func _step_ok(cart, from: Vector3, to: Vector3) -> bool:
	var session = _session(cart)
	if _spot_lava(session, to):
		return false
	if session != null and session.has_method("bot_path_blocked"):
		var allow := role == 1 and strategy == 0
		var reported = session.call("bot_path_blocked", from, to, allow)
		if reported is bool and bool(reported):
			return false
	return not _solid_between(cart, from, to)


func _solid_between(cart, from: Vector3, to: Vector3) -> bool:
	if not cart is Node3D:
		return false
	var body := cart as Node3D
	var world: World3D = body.get_world_3d()
	if world == null:
		return false
	var start := from + Vector3.UP * 0.55
	var end := to + Vector3.UP * 0.55
	var query := PhysicsRayQueryParameters3D.create(start, end)
	query.collision_mask = 1
	query.exclude = [body.get_rid()]
	var hit := world.direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return false
	var collider = hit.get("collider")
	if collider is CharacterBody3D:
		return false
	var normal: Vector3 = hit.normal
	return normal.y < 0.64


# Turn onto the committed path, then drive it in a straight line. A moving
# arc would leave the cleared line and circle.
func _drive_leg(delta: float, cart, target: Vector3, throttle: float) -> void:
	avoid_left = maxf(avoid_left - delta, 0.0)
	if avoid_left > 0.0:
		cart.drive_throttle = -0.85
		cart.drive_steer = 0.9 * avoid_flip
		return
	var signed := _signed_nose(cart, target)
	var align := absf(signed)
	cart.drive_steer = clampf(signed / TURN_FULL, -1.0, 1.0)
	if align > 0.35:
		stuck_time = 0.0
		stuck_pos = cart.global_position
		cart.drive_throttle = 0.0
		return
	if _is_stuck(delta, cart) or _ahead_blocked(cart):
		if absf(avoid_flip) < 0.1:
			avoid_flip = 1.0
		else:
			avoid_flip = -avoid_flip
		avoid_left = 0.9
		stuck_time = 0.0
		stuck_pos = cart.global_position
		leg_set = false
		cart.drive_throttle = -0.85
		cart.drive_steer = 0.9 * avoid_flip
		return
	cart.drive_throttle = throttle


func _drive_or_unstick(delta: float, cart, target: Vector3, throttle: float) -> void:
	avoid_left = maxf(avoid_left - delta, 0.0)
	if avoid_left > 0.0:
		cart.drive_throttle = -0.85
		cart.drive_steer = 0.9 * avoid_flip
		return
	# A hold (throttle near zero) is an ambush. It is not a stuck cart.
	var trying := throttle > 0.2 or throttle < -0.05
	if not trying:
		stuck_time = 0.0
		stuck_pos = cart.global_position
		_drive(cart, target, throttle)
		return
	# Turning onto a side path is not a stuck spin. Reverse only once the
	# nose is on the point and the cart still is not moving.
	if _nose_angle(cart, target) > 0.55:
		stuck_time = 0.0
		stuck_pos = cart.global_position
		_drive(cart, target, throttle)
		return
	if _is_stuck(delta, cart) or _ahead_blocked(cart):
		if absf(avoid_flip) < 0.1:
			avoid_flip = 1.0
		else:
			avoid_flip = -avoid_flip
		avoid_left = 0.9
		stuck_time = 0.0
		stuck_pos = cart.global_position
		leg_set = false
		cart.drive_throttle = -0.85
		cart.drive_steer = 0.9 * avoid_flip
		return
	_drive(cart, target, throttle)


func _is_stuck(delta: float, cart) -> bool:
	var pos: Vector3 = cart.global_position
	if not stuck_ready:
		stuck_ready = true
		stuck_pos = pos
		return false
	var moved := Vector2(pos.x - stuck_pos.x, pos.z - stuck_pos.z).length()
	if moved < 0.65:
		stuck_time += delta
	else:
		stuck_time = 0.0
		stuck_pos = pos
	return stuck_time > 0.5


func _ahead_blocked(cart) -> bool:
	var forward: Vector3 = cart.call("drive_forward")
	forward.y = 0.0
	if forward.length_squared() < 0.0001:
		return false
	return _step_blocked(cart, forward.normalized())


func _step_blocked(cart, dir: Vector3) -> bool:
	if dir.length_squared() < 0.0001:
		return false
	dir.y = 0.0
	if dir.length_squared() < 0.0001:
		return false
	dir = dir.normalized()
	if _wall_ahead(cart, dir):
		return true
	var session = _session(cart)
	if session == null or not session.has_method("bot_path_blocked"):
		return false
	var pos: Vector3 = cart.global_position
	var allow := role == 1 and strategy == 0
	var reported = session.call("bot_path_blocked", pos, pos + dir * 6.0, allow)
	return reported is bool and bool(reported)


func _wall_ahead(cart, forward: Vector3) -> bool:
	if not cart is Node3D:
		return false
	var body := cart as Node3D
	var world: World3D = body.get_world_3d()
	if world == null:
		return false
	var from := body.global_position + Vector3.UP * 0.55
	var to := from + forward * 5.0
	var query := PhysicsRayQueryParameters3D.create(from, to)
	query.collision_mask = 1
	query.exclude = [body.get_rid()]
	var hit := world.direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return false
	var collider = hit.get("collider")
	if collider is CharacterBody3D:
		return false
	var normal: Vector3 = hit.normal
	if normal.y >= 0.64:
		return false
	var hit_pos: Vector3 = hit.position
	return from.distance_to(hit_pos) < 4.6


func _drive(cart, target: Vector3, throttle: float) -> void:
	if throttle > 0.05 or throttle < -0.05:
		target = _open_target(cart, target)
	else:
		target = _safe_target(cart, target)
	var aim: Vector3 = target - cart.global_position
	aim.y = 0.0
	var gap := aim.length()
	if aim.length_squared() < 0.36:
		cart.drive_throttle = 0.0
		cart.drive_steer = 0.0
		return
	var forward: Vector3 = cart.call("drive_forward")
	forward.y = 0.0
	if forward.length_squared() < 0.0001:
		forward = Vector3.FORWARD
	else:
		forward = forward.normalized()
	var angle := forward.signed_angle_to(aim.normalized(), Vector3.UP)
	var align := absf(angle)
	var steer_span := TURN_FULL
	if gap < 8.0:
		steer_span = 1.05
	cart.drive_steer = clampf(angle / steer_span, -1.0, 1.0)
	var speed := _planar_speed(cart)
	# A hard turn yaws in place. Powering through it made them circle.
	# A shallow turn still rolls so a far goal does not become a creep.
	var roll := throttle > 0.05 and gap > 3.0
	if align > 1.05:
		if throttle < -0.05:
			cart.drive_throttle = throttle
		else:
			cart.drive_throttle = 0.0
		return
	if align > 0.5:
		var yaw := 2.0
		var top := 48.0
		if cart is CharacterBody3D:
			var body := cart as CharacterBody3D
			yaw = maxf(body.steer_speed, 0.4)
			top = maxf(body.max_speed, 8.0)
		var cap_speed := maxf(gap, 4.0) * yaw * 0.7
		if speed > cap_speed + 1.5 and gap < 8.0:
			cart.drive_throttle = -0.4
		elif throttle < 0.0:
			cart.drive_throttle = throttle
		else:
			var cap_throttle := clampf(cap_speed / top, 0.0, 1.0)
			var chosen := minf(throttle, cap_throttle)
			if roll:
				chosen = maxf(chosen, minf(throttle, 0.45))
			cart.drive_throttle = chosen
		return
	cart.drive_throttle = throttle


func _planar_speed(cart) -> float:
	if cart is CharacterBody3D:
		var body := cart as CharacterBody3D
		return Vector3(body.velocity.x, 0.0, body.velocity.z).length()
	return 0.0


func _nose_angle(cart, target: Vector3) -> float:
	return absf(_signed_nose(cart, target))


func _signed_nose(cart, target: Vector3) -> float:
	var forward: Vector3 = cart.call("drive_forward")
	forward.y = 0.0
	var cart_pos: Vector3 = cart.global_position
	var aim := target - cart_pos
	aim.y = 0.0
	if forward.length_squared() < 0.0001 or aim.length_squared() < 0.0001:
		return 0.0
	return forward.normalized().signed_angle_to(aim.normalized(), Vector3.UP)


func _open_target(cart, target: Vector3) -> Vector3:
	target = _safe_target(cart, target)
	var pos: Vector3 = cart.global_position
	var aim := target - pos
	aim.y = 0.0
	if aim.length_squared() < 1.0:
		return target
	var dir := aim.normalized()
	if not _step_blocked(cart, dir):
		return target
	var side := Vector3.UP.cross(dir)
	if side.length_squared() < 0.0001:
		side = Vector3.RIGHT
	side = side.normalized()
	var flip := avoid_flip
	if absf(flip) < 0.1:
		flip = 1.0
	var slide := pos + side * 12.0 * flip
	var slide_dir := slide - pos
	slide_dir.y = 0.0
	if slide_dir.length_squared() > 0.01 and _step_blocked(cart, slide_dir.normalized()):
		slide = pos - side * 12.0 * flip
	return slide


func _safe_target(cart, target: Vector3) -> Vector3:
	var session = _session(cart)
	if session == null or not session.has_method("_nest_is_lava"):
		return target
	var cart_pos: Vector3 = cart.global_position
	if not _path_lava(session, cart_pos, target):
		return target
	var flat: Vector3 = target - cart_pos
	flat.y = 0.0
	if flat.length_squared() < 0.01:
		flat = Vector3(cos(phase), 0.0, sin(phase))
	var side := Vector3.UP.cross(flat.normalized())
	if side.length_squared() < 0.0001:
		side = Vector3.RIGHT
	side = side.normalized()
	if avoid_left <= 0.0:
		avoid_flip = 1.0
		if sin(phase) < 0.0:
			avoid_flip = -1.0
		avoid_left = 1.7
	var slide := cart_pos + side * 14.0 * avoid_flip
	if _spot_lava(session, slide):
		slide = cart_pos - side * 14.0 * avoid_flip
	if _spot_lava(session, slide):
		return cart_pos
	return slide


func _path_lava(session, cart_pos: Vector3, target: Vector3) -> bool:
	if _spot_lava(session, target):
		return true
	var aim: Vector3 = target - cart_pos
	aim.y = 0.0
	if aim.length_squared() < 1.0:
		return false
	var dir := aim.normalized()
	var reach := minf(aim.length(), 14.0)
	if _spot_lava(session, cart_pos + dir * minf(7.0, reach)):
		return true
	if reach > 7.0 and _spot_lava(session, cart_pos + dir * reach):
		return true
	return false


func _spot_lava(session, spot: Vector3) -> bool:
	if session == null:
		return false
	if session.has_method("bot_spot_lava"):
		return bool(session.call("bot_spot_lava", spot))
	if session.has_method("_nest_is_lava"):
		return bool(session.call("_nest_is_lava", spot))
	return false


func _session(cart):
	if cart == null:
		return null
	var tree = cart.get_tree()
	if tree == null:
		return null
	return tree.root.get_node_or_null("Match")

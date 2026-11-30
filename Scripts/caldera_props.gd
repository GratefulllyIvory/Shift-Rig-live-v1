extends Node

# Caldera scenery for one round. Shapes are the same box, sphere, and triangle
# a player can warp: corners, face lifts, radii, and tetra corners are written
# once, which is the pose those handles would land on.
# Falling rocks are stepped here. Terrain collision only exists near the local
# cart, so a physics body would miss the ground everywhere else.
# The cart accelerates at 29.4. Speed over a drop grows with the square root
# of gravity, so a quarter of the cart's fall speed is this gravity.

const SEED := 17011
const STEP := 14.0
const PLAN_SECONDS := 120.0
const PLAYER_FALL := 29.4
const FALL_GRAVITY := PLAYER_FALL / 16.0
const FALL_SPEED := -24.0
const FALL_HOME := 16.0
const FALL_FORCE := 18.5
const FALL_RELEASE_END := 104.0
const FALL_HOPS := 2
const FACE_SETTLE := 0.90
const SLOPE_MAX := 0.7813
const SLOPE_OPEN := 0.3249
const CHICKENS := 9
const UNIT := 0.66
const TOP_ROCKS := 200
const CAVE_ROCKS := 100
const SHRUBS := 10
const SKY_COUNT := 100
const CHICKEN_PIECES := 18
const PHASE_INTRO := 1
const PHASE_PLAN := 2

const STAGE_SCAN := 0
const STAGE_BUILD := 1

var _match: Node = null
var _scene: Node = null
var _rng := RandomNumberGenerator.new()
var _salt := 1
var _stage := STAGE_SCAN
var _idle := false
var _phase := 0
var _plan_elapsed := 0.0
var _sea := 1.0

var _top_terrain: Node = null
var _low_terrain: Node = null
var _top_data = null
var _low_data = null

var _reg_data: Array = []
var _reg_lower := PackedByteArray()
var _reg_ox := PackedFloat32Array()
var _reg_oz := PackedFloat32Array()
var _reg_span := PackedFloat32Array()
var _reg_x := PackedFloat32Array()
var _reg_i := 0
var _scan_wait := 0
var _span_log: Array[float] = []

var _grid: Dictionary = {}
var _cells: Array[Cell] = []
var _top_cells: Array[Cell] = []
var _cave_cells: Array[Cell] = []

var _spawns := PackedVector3Array()
var _chicken_xz := PackedVector3Array()
var _chicken_yaw := PackedFloat32Array()
var _chicken_salt := PackedInt32Array()
var _chicken_i := 0
var _chicken_piece := 0
var _chicken_anchor: Node3D = null

var _rocks: Array[Job] = []
var _shrubs: Array[Job] = []
var _sky_jobs: Array[Job] = []
var _release_at := PackedFloat32Array()
var _sky_next := 0
var _fallers: Array[Faller] = []
var _shrub_i := 0
var _shrub_piece := 0
var _shrub_anchor: Node3D = null

var _rocks_done := false
var _shrubs_done := false
var _static_done := false
var _printed := false

var _n_chicken := 0
var _n_top := 0
var _n_cave := 0
var _n_shrub := 0
var _probe_span := 1.0
var _baking := false
var _rock_root: Node = null
var _tier_counts: Array[int] = [0, 0, 0, 0, 0]
var _static_tiers: Array[int] = [0, 0, 0, 0, 0]

var _light: Array[Image] = []
var _dark: Array[Image] = []
var _green: Array[Image] = []
var _cream: Image
var _orange: Image
var _red: Image
var _ink: Image


class Cell:
	var key := Vector2i.ZERO
	var x := 0.0
	var z := 0.0
	var top_h := NAN
	var low_h := NAN
	var top_hole := false
	var low_paint := false
	var low_hole := false
	var slope_top := 0.0
	var slope_low := 0.0
	var top_ok := false
	var low_walk := false
	var low_ok := false
	var top_wall := false
	var top_corner := false
	var top_open := false
	var low_wall := false
	var low_corner := false
	var low_open := false


class Job:
	var lower := false
	var shape := 0
	var span := 1.0
	var pos := Vector3.ZERO
	var yaw := 0.0
	var tilt := 0.0
	var roll := 0.0
	var tex := 0
	var salt := 0
	var stack := -1
	var radius := 0.5
	var shrub_n := 4
	var anchor: Node3D = null


class Faller:
	var anchor: Node3D = null
	var home := Vector3.ZERO
	var vel := Vector3.ZERO
	var radius := 1.0
	var ignore := 0.0
	var age := 0.0
	var settled := false
	var hops := 0
	var spin_axis := Vector3.UP
	var spin_rate := 1.0


func mount(session: Node, scene: Node) -> void:
	_match = session
	_scene = scene
	_rng.seed = SEED
	_make_textures()
	_gather_spawns(scene)
	_read_sea()


func tick(delta: float, phase: int, time_left: float) -> void:
	if _idle or not is_inside_tree():
		return
	var step := delta
	if step > 0.1:
		step = 0.1
	_phase = phase
	if phase == PHASE_PLAN:
		_plan_elapsed = PLAN_SECONDS - time_left
		if _plan_elapsed < 0.0:
			_plan_elapsed = 0.0
	if _stage == STAGE_SCAN:
		_scan_budget()
	elif _stage == STAGE_BUILD:
		_build_budget()
	if _stage == STAGE_BUILD or _static_done:
		_tick_sky(step)
	if _static_done and _sky_quiet():
		_idle = true


func _scan_budget() -> void:
	if _reg_data.is_empty():
		_scan_wait += 1
		if not _regions_ready():
			return
		_queue_regions()
		if _reg_data.is_empty():
			_classify()
			_plan()
			_stage = STAGE_BUILD
			return
	var start := Time.get_ticks_usec()
	while _reg_i < _reg_data.size() and Time.get_ticks_usec() - start < 8000:
		_scan_rows()
	if _reg_i >= _reg_data.size():
		_classify()
		_plan()
		_stage = STAGE_BUILD


func _scan_rows() -> void:
	if _reg_i < 0 or _reg_i >= _reg_data.size():
		return
	var data = _reg_data[_reg_i]
	var lower := int(_reg_lower[_reg_i]) != 0
	var ox := float(_reg_ox[_reg_i])
	var oz := float(_reg_oz[_reg_i])
	var span := float(_reg_span[_reg_i])
	var x := float(_reg_x[_reg_i])
	var rows := 0
	while x <= span and rows < 2:
		var z := 0.0
		while z <= span:
			_sample(data, lower, ox + x, oz + z)
			z += STEP
		x += STEP
		rows += 1
	if x > span:
		_reg_i += 1
	else:
		_reg_x[_reg_i] = x


func _sample(data, lower: bool, wx: float, wz: float) -> void:
	if data == null:
		return
	var probe := Vector3(wx, 0.0, wz)
	if not bool(data.has_regionp(probe)):
		return
	var key := Vector2i(int(floor(wx / STEP)), int(floor(wz / STEP)))
	var cell := _cell_at(key)
	if cell == null:
		cell = Cell.new()
		cell.key = key
		cell.x = wx
		cell.z = wz
		_grid[key] = cell
		_cells.append(cell)
	if lower:
		cell.low_h = float(data.get_height(probe))
		var bits := int(data.get_control(probe)) & 0xFFFFFFFF
		cell.low_hole = (bits & 4) != 0
		cell.low_paint = ((bits >> 27) & 31) == 31
	else:
		cell.top_h = float(data.get_height(probe))
		cell.top_hole = bool(data.get_control_hole(probe))


func _classify() -> void:
	var n4: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	for cell in _cells:
		_slope_cell(cell, n4, false)
		_slope_cell(cell, n4, true)
		cell.top_ok = is_finite(cell.top_h) and not cell.top_hole and cell.top_h > _sea + 1.2 and cell.slope_top <= SLOPE_MAX
		cell.low_walk = is_finite(cell.low_h) and not cell.low_hole and not cell.low_paint and not _bowl_lava(cell, n4) and cell.slope_low <= SLOPE_MAX
		cell.top_wall = cell.top_ok and _drops(cell, n4, false)
	_flood_caves(n4)
	var top_heights: Array[float] = []
	var cave_heights: Array[float] = []
	var min_x := 100000.0
	var max_x := -100000.0
	var min_z := 100000.0
	var max_z := -100000.0
	var cmin_x := 100000.0
	var cmax_x := -100000.0
	var cmin_z := 100000.0
	var cmax_z := -100000.0
	for cell in _cells:
		if cell.top_ok:
			_top_cells.append(cell)
			top_heights.append(cell.top_h)
			if cell.x < min_x:
				min_x = cell.x
			if cell.x > max_x:
				max_x = cell.x
			if cell.z < min_z:
				min_z = cell.z
			if cell.z > max_z:
				max_z = cell.z
		if cell.low_ok:
			_cave_cells.append(cell)
			cave_heights.append(cell.low_h)
			if cell.x < cmin_x:
				cmin_x = cell.x
			if cell.x > cmax_x:
				cmax_x = cell.x
			if cell.z < cmin_z:
				cmin_z = cell.z
			if cell.z > cmax_z:
				cmax_z = cell.z
	_mark_zones(min_x, max_x, min_z, max_z, false)
	_mark_zones(cmin_x, cmax_x, cmin_z, cmax_z, true)
	_mark_peaks(top_heights)


func _slope_cell(cell: Cell, n4: Array[Vector2i], lower: bool) -> void:
	var here := cell.low_h if lower else cell.top_h
	if not is_finite(here):
		return
	var rise := 0.0
	var seen := 0
	for off in n4:
		var other := _cell_at(cell.key + off)
		if other == null:
			continue
		var sample := other.low_h if lower else other.top_h
		if not is_finite(sample):
			continue
		var slope := absf(sample - here) / STEP
		if slope > rise:
			rise = slope
		seen += 1
	if seen < 2:
		rise = SLOPE_MAX + 1.0
	if lower:
		cell.slope_low = rise
	else:
		cell.slope_top = rise


func _drops(cell: Cell, n4: Array[Vector2i], lower: bool) -> bool:
	var here := cell.low_h if lower else cell.top_h
	for off in n4:
		var other := _cell_at(cell.key + off)
		if other == null:
			return true
		if lower:
			if not other.low_ok and not other.low_walk:
				return true
			if is_finite(other.low_h) and here - other.low_h > 6.0:
				return true
		else:
			if other.top_hole or not is_finite(other.top_h):
				return true
			if here - other.top_h > 6.0:
				return true
	return false


func _bowl_lava(cell: Cell, n4: Array[Vector2i]) -> bool:
	if not is_finite(cell.low_h) or cell.low_h >= _sea + 0.35:
		return false
	for off in n4:
		var other := _cell_at(cell.key + off)
		if other == null or not is_finite(other.low_h):
			continue
		if other.low_paint or other.low_hole:
			continue
		if other.low_h > _sea + 4.0:
			return true
	return false


func _flood_caves(n4: Array[Vector2i]) -> void:
	var queue: Array[Vector2i] = []
	for cell in _cells:
		if not cell.low_walk or not _clears(cell):
			continue
		if cell.top_hole or _beside_hole(cell, n4):
			cell.low_ok = true
			queue.append(cell.key)
	while not queue.is_empty():
		var key: Vector2i = queue.pop_back()
		for off in n4:
			var other := _cell_at(key + off)
			if other == null or other.low_ok:
				continue
			if not other.low_walk or not _clears(other):
				continue
			other.low_ok = true
			queue.append(other.key)


func _beside_hole(cell: Cell, n4: Array[Vector2i]) -> bool:
	for off in n4:
		var other := _cell_at(cell.key + off)
		if other != null and other.top_hole:
			return true
	return false


func _clears(cell: Cell) -> bool:
	if not is_finite(cell.low_h):
		return false
	if cell.top_hole or not is_finite(cell.top_h):
		return true
	return cell.top_h - cell.low_h >= 4.5


func _mark_zones(min_x: float, max_x: float, min_z: float, max_z: float, lower: bool) -> void:
	var span_x := max_x - min_x
	var span_z := max_z - min_z
	if span_x < 1.0:
		span_x = 1.0
	if span_z < 1.0:
		span_z = 1.0
	var mx := span_x * 0.2
	var mz := span_z * 0.2
	for cell in _cells:
		var ok := cell.low_ok if lower else cell.top_ok
		if not ok:
			continue
		var near_x := cell.x - min_x <= mx or max_x - cell.x <= mx
		var near_z := cell.z - min_z <= mz or max_z - cell.z <= mz
		var corner := near_x and near_z
		var wall := cell.low_wall if lower else cell.top_wall
		if not wall:
			wall = _drops(cell, [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)], lower)
			if lower:
				cell.low_wall = wall
			else:
				cell.top_wall = wall
		var slope := cell.slope_low if lower else cell.slope_top
		var open := not wall and slope <= SLOPE_OPEN
		if lower:
			cell.low_corner = corner
			cell.low_open = open
		else:
			cell.top_corner = corner
			cell.top_open = open


func _mark_peaks(heights: Array[float]) -> void:
	if heights.is_empty():
		return
	heights.sort()
	var n8: Array[Vector2i] = [
		Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
		Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1),
	]
	for cell in _top_cells:
		if cell.top_h > _percentile(heights, 0.65):
			continue
		if _stands_above(cell, n8, 0.8):
			cell.set_meta("peak", true)


func _stands_above(cell: Cell, n8: Array[Vector2i], margin: float) -> bool:
	var seen := 0
	for off in n8:
		var other := _cell_at(cell.key + off)
		if other == null or not is_finite(other.top_h) or not other.top_ok:
			continue
		seen += 1
		if cell.top_h < other.top_h + margin:
			return false
	return seen >= 3


func _percentile(heights: Array[float], t: float) -> float:
	if heights.is_empty():
		return 0.0
	var index := int(round(float(heights.size() - 1) * t))
	if index < 0:
		index = 0
	if index >= heights.size():
		index = heights.size() - 1
	return heights[index]


func _plan() -> void:
	_plan_chickens()
	if _baked_rocks():
		_rocks_done = true
		_note_baked_counts()
	else:
		_plan_rocks(_arena_cells(_plateau_cells(_top_cells)), false, TOP_ROCKS)
		_plan_rocks(_cave_cells, true, CAVE_ROCKS)
	_static_tiers = _copy_counts(_tier_counts)
	_plan_shrubs()
	_plan_sky()


func _adopt_saved_chickens() -> bool:
	if _scene == null:
		return false
	var host := _scene.get_node_or_null("Chickens")
	if host == null:
		return false
	var count := 0
	for child in host.get_children():
		if not str(child.name).begins_with("Chicken"):
			continue
		count += 1
		if child is Node3D:
			(child as Node3D).add_to_group("chicken_statue")
	if count <= 0:
		return false
	_n_chicken = count
	return true


func _plan_chickens() -> void:
	if _adopt_saved_chickens():
		return
	if _spawns.is_empty():
		_plan_chickens_spread()
		return
	var origin := Vector3.ZERO
	for spot in _spawns:
		origin += spot
	origin /= float(_spawns.size())
	var radius := 26.0
	for index in CHICKENS:
		var angle := -PI * 0.5 + float(index) * TAU / float(CHICKENS)
		var pos := _chicken_spot(origin, angle, radius)
		_chicken_xz.append(pos)
		_chicken_yaw.append(angle)
		_chicken_salt.append(_next_salt())


func _chicken_spot(origin: Vector3, angle: float, radius: float) -> Vector3:
	var reaches: Array[float] = [radius, radius - 8.0, radius + 12.0, radius - 16.0]
	for reach in reaches:
		for spin in 5:
			var turned := angle + float(spin - 2) * 0.16
			var x := origin.x + cos(turned) * reach
			var z := origin.z + sin(turned) * reach
			var probed := _probe(x, z, false, 1.4)
			if is_finite(probed.y):
				return probed
	return Vector3(origin.x + cos(angle) * radius, origin.y, origin.z + sin(angle) * radius)


func _plan_chickens_spread() -> void:
	var pool := _collect(_top_cells, false, 1)
	if pool.size() < CHICKENS:
		pool = _top_cells
	var sep := 34.0
	while _chicken_xz.size() < CHICKENS and sep >= 14.0:
		var before := _chicken_xz.size()
		var tries := 0
		while _chicken_xz.size() < CHICKENS and tries < 240:
			tries += 1
			if pool.is_empty():
				break
			var cell: Cell = pool[_rng.randi_range(0, pool.size() - 1)]
			var pos := Vector3(cell.x, cell.top_h, cell.z)
			if not _away(pos, _chicken_xz, sep):
				continue
			if not _away(pos, _spawns, 8.0):
				continue
			_chicken_xz.append(pos)
			_chicken_yaw.append(_rng.randf() * TAU)
			_chicken_salt.append(_next_salt())
		if _chicken_xz.size() == before:
			sep *= 0.82


func _plan_rocks(cells: Array[Cell], lower: bool, target: int) -> void:
	if cells.is_empty() or target <= 0:
		return
	var cluster_goal := int(float(target) * 0.64)
	if cluster_goal < 3:
		cluster_goal = mini_int(target, 3)
	var want := int(float(cluster_goal) / 5.0)
	if want < 1:
		want = 1
	var centers := _pick_centers(cells, lower, want)
	var clustered := 0
	for center in centers:
		if clustered >= cluster_goal:
			break
		var room := cluster_goal - clustered
		if room < 3:
			break
		var cap := 7
		if room < cap:
			cap = room
		var count := _rng.randi_range(3, cap)
		var origin := Vector3(center.x, _cell_y(center, lower), center.z)
		var members := _scatter_cluster(origin, count, lower)
		if members.is_empty():
			continue
		var tex := 0
		if lower:
			tex = _rng.randi_range(0, 1)
		else:
			tex = _rng.randi_range(0, 2)
		var first := _rocks.size()
		for index in members.size():
			if index < _span_log.size():
				_probe_span = _span_log[index]
			else:
				_probe_span = 1.4
			_add_rock_job(members[index], lower, tex, false)
		var added := _rocks.size() - first
		if added >= 4 and _rng.randf() < 0.45:
			_stack_pair(first, added)
		clustered += added
	var taken := _rock_points(lower)
	var tries := 0
	while _count_rocks(lower) < target and tries < 1600:
		tries += 1
		var spot := _between_centers(centers, cells, lower, taken)
		if not is_finite(spot.y):
			continue
		if not _away(spot, _chicken_xz, maxf(6.0, _probe_span * 0.55)) or not _away(spot, _spawns, maxf(8.0, _probe_span * 0.75)):
			continue
		var sep := maxf(8.0, _probe_span * 1.2)
		if not _away(spot, taken, sep):
			continue
		var tex2 := 0
		if lower:
			tex2 = _rng.randi_range(0, 1)
		else:
			tex2 = _rng.randi_range(0, 2)
		_add_rock_job(spot, lower, tex2, true)
		taken.append(spot)


func _pick_centers(cells: Array[Cell], lower: bool, want: int) -> Array[Cell]:
	var corners := _collect(cells, lower, 0)
	var opens := _collect(cells, lower, 1)
	var walls := _collect(cells, lower, 2)
	var chosen: Array[Cell] = []
	var sep := 46.0
	var rounds := 0
	while chosen.size() < want and sep >= 18.0 and rounds < 36:
		rounds += 1
		var before := chosen.size()
		var tries := 0
		while chosen.size() < want and tries < 220:
			tries += 1
			var roll := _rng.randf()
			var pool: Array[Cell] = walls
			if roll < 0.40:
				pool = corners
			elif roll < 0.75:
				pool = opens
			if pool.is_empty():
				pool = cells
			if pool.is_empty():
				break
			var cell: Cell = pool[_rng.randi_range(0, pool.size() - 1)]
			if _near_cells(cell, chosen, sep):
				continue
			var pos := Vector3(cell.x, 0.0, cell.z)
			if not _away(pos, _chicken_xz, 8.0) or not _away(pos, _spawns, 8.0):
				continue
			chosen.append(cell)
		if chosen.size() == before:
			sep *= 0.82
	return chosen


func _scatter_cluster(origin: Vector3, count: int, lower: bool) -> Array[Vector3]:
	var placed: Array[Vector3] = []
	var spans: Array[float] = []
	_span_log.clear()
	var guard := 0
	var base := 1.4
	var tier := 1
	while placed.size() < count and guard < 80:
		guard += 1
		base = _rng.randf_range(0.7, 3.4)
		tier = _roll_tier()
		var span := base * float(tier)
		var x := origin.x
		var z := origin.z
		if not placed.is_empty():
			var angle := _rng.randf() * TAU
			var reach := span
			if not spans.is_empty():
				reach = maxf(span, spans[spans.size() - 1])
			var dist := reach * _rng.randf_range(0.72, 1.15)
			x += cos(angle) * dist
			z += sin(angle) * dist
		var probed := _probe_tiered(x, z, lower, base, tier)
		if not is_finite(probed.y):
			continue
		if not _away(probed, _chicken_xz, maxf(6.0, _probe_span * 0.55)) or not _away(probed, _spawns, maxf(8.0, _probe_span * 0.75)):
			continue
		if not _cluster_clear(probed, placed, spans, _probe_span):
			continue
		_span_log.append(_probe_span)
		spans.append(_probe_span)
		placed.append(probed)
	if placed.is_empty() and is_finite(origin.y):
		base = _rng.randf_range(1.0, 2.4)
		tier = _roll_tier()
		var fallback := _probe_tiered(origin.x, origin.z, lower, base, tier)
		if is_finite(fallback.y):
			_span_log.append(_probe_span)
			placed.append(fallback)
		elif not lower:
			_probe_span = base * float(tier)
			if tier >= 0 and tier < _tier_counts.size():
				_tier_counts[tier] = _tier_counts[tier] + 1
			_span_log.append(_probe_span)
			placed.append(origin)
	return placed


func _add_rock_job(pos: Vector3, lower: bool, tex: int, single: bool) -> void:
	var job := Job.new()
	job.lower = lower
	job.pos = pos
	job.tex = tex
	job.shape = _roll_shape()
	job.salt = _next_salt()
	job.yaw = _rng.randf() * TAU
	job.tilt = 0.0 if not single and _rng.randf() < 0.15 else _rng.randf_range(-0.2, 0.2)
	job.roll = _rng.randf_range(-0.2, 0.2)
	if absf(job.tilt) < 0.02 and absf(job.roll) < 0.02:
		job.tilt = _rng.randf_range(-0.16, 0.16)
	var span := _probe_span
	if span < 0.65:
		span = _rng.randf_range(0.9, 2.4) * float(_roll_tier())
	job.span = span
	job.radius = span * 0.5
	job.stack = -1
	_rocks.append(job)


func _stack_pair(first: int, count: int) -> void:
	var base_i := first
	var top_i := first
	var best := -1.0
	var small := 100000.0
	for index in count:
		var job: Job = _rocks[first + index]
		if job.span > best:
			best = job.span
			base_i = first + index
		if job.span < small and first + index != base_i:
			small = job.span
			top_i = first + index
	if top_i == base_i:
		return
	var base: Job = _rocks[base_i]
	var upper: Job = _rocks[top_i]
	base.tilt = 0.0
	base.roll = 0.0
	upper.stack = base_i
	upper.tilt = 0.0
	upper.roll = 0.0
	var limit := base.span * 0.82
	if upper.span > limit:
		upper.span = limit
	if upper.span < 0.45:
		upper.span = maxf(base.span * 0.5, 0.45)
	upper.radius = upper.span * 0.5
	upper.tex = base.tex


func _between_centers(centers: Array[Cell], cells: Array[Cell], lower: bool, taken: PackedVector3Array) -> Vector3:
	var bad := Vector3(0.0, NAN, 0.0)
	var base := _rng.randf_range(0.8, 2.6)
	var tier := _roll_tier()
	if centers.size() >= 2:
		var a: Cell = centers[_rng.randi_range(0, centers.size() - 1)]
		var b: Cell = centers[_rng.randi_range(0, centers.size() - 1)]
		var t := _rng.randf_range(0.25, 0.75)
		var x := lerpf(a.x, b.x, t) + _rng.randf_range(-8.0, 8.0)
		var z := lerpf(a.z, b.z, t) + _rng.randf_range(-8.0, 8.0)
		var probed := _probe_tiered(x, z, lower, base, tier)
		if is_finite(probed.y):
			return probed
	if cells.is_empty():
		return bad
	var cell: Cell = cells[_rng.randi_range(0, cells.size() - 1)]
	var need := maxf(8.0, base * float(tier) * 1.2)
	if not _away(Vector3(cell.x, 0.0, cell.z), taken, need):
		return bad
	var spot := _probe_tiered(cell.x, cell.z, lower, base, tier)
	if is_finite(spot.y):
		return spot
	return bad


func _plan_shrubs() -> void:
	var peaks := _peak_list(0.8, 0.65)
	if peaks.size() < SHRUBS:
		peaks = _peak_list(0.35, 0.8)
	if peaks.size() < SHRUBS:
		peaks = _peak_list(0.12, 0.85)
	if peaks.size() < SHRUBS:
		peaks = _mid_ground()
	var chosen: Array[Cell] = []
	var sep := 22.0
	var rounds := 0
	while chosen.size() < SHRUBS and sep >= 8.0 and rounds < 16:
		rounds += 1
		var before := chosen.size()
		var tries := 0
		var pool: Array[Cell] = peaks
		if pool.is_empty():
			pool = _top_cells
		while chosen.size() < SHRUBS and tries < 160:
			tries += 1
			if pool.is_empty():
				break
			var cell: Cell = pool[_rng.randi_range(0, pool.size() - 1)]
			if _near_cells(cell, chosen, sep):
				continue
			var pos := Vector3(cell.x, cell.top_h, cell.z)
			if not _away(pos, _chicken_xz, 5.0) or not _away(pos, _spawns, 8.0):
				continue
			chosen.append(cell)
		if chosen.size() == before:
			sep *= 0.8
	for cell in chosen:
		var job := Job.new()
		job.pos = Vector3(cell.x, cell.top_h, cell.z)
		job.salt = _next_salt()
		job.shrub_n = _rng.randi_range(3, 6)
		job.tex = _rng.randi_range(0, 1)
		job.yaw = _rng.randf() * TAU
		_shrubs.append(job)


func _peak_list(margin: float, pct: float) -> Array[Cell]:
	var found: Array[Cell] = []
	if _top_cells.is_empty():
		return found
	var heights: Array[float] = []
	for cell in _top_cells:
		heights.append(cell.top_h)
	heights.sort()
	var cap := _percentile(heights, pct)
	var n8: Array[Vector2i] = [
		Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
		Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1),
	]
	for cell in _top_cells:
		if cell.top_h > cap:
			continue
		if _stands_above(cell, n8, margin):
			found.append(cell)
	return found


func _mid_ground() -> Array[Cell]:
	var found: Array[Cell] = []
	if _top_cells.is_empty():
		return found
	var heights: Array[float] = []
	for cell in _top_cells:
		heights.append(cell.top_h)
	heights.sort()
	var low := _percentile(heights, 0.35)
	var high := _percentile(heights, 0.7)
	for cell in _top_cells:
		if cell.top_open and cell.top_h >= low and cell.top_h <= high:
			found.append(cell)
	if found.is_empty():
		return _top_cells
	return found


func _plan_sky() -> void:
	var cells := _plateau_cells(_top_cells)
	if cells.is_empty():
		return
	var chosen: Array[Cell] = []
	var sep := 16.0
	var rounds := 0
	while chosen.size() < SKY_COUNT and sep >= 6.0 and rounds < 24:
		rounds += 1
		var before := chosen.size()
		var tries := 0
		while chosen.size() < SKY_COUNT and tries < 500:
			tries += 1
			var cell: Cell = cells[_rng.randi_range(0, cells.size() - 1)]
			if _near_cells(cell, chosen, sep):
				continue
			var pos := Vector3(cell.x, 0.0, cell.z)
			if not _away(pos, _spawns, 14.0) or not _away(pos, _chicken_xz, 8.0):
				continue
			chosen.append(cell)
		if chosen.size() == before:
			sep *= 0.82
	for cell in chosen:
		var job := Job.new()
		job.pos = Vector3(cell.x, cell.top_h, cell.z)
		job.span = _rng.randf_range(1.8, 4.2) * float(_roll_tier())
		job.radius = job.span * 0.5
		job.shape = _roll_shape()
		job.tex = _rng.randi_range(0, 2)
		job.yaw = _rng.randf() * TAU
		job.salt = _next_salt()
		job.lower = false
		_sky_jobs.append(job)
	_build_schedule(1.5, FALL_RELEASE_END)


func _build_schedule(start: float, finish: float) -> void:
	if _sky_jobs.is_empty():
		return
	var local := RandomNumberGenerator.new()
	local.seed = SEED + 501
	var raw := PackedFloat32Array()
	var cursor := 0.0
	while raw.size() < _sky_jobs.size():
		var burst := local.randi_range(4, 14)
		var window := local.randf_range(1.2, 3.5)
		for step in burst:
			if raw.size() >= _sky_jobs.size():
				break
			raw.append(cursor + window * float(step) / float(maxi(burst, 1)))
		var gap := local.randf_range(3.5, 11.0)
		if local.randf() < 0.28:
			gap = local.randf_range(0.6, 2.2)
		if raw.is_empty():
			break
		cursor = raw[raw.size() - 1] + gap
	if raw.is_empty():
		return
	var raw_start := raw[0]
	var raw_span := maxf(raw[raw.size() - 1] - raw_start, 0.001)
	var dest := maxf(finish - start, 1.0)
	_release_at = PackedFloat32Array()
	_release_at.resize(raw.size())
	for index in raw.size():
		_release_at[index] = start + (raw[index] - raw_start) / raw_span * dest


func _build_budget() -> void:
	if _chicken_i < _chicken_xz.size():
		_build_chicken_step()
		return
	if not _rocks_done:
		_build_rock_step()
		return
	if not _shrubs_done:
		_build_shrub_step()
		return
	_finish_static()


func _build_chicken_step() -> void:
	if _chicken_i >= _chicken_xz.size():
		return
	if _chicken_anchor == null:
		var pos := _chicken_xz[_chicken_i]
		_chicken_anchor = Node3D.new()
		_chicken_anchor.name = "Chicken%d" % (_chicken_i + 1)
		add_child(_chicken_anchor)
		_chicken_anchor.add_to_group("chicken_statue")
		_chicken_anchor.global_position = pos
		var angle := _chicken_yaw[_chicken_i]
		var outward := Vector3(cos(angle), 0.0, sin(angle))
		if outward.length_squared() < 0.01:
			outward = Vector3(0.0, 0.0, 1.0)
		# Local +Z is the beak. look_at aims -Z, so the target sits behind the nose.
		_chicken_anchor.look_at(pos - outward, Vector3.UP)
		_chicken_anchor.scale = Vector3.ONE
	while _chicken_piece < CHICKEN_PIECES:
		_add_chicken_piece(_chicken_anchor, _chicken_piece)
		_chicken_piece += 1
	_seat_on(_chicken_anchor, _chicken_xz[_chicken_i].y + 0.02)
	if _chicken_piece >= CHICKEN_PIECES:
		_n_chicken += 1
		_chicken_i += 1
		_chicken_piece = 0
		_chicken_anchor = null


func _build_rock_step() -> void:
	var made := 0
	var guard := 0
	while made < 2 and guard < 8:
		guard += 1
		var index := _next_open_rock()
		if index < 0:
			_force_remaining_rocks()
			if _next_open_rock() < 0:
				_rocks_done = true
				return
			index = _next_open_rock()
			if index < 0:
				_rocks_done = true
				return
		_build_rock(_rocks[index])
		made += 1


func _next_open_rock() -> int:
	for index in _rocks.size():
		var job: Job = _rocks[index]
		if job.anchor != null:
			continue
		if job.stack >= 0 and job.stack < _rocks.size():
			var base: Job = _rocks[job.stack]
			if base.anchor == null:
				continue
		return index
	return -1


func _force_remaining_rocks() -> void:
	for job in _rocks:
		if job.anchor == null and job.stack >= 0:
			var base_ok := job.stack < _rocks.size() and _rocks[job.stack].anchor != null
			if not base_ok:
				job.stack = -1


func _build_rock(job: Job) -> void:
	var anchor := Node3D.new()
	var label := "CaveRock" if job.lower else "Boulder"
	anchor.name = "%s%d" % [label, _n_top + _n_cave + 1]
	var parent: Node = self
	if _rock_root != null:
		parent = _rock_root
	parent.add_child(anchor)
	anchor.global_position = job.pos
	anchor.basis = Basis(Vector3.UP, job.yaw) * Basis(Vector3.RIGHT, job.tilt) * Basis(Vector3.FORWARD, job.roll)
	var image := _rock_tex(job.lower, job.tex)
	var shape := _make_shape(job.shape, job.span, _rng_from(job.salt), 0.86)
	_add_shape(anchor, shape, Vector3.ZERO, Basis.IDENTITY, image, 1, "Rock")
	if job.stack >= 0 and job.stack < _rocks.size() and _rocks[job.stack].anchor != null:
		var base: Job = _rocks[job.stack]
		var top_y := _highest_world_y(base.anchor) - job.radius * 0.16
		var jitter := _stack_jitter(job, base.radius)
		anchor.global_position = Vector3(base.anchor.global_position.x + jitter.x, top_y, base.anchor.global_position.z + jitter.y)
		_seat_on(anchor, top_y)
	else:
		_seat_on(anchor, job.pos.y + 0.02)
	job.anchor = anchor
	if job.lower:
		_n_cave += 1
	else:
		_n_top += 1


func _build_shrub_step() -> void:
	if _shrub_i >= _shrubs.size():
		_shrubs_done = true
		return
	var job: Job = _shrubs[_shrub_i]
	if _shrub_anchor == null:
		_shrub_anchor = Node3D.new()
		_shrub_anchor.name = "Shrub%d" % (_shrub_i + 1)
		add_child(_shrub_anchor)
		_shrub_anchor.global_position = job.pos
		_shrub_anchor.basis = Basis(Vector3.UP, job.yaw)
		_shrub_piece = 0
	var local := _rng_from(job.salt + _shrub_piece * 13)
	var made := 0
	while made < 3 and _shrub_piece < job.shrub_n:
		var angle := local.randf() * TAU
		var dist := local.randf_range(0.15, 1.45)
		var x := job.pos.x + cos(angle) * dist
		var z := job.pos.z + sin(angle) * dist
		var probed := _probe(x, z, false, 0.8)
		var pos := job.pos
		if is_finite(probed.y):
			pos = probed
		var span := local.randf_range(0.55, 1.35)
		var blob := Node3D.new()
		blob.name = "Blob%d" % _shrub_piece
		_shrub_anchor.add_child(blob)
		blob.global_position = pos
		var image := _green[job.tex] if job.tex >= 0 and job.tex < _green.size() else _green[0]
		var shape := _make_shape(0, span, local, local.randf_range(0.72, 1.08))
		_add_shape(blob, shape, Vector3.ZERO, Basis.IDENTITY, image, 1, "Leaf")
		_seat_on(blob, pos.y + 0.02)
		_shrub_piece += 1
		made += 1
		local = _rng_from(job.salt + _shrub_piece * 13)
	if _shrub_piece >= job.shrub_n:
		_n_shrub += 1
		_shrub_i += 1
		_shrub_piece = 0
		_shrub_anchor = null


func _finish_static() -> void:
	if _static_done:
		return
	_static_done = true
	if not _printed:
		_printed = true
		print("Caldera dressing: chickens %d, top rocks %d, cave rocks %d, shrubs %d, sky %d" % [_n_chicken, _n_top, _n_cave, _n_shrub, _sky_jobs.size()])
	if _match != null and _match.has_method("release_prop_cache"):
		_match.call("release_prop_cache")


func _tick_sky(delta: float) -> void:
	if _phase == PHASE_PLAN:
		var budget := 3
		while _sky_next < _sky_jobs.size() and _sky_next < _release_at.size() and budget > 0:
			if _plan_elapsed + 0.001 < _release_at[_sky_next]:
				break
			_launch_sky(_sky_next)
			_sky_next += 1
			budget -= 1
	elif _phase != PHASE_INTRO:
		var dump := 4
		while _sky_next < _sky_jobs.size() and dump > 0:
			_place_sky_settled(_sky_next)
			_sky_next += 1
			dump -= 1
	var index := 0
	while index < _fallers.size():
		var faller: Faller = _fallers[index]
		if not faller.settled:
			_step_faller(faller, delta)
		index += 1


func _launch_sky(index: int) -> void:
	if index < 0 or index >= _sky_jobs.size():
		return
	var job: Job = _sky_jobs[index]
	var remain := PLAN_SECONDS - _plan_elapsed
	var drop := _rng_from(job.salt + 3).randf_range(95.0, 140.0)
	if remain < 14.0:
		var allow := maxf(remain - 0.5, 0.4)
		var cap := 0.5 * FALL_GRAVITY * allow * allow
		if cap < 6.0:
			_place_sky_settled(index)
			return
		if drop > cap:
			drop = cap
	var anchor := _spawn_sky_anchor(job, 0)
	anchor.global_position = Vector3(job.pos.x, job.pos.y + drop, job.pos.z)
	var motion := _rng_from(job.salt + 9)
	var faller := Faller.new()
	faller.anchor = anchor
	faller.home = job.pos
	faller.radius = job.radius
	faller.vel = Vector3(motion.randf_range(-1.6, 1.6), 0.0, motion.randf_range(-1.6, 1.6))
	var axis := Vector3(motion.randf_range(-1.0, 1.0), motion.randf_range(-1.0, 1.0), motion.randf_range(-1.0, 1.0))
	if axis.length_squared() < 0.01:
		axis = Vector3.UP
	faller.spin_axis = axis.normalized()
	faller.spin_rate = motion.randf_range(0.55, 1.7)
	_fallers.append(faller)


func _place_sky_settled(index: int) -> void:
	if index < 0 or index >= _sky_jobs.size():
		return
	var job: Job = _sky_jobs[index]
	if job.anchor != null:
		return
	var anchor := _spawn_sky_anchor(job, 1)
	anchor.global_position = job.pos
	_plant_face(anchor)
	_seat_on(anchor, job.pos.y + 0.02)
	job.anchor = anchor


func _spawn_sky_anchor(job: Job, layer: int) -> Node3D:
	var anchor := Node3D.new()
	anchor.name = "SkyRock%d" % (job.salt)
	_sky_parent().add_child(anchor)
	anchor.basis = Basis(Vector3.UP, job.yaw)
	var shape := _make_shape(job.shape, job.span, _rng_from(job.salt), _rng_from(job.salt + 1).randf_range(0.78, 1.05))
	_add_shape(anchor, shape, Vector3.ZERO, Basis.IDENTITY, _rock_tex(false, job.tex), layer, "Rock")
	# These join the 300 saved rocks. Leaving them out of the shadow pass
	# keeps the sun from redrawing another hundred unique meshes.
	shape.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	job.anchor = anchor
	return anchor


func _step_faller(faller: Faller, delta: float) -> void:
	var anchor := faller.anchor
	if anchor == null or not is_instance_valid(anchor):
		faller.settled = true
		return
	faller.age += delta
	if faller.ignore > 0.0:
		faller.ignore -= delta
	faller.vel.y -= FALL_GRAVITY * delta
	if faller.vel.y < FALL_SPEED:
		faller.vel.y = FALL_SPEED
	var pos := anchor.global_position
	var home := faller.home
	var support := _top_support(pos, faller.radius)
	if not is_finite(support):
		var back := Vector3(home.x - pos.x, 0.0, home.z - pos.z)
		if back.length_squared() > 0.25:
			var pull := back.normalized()
			faller.vel.x += pull.x * 12.0 * delta
			faller.vel.z += pull.z * 12.0 * delta
	var drift := Vector2(pos.x - home.x, pos.z - home.z)
	if drift.length() > 14.0:
		var yank := drift.normalized()
		faller.vel.x -= yank.x * 10.0 * delta
		faller.vel.z -= yank.y * 10.0 * delta
	var horiz := Vector2(faller.vel.x, faller.vel.z)
	if horiz.length() > 12.0:
		horiz = horiz.normalized() * 12.0
		faller.vel.x = horiz.x
		faller.vel.z = horiz.y
	anchor.global_position = pos + faller.vel * delta
	var mesh := anchor.get_child(0) as Node3D
	if mesh != null:
		mesh.rotate_object_local(faller.spin_axis, faller.spin_rate * delta)
	if faller.ignore <= 0.0 and _bounce(faller):
		_lift_above_ground(faller)
		return
	_lift_above_ground(faller)
	if faller.settled:
		return
	if faller.age > FALL_HOME and faller.ignore <= 0.0:
		if not is_finite(_top_support(anchor.global_position, faller.radius)):
			anchor.global_position = Vector3(home.x, home.y + faller.radius, home.z)
			_seat_on(anchor, home.y + 0.02)
		if not _overlaps_cart(faller) or faller.age > FALL_FORCE:
			_plant_face(anchor)
			var rested := _top_support(anchor.global_position, faller.radius)
			if is_finite(rested):
				_seat_surface(anchor, rested + 0.03)
			_settle(faller)


func _lift_above_ground(faller: Faller) -> void:
	var anchor := faller.anchor
	if anchor == null:
		return
	var support := _top_support(anchor.global_position, faller.radius)
	if not is_finite(support):
		return
	var lowest := _lowest_world_y(anchor)
	var gap := support + 0.03 - lowest
	if gap <= 0.0:
		return
	anchor.global_position.y += gap
	if faller.vel.y < 0.0 and faller.ignore <= 0.0:
		var mesh: Node3D = anchor.get_child(0) as Node3D
		if _rest_ready(mesh, faller.hops):
			_plant_face(anchor)
			var rested := _top_support(anchor.global_position, faller.radius)
			if is_finite(rested):
				_seat_surface(anchor, rested + 0.03)
			_settle(faller)
		else:
			_ground_bounce(faller)


func _settle(faller: Faller) -> void:
	faller.settled = true
	faller.vel = Vector3.ZERO
	faller.spin_rate = 0.0
	if faller.anchor != null and is_instance_valid(faller.anchor):
		_set_layer(faller.anchor, 1)


func _rest_ready(mesh: Node3D, hops: int) -> bool:
	if hops < 1:
		return false
	if mesh == null or mesh is EditableSphere:
		return true
	var normal := _best_down_normal(mesh)
	if normal.length_squared() < 0.0001:
		return true
	if normal.dot(Vector3.DOWN) >= FACE_SETTLE:
		return true
	return hops >= FALL_HOPS


func _ground_bounce(faller: Faller) -> void:
	var anchor := faller.anchor
	faller.hops += 1
	var drop := absf(faller.vel.y)
	var hop := clampf(drop * 0.22, 1.6, 3.4)
	var fade := 1.0
	var step := 1
	while step < faller.hops:
		fade *= 0.55
		step += 1
	hop *= fade
	var local := _rng_from(int(faller.home.x * 10.0) + faller.hops * 19 + 3)
	var kick := local.randf_range(0.6, 1.8)
	var angle := local.randf() * TAU
	faller.vel.x = faller.vel.x * 0.35 + cos(angle) * kick
	faller.vel.z = faller.vel.z * 0.35 + sin(angle) * kick
	faller.vel.y = hop
	faller.spin_rate = clampf(faller.spin_rate * 0.28, 0.08, 0.4)
	var tilt := Vector3(local.randf_range(-1.0, 1.0), local.randf_range(-0.25, 0.25), local.randf_range(-1.0, 1.0))
	if tilt.length_squared() > 0.01:
		faller.spin_axis = (faller.spin_axis * 0.35 + tilt).normalized()
	if anchor != null:
		var mesh: Node3D = anchor.get_child(0) as Node3D
		if mesh != null and not (mesh is EditableSphere):
			_tip_toward_face(mesh, 0.42)
	faller.ignore = 0.22


func _plant_face(anchor: Node3D) -> void:
	if anchor == null:
		return
	var mesh: Node3D = anchor.get_child(0) as Node3D
	if mesh == null:
		return
	var normal := _best_down_normal(mesh)
	if normal.length_squared() < 0.0001:
		return
	if mesh is EditableSphere and normal.dot(Vector3.DOWN) < 0.75:
		return
	_aim_down(mesh, normal)


func _tip_toward_face(mesh: Node3D, amount: float) -> void:
	var normal := _best_down_normal(mesh)
	if normal.length_squared() < 0.0001:
		return
	var down := Vector3.DOWN
	var axis := normal.cross(down)
	if axis.length_squared() < 0.000001:
		return
	mesh.global_rotate(axis.normalized(), normal.angle_to(down) * amount)


func _aim_down(mesh: Node3D, normal: Vector3) -> void:
	var down := Vector3.DOWN
	var axis := normal.cross(down)
	if axis.length_squared() < 0.000001:
		if normal.dot(down) < 0.0:
			mesh.global_rotate(Vector3.RIGHT, PI)
		return
	mesh.global_rotate(axis.normalized(), normal.angle_to(down))


func _seat_surface(anchor: Node3D, support_y: float) -> void:
	if anchor == null or not is_finite(support_y):
		return
	var mesh: Node3D = anchor.get_child(0) as Node3D
	var lowest := _surface_low(mesh)
	if not is_finite(lowest):
		_seat_on(anchor, support_y)
		return
	anchor.global_position.y += support_y - lowest


func _surface_low(mesh: Node3D) -> float:
	if mesh == null:
		return NAN
	var best := 100000.0
	var found := false
	var points := PackedVector3Array()
	if mesh is EditableBox:
		var box: EditableBox = mesh as EditableBox
		points = box.corners
	elif mesh is EditableTetra:
		var shard: EditableTetra = mesh as EditableTetra
		points = shard.corners
	if points.is_empty():
		return NAN
	for index in points.size():
		var point: Vector3 = points[index]
		var world: Vector3 = mesh.global_transform * point
		found = true
		if world.y < best:
			best = world.y
	if not found:
		return NAN
	return best


func _best_down_normal(mesh: Node3D) -> Vector3:
	var best := Vector3.ZERO
	var best_dot := -2.0
	var normals := _local_face_normals(mesh)
	for index in normals.size():
		var normal: Vector3 = normals[index]
		var world_n: Vector3 = mesh.global_transform.basis * normal
		if world_n.length_squared() < 0.0001:
			continue
		world_n = world_n.normalized()
		var align := world_n.dot(Vector3.DOWN)
		if align > best_dot:
			best_dot = align
			best = world_n
	return best


func _local_face_normals(mesh: Node3D) -> Array[Vector3]:
	var found: Array[Vector3] = []
	if mesh is EditableBox:
		var box: EditableBox = mesh as EditableBox
		if box.corners.size() >= 8:
			for face in 6:
				found.append(_box_outward(box.corners, face))
		return found
	if mesh is EditableTetra:
		var shard: EditableTetra = mesh as EditableTetra
		if shard.corners.size() >= 4:
			for face in 4:
				found.append(_tetra_outward(shard.corners, face))
		return found
	found.append(Vector3.RIGHT)
	found.append(Vector3.LEFT)
	found.append(Vector3.UP)
	found.append(Vector3.DOWN)
	found.append(Vector3.FORWARD)
	found.append(Vector3.BACK)
	return found


func _box_outward(corners: PackedVector3Array, face: int) -> Vector3:
	var ids := _box_face_ids(face)
	var a: Vector3 = corners[ids[0]]
	var b: Vector3 = corners[ids[1]]
	var c: Vector3 = corners[ids[3]]
	var normal := (b - a).cross(c - a)
	if normal.length_squared() < 0.0000001:
		return Vector3.UP
	return normal.normalized()


func _box_face_ids(face: int) -> PackedInt32Array:
	match face:
		0:
			return PackedInt32Array([5, 1, 3, 7])
		1:
			return PackedInt32Array([0, 4, 6, 2])
		2:
			return PackedInt32Array([6, 7, 3, 2])
		3:
			return PackedInt32Array([0, 1, 5, 4])
		4:
			return PackedInt32Array([4, 5, 7, 6])
		_:
			return PackedInt32Array([1, 0, 2, 3])


func _tetra_outward(corners: PackedVector3Array, face: int) -> Vector3:
	var ids := _tetra_face_ids(face)
	var a: Vector3 = corners[ids[0]]
	var b: Vector3 = corners[ids[1]]
	var c: Vector3 = corners[ids[2]]
	var normal := (b - a).cross(c - a)
	if normal.length_squared() < 0.0000001:
		return Vector3.UP
	normal = normal.normalized()
	var opposite: Vector3 = corners[_tetra_opposite(face)]
	if normal.dot(opposite - a) > 0.0:
		normal = -normal
	return normal


func _tetra_face_ids(face: int) -> PackedInt32Array:
	match face:
		0:
			return PackedInt32Array([0, 1, 2])
		1:
			return PackedInt32Array([0, 2, 3])
		2:
			return PackedInt32Array([0, 3, 1])
		_:
			return PackedInt32Array([1, 3, 2])


func _tetra_opposite(face: int) -> int:
	match face:
		0:
			return 3
		1:
			return 1
		2:
			return 2
		_:
			return 0


func _bounce(faller: Faller) -> bool:
	var cart := _overlapping_cart(faller)
	if cart == null:
		return false
	var away := faller.anchor.global_position - cart.global_position
	away.y = 0.0
	if away.length_squared() < 0.04:
		var local := _rng_from(int(faller.home.x * 10.0) + int(faller.age * 1000.0) + 17)
		away = Vector3(local.randf_range(-1.0, 1.0), 0.0, local.randf_range(-1.0, 1.0))
	if away.length_squared() < 0.0001:
		away = Vector3.RIGHT
	away = away.normalized()
	var motion := _rng_from(SEED + int(faller.home.x * 10.0) + int(faller.age * 30.0))
	var speed := motion.randf_range(9.0, 14.0)
	var hop := motion.randf_range(6.0, 10.0)
	faller.vel = Vector3(away.x * speed, hop, away.z * speed)
	faller.anchor.global_position += away * (faller.radius * 0.45 + 0.5)
	faller.ignore = 0.4
	return true


func _overlaps_cart(faller: Faller) -> bool:
	return _overlapping_cart(faller) != null


func _overlapping_cart(faller: Faller) -> Node3D:
	if _scene == null or faller.anchor == null:
		return null
	var points: Array[Vector3] = []
	var origin := faller.anchor.global_position
	points.append(origin)
	var low := _lowest_world_y(faller.anchor)
	points.append(Vector3(origin.x, low, origin.z))
	for child in _scene.get_children():
		if not str(child.name).begins_with("MatchCart"):
			continue
		if not (child is Node3D):
			continue
		var cart := child as Node3D
		var shape_node := cart.get_node_or_null("CollisionShape3D2") as CollisionShape3D
		if shape_node == null or shape_node.shape == null:
			continue
		var box: BoxShape3D = shape_node.shape as BoxShape3D
		if box == null:
			continue
		var scale := shape_node.global_transform.basis.get_scale()
		var reach := Vector3(
			faller.radius / maxf(absf(scale.x), 0.001),
			faller.radius / maxf(absf(scale.y), 0.001),
			faller.radius / maxf(absf(scale.z), 0.001)
		)
		var half := box.size * 0.5 + reach
		var inv := shape_node.global_transform.affine_inverse()
		for point in points:
			var local: Vector3 = inv * point
			if absf(local.x) <= half.x and absf(local.y) <= half.y and absf(local.z) <= half.z:
				return cart
	return null


func _add_chicken_piece(anchor: Node3D, piece: int) -> void:
	var part := _chicken_part(piece)
	var shape := _unit_primitive(int(part.kind))
	var image := _cream
	var tint := int(part.tint)
	if tint == 1:
		image = _orange
	elif tint == 2:
		image = _red
	var at: Vector3 = part.at
	var aim: Basis = part.aim
	# Stock 0.66 shapes on a StaticBody. Layer 1 collides with carts. A static body does not fall.
	_add_shape(anchor, shape, at, aim, image, 1, str(part.label))


func _unit_primitive(kind: int) -> EditablePrimitive:
	var shape: EditablePrimitive = EditableBox.new()
	if kind == 1:
		shape = EditableTetra.new()
	elif kind == 2:
		shape = EditableSphere.new()
	shape.span = UNIT
	return shape


func _chicken_part(piece: int) -> Dictionary:
	var u := UNIT
	var h := u * 0.5
	var beak_aim := Basis(Vector3.RIGHT, PI * 0.5)
	var tail_aim := Basis(Vector3.RIGHT, -PI * 0.5)
	var wing_l := Basis(Vector3(0.0, 0.0, 1.0), PI * 0.5)
	var wing_r := Basis(Vector3(0.0, 0.0, 1.0), -PI * 0.5)
	var kind := 2
	var at := Vector3.ZERO
	var aim := Basis.IDENTITY
	var tint := 0
	var label := "Body"
	match piece:
		0:
			kind = 0
			at = Vector3(0.0, h, 0.0)
			label = "Podium"
		1:
			kind = 1
			at = Vector3(-0.3, h + 0.08, 0.52)
			aim = beak_aim
			tint = 1
			label = "Foot"
		2:
			kind = 1
			at = Vector3(0.3, h + 0.08, 0.52)
			aim = beak_aim
			tint = 1
			label = "Foot"
		3:
			at = Vector3(-0.22, h + u, 0.06)
			tint = 1
			label = "Leg"
		4:
			at = Vector3(0.22, h + u, 0.06)
			tint = 1
			label = "Leg"
		5:
			at = Vector3(0.0, 1.48, 0.06)
			label = "Body"
		6:
			at = Vector3(0.0, 1.4, 0.36)
			label = "Breast"
		7:
			at = Vector3(0.0, 1.58, -0.28)
			label = "Back"
		8:
			kind = 1
			at = Vector3(-0.62, 1.55, 0.02)
			aim = wing_l
			label = "Wing"
		9:
			kind = 1
			at = Vector3(0.62, 1.55, 0.02)
			aim = wing_r
			label = "Wing"
		10:
			kind = 1
			at = Vector3(0.0, 1.7, -0.64)
			aim = tail_aim
			label = "Tail"
		11:
			kind = 1
			at = Vector3(-0.3, 1.62, -0.58)
			aim = Basis(Vector3.UP, 0.45) * tail_aim
			label = "Tail"
		12:
			kind = 1
			at = Vector3(0.3, 1.62, -0.58)
			aim = Basis(Vector3.UP, -0.45) * tail_aim
			label = "Tail"
		13:
			at = Vector3(0.0, 1.96, 0.28)
			label = "Neck"
		14:
			at = Vector3(0.0, 2.42, 0.42)
			label = "Head"
		15:
			kind = 1
			at = Vector3(0.0, 2.34, 0.96)
			aim = beak_aim
			tint = 1
			label = "Beak"
		16:
			kind = 1
			at = Vector3(0.0, 2.78, 0.36)
			aim = Basis(Vector3.RIGHT, 0.45)
			tint = 2
			label = "Comb"
		_:
			kind = 1
			at = Vector3(0.0, 2.08, 0.74)
			aim = Basis(Vector3.RIGHT, PI)
			tint = 2
			label = "Wattle"
	return {"kind": kind, "at": at, "aim": aim, "tint": tint, "label": label}


func _make_shape(kind: int, span: float, local: RandomNumberGenerator, squash: float) -> EditablePrimitive:
	if kind == 1:
		var depth := span * local.randf_range(0.75, 1.25)
		var height := span * local.randf_range(0.62, 1.05)
		return _make_box(local, Vector3(span, height, depth), span * 0.08, 0.16)
	if kind == 2:
		return _make_tetra(local, span)
	return _make_sphere(local, span, squash)


func _make_sphere(local: RandomNumberGenerator, span: float, squash: float) -> EditableSphere:
	var shape := EditableSphere.new()
	shape.name = "Stone"
	shape.span = maxf(span, 0.12)
	var dirs := _sphere_dirs()
	var radii := PackedFloat32Array()
	radii.resize(dirs.size())
	for index in dirs.size():
		var dir := dirs[index]
		var wobble := local.randf_range(0.74, 1.26)
		var y_mix := lerpf(1.0, squash, absf(dir.y))
		radii[index] = maxf(shape.span * 0.5 * wobble * y_mix, 0.08)
	shape.radii = radii
	return shape


func _make_box(local: RandomNumberGenerator, size: Vector3, bulge: float, jitter: float) -> EditableBox:
	var shape := EditableBox.new()
	shape.name = "Block"
	var wide := maxf(size.x, maxf(size.y, size.z))
	shape.span = maxf(wide, 0.12)
	var corners := PackedVector3Array()
	corners.resize(8)
	for index in 8:
		var sx := 1.0 if (index & 1) != 0 else -1.0
		var sy := 1.0 if (index & 2) != 0 else -1.0
		var sz := 1.0 if (index & 4) != 0 else -1.0
		var hx := size.x * 0.5 * local.randf_range(1.0 - jitter, 1.0 + jitter)
		var hy := size.y * 0.5 * local.randf_range(1.0 - jitter, 1.0 + jitter)
		var hz := size.z * 0.5 * local.randf_range(1.0 - jitter, 1.0 + jitter)
		hx = maxf(hx, 0.05)
		hy = maxf(hy, 0.05)
		hz = maxf(hz, 0.05)
		corners[index] = Vector3(sx * hx, sy * hy, sz * hz)
	var lifts := PackedFloat32Array()
	lifts.resize(24)
	for index in 24:
		var face := int(float(index) / 4.0)
		var amount := bulge * local.randf_range(0.65, 1.2)
		if face == 3:
			amount *= 0.2
		lifts[index] = maxf(amount, 0.02)
	shape.corners = corners
	shape.face_lifts = lifts
	return shape


func _make_tetra(local: RandomNumberGenerator, span: float) -> EditableTetra:
	var shape := EditableTetra.new()
	shape.name = "Shard"
	shape.span = maxf(span, 0.12)
	var half := shape.span * 0.5
	var rise := half * sqrt(3.0) * 0.5
	var raw := PackedVector3Array()
	raw.append(Vector3(half, -half, 0.0))
	raw.append(Vector3(-half * 0.5, -half, rise))
	raw.append(Vector3(-half * 0.5, -half, -rise))
	raw.append(Vector3(0.0, half, 0.0))
	var center := Vector3.ZERO
	for point in raw:
		center += point
	center /= 4.0
	var corners := PackedVector3Array()
	for point in raw:
		var pull := local.randf_range(0.78, 1.28)
		var moved := center + (point - center) * pull
		if moved.distance_squared_to(center) < 0.006:
			moved = center + (point - center).normalized() * 0.08
		corners.append(moved)
	var offsets := PackedVector3Array()
	offsets.resize(6)
	for index in 6:
		offsets[index] = Vector3(local.randf_range(-0.06, 0.06), local.randf_range(-0.04, 0.08), local.randf_range(-0.06, 0.06)) * shape.span
	var lifts := PackedFloat32Array()
	lifts.resize(4)
	for index in 4:
		lifts[index] = local.randf_range(0.02, 0.08) * shape.span
	shape.corners = corners
	shape.edge_offsets = offsets
	shape.face_lifts = lifts
	return shape


func _sphere_dirs() -> PackedVector3Array:
	var axes := PackedVector3Array()
	axes.append(Vector3(1, 0, 0))
	axes.append(Vector3(-1, 0, 0))
	axes.append(Vector3(0, 1, 0))
	axes.append(Vector3(0, -1, 0))
	axes.append(Vector3(0, 0, 1))
	axes.append(Vector3(0, 0, -1))
	var dirs := PackedVector3Array()
	for axis in axes:
		dirs.append(axis)
	for i in axes.size():
		for j in range(i + 1, axes.size()):
			if absf(axes[i].dot(axes[j])) > 0.01:
				continue
			dirs.append(axes[i].lerp(axes[j], 1.0 / 3.0).normalized())
			dirs.append(axes[i].lerp(axes[j], 2.0 / 3.0).normalized())
	return dirs


func _add_shape(anchor: Node3D, shape: EditablePrimitive, pos: Vector3, basis: Basis, image: Image, layer: int, label: String) -> void:
	shape.name = label
	shape.position = pos
	shape.basis = basis
	anchor.add_child(shape)
	if image != null and not image.is_empty():
		shape.apply_texture(image)
	var body: StaticBody3D = shape.get_node_or_null("Collision") as StaticBody3D
	if body != null:
		body.collision_layer = layer
		body.collision_mask = 1


func _set_layer(anchor: Node3D, layer: int) -> void:
	for child in anchor.get_children():
		if not (child is Node):
			continue
		var body: StaticBody3D = child.get_node_or_null("Collision") as StaticBody3D
		if body == null:
			continue
		body.collision_layer = layer
		body.collision_mask = 1


func _make_textures() -> void:
	_light.append(_rock_image(Color(0.76, 0.62, 0.42), Color(0.42, 0.32, 0.2), Color(0.9, 0.78, 0.55), 11))
	_light.append(_rock_image(Color(0.78, 0.76, 0.72), Color(0.46, 0.45, 0.43), Color(0.92, 0.91, 0.88), 29))
	_light.append(_rock_image(Color(0.86, 0.8, 0.64), Color(0.52, 0.45, 0.32), Color(0.95, 0.9, 0.74), 47))
	_dark.append(_rock_image(Color(0.34, 0.31, 0.28), Color(0.16, 0.14, 0.13), Color(0.5, 0.45, 0.4), 71))
	_dark.append(_rock_image(Color(0.3, 0.34, 0.38), Color(0.14, 0.16, 0.2), Color(0.48, 0.54, 0.58), 89))
	_green.append(_leaf_image(Color(0.18, 0.46, 0.14), Color(0.1, 0.28, 0.08), 101))
	_green.append(_leaf_image(Color(0.34, 0.52, 0.16), Color(0.16, 0.32, 0.08), 131))
	_cream = _cloth_image(Color(0.94, 0.86, 0.62), 151)
	_orange = _cloth_image(Color(0.93, 0.52, 0.12), 163)
	_red = _cloth_image(Color(0.78, 0.14, 0.1), 173)
	_ink = _cloth_image(Color(0.07, 0.06, 0.06), 181)


func _rock_image(base: Color, shadow: Color, fleck: Color, seed: int) -> Image:
	var image := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	for y in 64:
		for x in 64:
			var n := _fbm(float(x) * 0.13, float(y) * 0.13, seed)
			var grit := _noise01(float(x) * 0.47, float(y) * 0.41, seed + 3)
			var color := base.lerp(shadow, clampf(n * 1.15, 0.0, 1.0))
			color = color.lerp(fleck, clampf(grit - 0.72, 0.0, 1.0) * 0.9)
			var crack := sin(float(x) * 0.65 + n * 8.0) * sin(float(y) * 0.55 + grit * 6.0)
			if absf(crack) < 0.07:
				color = color.lerp(shadow, 0.55)
			image.set_pixel(x, y, Color(clampf(color.r, 0.0, 1.0), clampf(color.g, 0.0, 1.0), clampf(color.b, 0.0, 1.0), 1.0))
	return image


func _leaf_image(base: Color, shadow: Color, seed: int) -> Image:
	var image := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	for y in 64:
		for x in 64:
			var n := _fbm(float(x) * 0.18, float(y) * 0.18, seed)
			var color := base.lerp(shadow, clampf(n, 0.0, 1.0))
			if _noise01(float(x) * 0.7, float(y) * 0.6, seed + 5) > 0.82:
				color = color.lerp(Color(0.55, 0.62, 0.2), 0.45)
			image.set_pixel(x, y, Color(color.r, color.g, color.b, 1.0))
	return image


func _cloth_image(base: Color, seed: int) -> Image:
	var image := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	for y in 64:
		for x in 64:
			var n := _noise01(float(x) * 0.18, float(y) * 0.18, seed)
			var color := base.lerp(base.darkened(0.16), n * 0.4)
			image.set_pixel(x, y, Color(color.r, color.g, color.b, 1.0))
	return image


func _fbm(x: float, y: float, seed: int) -> float:
	var sum := 0.0
	var amp := 0.55
	var freq := 1.0
	for octave in 4:
		sum += amp * _noise01(x * freq, y * freq, seed + octave * 19)
		amp *= 0.5
		freq *= 2.05
	return clampf(sum, 0.0, 1.0)


func _noise01(x: float, y: float, seed: int) -> float:
	var x0 := int(floor(x))
	var y0 := int(floor(y))
	var tx := x - float(x0)
	var ty := y - float(y0)
	tx = tx * tx * (3.0 - 2.0 * tx)
	ty = ty * ty * (3.0 - 2.0 * ty)
	var a := _hash01(x0, y0, seed)
	var b := _hash01(x0 + 1, y0, seed)
	var c := _hash01(x0, y0 + 1, seed)
	var d := _hash01(x0 + 1, y0 + 1, seed)
	return lerpf(lerpf(a, b, tx), lerpf(c, d, tx), ty)


func _hash01(ix: int, iy: int, seed: int) -> float:
	var n := ix * 374761393 + iy * 668265263 + seed * 1442695041
	n = (n ^ (n >> 13)) * 1274126177
	n = n ^ (n >> 16)
	var positive := absi(n % 1000003)
	return float(positive) / 1000002.0


func _regions_ready() -> bool:
	if _scan_wait >= 180:
		return true
	if _top_terrain == null and _scene != null:
		_top_terrain = _scene.get_node_or_null("Terrain3D")
	if _top_terrain == null:
		return _scan_wait > 20
	return _region_count(_top_terrain) > 0


func _region_count(terrain: Node) -> int:
	if terrain == null:
		return 0
	var data = terrain.get("data")
	if data == null or not data.has_method("get_region_count"):
		return 0
	return int(data.call("get_region_count"))


func _queue_regions() -> void:
	_top_terrain = _scene.get_node_or_null("Terrain3D") if _scene != null else null
	_low_terrain = _scene.get_node_or_null("Terrain3D2") if _scene != null else null
	_queue_one(_top_terrain, false)
	_queue_one(_low_terrain, true)


func _queue_one(terrain: Node, lower: bool) -> void:
	if terrain == null:
		return
	var data = terrain.get("data")
	if data == null:
		return
	if lower:
		_low_data = data
	else:
		_top_data = data
	if not data.has_method("get_regions_all"):
		return
	var spacing := float(terrain.get("vertex_spacing"))
	if spacing < 0.25:
		spacing = 1.0
	var region_size := int(terrain.get("region_size"))
	if region_size < 8:
		region_size = 256
	var packed: Array = []
	var all = data.call("get_regions_all")
	if all is Dictionary:
		var regions: Dictionary = all
		for key in regions.keys():
			packed.append(regions[key])
	if packed.is_empty() and data.has_method("get_regions_active"):
		var active = data.call("get_regions_active")
		if active is Array:
			var list: Array = active
			for region in list:
				packed.append(region)
	for region in packed:
		if region == null:
			continue
		var loc_v = region.get("location")
		if loc_v == null:
			continue
		var loc := Vector2i(int(loc_v.x), int(loc_v.y))
		_reg_data.append(data)
		_reg_lower.append(1 if lower else 0)
		_reg_ox.append(float(loc.x * region_size) * spacing)
		_reg_oz.append(float(loc.y * region_size) * spacing)
		_reg_span.append(float(region_size) * spacing)
		_reg_x.append(0.0)


func _read_sea() -> void:
	_sea = 1.0
	if _scene == null:
		return
	var top := _scene.get_node_or_null("Terrain3D")
	if top == null:
		return
	if not bool(top.get("ocean_enabled")):
		return
	var mat = top.get("ocean_material")
	if not (mat is ShaderMaterial):
		return
	var shader_mat: ShaderMaterial = mat as ShaderMaterial
	var sea = shader_mat.get_shader_parameter("sea_level")
	if sea != null:
		_sea = float(sea)


func _gather_spawns(node: Node) -> void:
	if node == null:
		return
	var node_name := str(node.name)
	if node_name == "Terrain3D" or node_name == "Terrain3D2":
		return
	if node is Marker3D and node_name.begins_with("SpawnPoint"):
		var mark: Marker3D = node as Marker3D
		_spawns.append(mark.global_position)
	for child in node.get_children():
		_gather_spawns(child)


func _probe(x: float, z: float, lower: bool, span: float) -> Vector3:
	var bad := Vector3(x, NAN, z)
	_probe_span = span
	if lower:
		return _probe_low(x, z, span)
	if _top_data == null:
		return bad
	var h := _height_at(x, z, false)
	if not is_finite(h) or h <= _sea + 1.2:
		return bad
	if not _slope_ok(x, z, h, false):
		return bad
	_probe_span = span
	return Vector3(x, h, z)


func _probe_low(x: float, z: float, span: float) -> Vector3:
	var bad := Vector3(x, NAN, z)
	if _low_data == null:
		return bad
	var h := _height_at(x, z, true)
	if not is_finite(h):
		return bad
	if _lava_at(x, z, h):
		return bad
	if not _slope_ok(x, z, h, true):
		return bad
	var gap := _gap_above(x, z, h)
	if gap < 4.5:
		return bad
	var fit := span
	if gap < 800.0 and fit > gap - 1.0:
		fit = gap - 1.0
	if fit < 0.65:
		return bad
	_probe_span = fit
	return Vector3(x, h, z)


func _height_at(x: float, z: float, lower: bool) -> float:
	var data = _low_data if lower else _top_data
	if data == null:
		return NAN
	var probe := Vector3(x, 0.0, z)
	if not bool(data.has_regionp(probe)):
		return NAN
	if lower:
		var bits := int(data.get_control(probe)) & 0xFFFFFFFF
		if (bits & 4) != 0:
			return NAN
	else:
		if bool(data.get_control_hole(probe)):
			return NAN
	var h := float(data.get_height(probe))
	if not is_finite(h):
		return NAN
	return h


func _slope_ok(x: float, z: float, h: float, lower: bool) -> bool:
	var reach := 3.0
	var offsets: Array[Vector2] = [Vector2(reach, 0.0), Vector2(-reach, 0.0), Vector2(0.0, reach), Vector2(0.0, -reach)]
	var seen := 0
	for off in offsets:
		var sample := _height_at(x + off.x, z + off.y, lower)
		if not is_finite(sample):
			continue
		seen += 1
		if absf(sample - h) / reach > SLOPE_MAX:
			return false
	return seen >= 1


func _lava_at(x: float, z: float, h: float) -> bool:
	if _low_data == null:
		return false
	var probe := Vector3(x, h, z)
	if not bool(_low_data.has_regionp(probe)):
		return false
	var bits := int(_low_data.get_control(probe)) & 0xFFFFFFFF
	if (bits & 4) != 0 or ((bits >> 27) & 31) == 31:
		return true
	if h >= _sea + 0.35:
		return false
	var reaches: Array[float] = [8.0, 16.0]
	for dist in reaches:
		for step in 6:
			var angle := float(step) * TAU / 6.0
			var sample := _height_at(x + cos(angle) * dist, z + sin(angle) * dist, true)
			if is_finite(sample) and sample > _sea + 4.0:
				return true
	return false


func _gap_above(x: float, z: float, low_h: float) -> float:
	if _top_data == null:
		return 1000.0
	var probe := Vector3(x, 0.0, z)
	if not bool(_top_data.has_regionp(probe)):
		return 1000.0
	if bool(_top_data.get_control_hole(probe)):
		return 1000.0
	var top_h := float(_top_data.get_height(probe))
	if not is_finite(top_h):
		return 1000.0
	return top_h - low_h


func _top_support(pos: Vector3, radius: float) -> float:
	if _top_data == null:
		return NAN
	var best := -100000.0
	var found := false
	var reach := maxf(radius * 0.45, 0.35)
	var offsets: Array[Vector2] = [Vector2.ZERO, Vector2(reach, 0.0), Vector2(-reach, 0.0), Vector2(0.0, reach), Vector2(0.0, -reach)]
	for off in offsets:
		var sample := Vector3(pos.x + off.x, 0.0, pos.z + off.y)
		if not bool(_top_data.has_regionp(sample)):
			continue
		if bool(_top_data.get_control_hole(sample)):
			continue
		var h := float(_top_data.get_height(sample))
		if not is_finite(h) or h <= _sea + 0.4:
			continue
		if h > best:
			best = h
		found = true
	if not found:
		return NAN
	return best


func _seat_on(anchor: Node3D, support_y: float) -> void:
	if anchor == null or not is_finite(support_y):
		return
	var lowest := _bound_y(anchor, false)
	anchor.global_position.y += support_y - lowest


func _highest_world_y(anchor: Node3D) -> float:
	return _bound_y(anchor, true)


func _lowest_world_y(anchor: Node3D) -> float:
	return _bound_y(anchor, false)


func _bound_y(anchor: Node3D, highest: bool) -> float:
	var bound := -100000.0 if highest else 100000.0
	var found := false
	if anchor == null:
		return 0.0
	for child in anchor.get_children():
		if not (child is MeshInstance3D):
			continue
		var mesh_node: MeshInstance3D = child as MeshInstance3D
		var aabb := mesh_node.get_aabb()
		var xf := mesh_node.global_transform
		for bit in 8:
			var corner := Vector3(
				aabb.position.x if (bit & 1) == 0 else aabb.position.x + aabb.size.x,
				aabb.position.y if (bit & 2) == 0 else aabb.position.y + aabb.size.y,
				aabb.position.z if (bit & 4) == 0 else aabb.position.z + aabb.size.z
			)
			var world: Vector3 = xf * corner
			found = true
			if highest:
				if world.y > bound:
					bound = world.y
			elif world.y < bound:
				bound = world.y
	if not found:
		return anchor.global_position.y
	return bound


func _stack_jitter(job: Job, base_radius: float) -> Vector2:
	var local := _rng_from(job.salt + 21)
	var reach := maxf(base_radius * 0.25, 0.05)
	return Vector2(local.randf_range(-reach, reach), local.randf_range(-reach, reach))


func _cell_at(key: Vector2i) -> Cell:
	if not _grid.has(key):
		return null
	var found: Cell = _grid[key] as Cell
	return found


func _cell_y(cell: Cell, lower: bool) -> float:
	if lower:
		return cell.low_h
	return cell.top_h


func _collect(cells: Array[Cell], lower: bool, kind: int) -> Array[Cell]:
	var found: Array[Cell] = []
	for cell in cells:
		var take := false
		if lower:
			if kind == 0 and cell.low_corner:
				take = true
			elif kind == 1 and cell.low_open and not cell.low_corner:
				take = true
			elif kind == 2 and cell.low_wall and not cell.low_corner:
				take = true
		else:
			if kind == 0 and cell.top_corner:
				take = true
			elif kind == 1 and cell.top_open and not cell.top_corner:
				take = true
			elif kind == 2 and cell.top_wall and not cell.top_corner:
				take = true
		if take:
			found.append(cell)
	return found


func _near_cells(cell: Cell, chosen: Array[Cell], sep: float) -> bool:
	var limit := sep * sep
	for other in chosen:
		var dx := cell.x - other.x
		var dz := cell.z - other.z
		if dx * dx + dz * dz < limit:
			return true
	return false


func _away(pos: Vector3, spots: PackedVector3Array, dist: float) -> bool:
	var limit := dist * dist
	for other in spots:
		var dx := pos.x - other.x
		var dz := pos.z - other.z
		if dx * dx + dz * dz < limit:
			return false
	return true


func _rock_points(lower: bool) -> PackedVector3Array:
	var points := PackedVector3Array()
	for job in _rocks:
		if job.lower == lower and job.stack < 0:
			points.append(job.pos)
	return points


func _count_rocks(lower: bool) -> int:
	var count := 0
	for job in _rocks:
		if job.lower == lower:
			count += 1
	return count


func _roll_shape() -> int:
	var roll := _rng.randf()
	if roll < 0.5:
		return 0
	if roll < 0.8:
		return 1
	return 2


func _rock_tex(lower: bool, index: int) -> Image:
	if lower:
		if _dark.is_empty():
			return _cream
		return _dark[index % _dark.size()]
	if _light.is_empty():
		return _cream
	return _light[index % _light.size()]


func _next_salt() -> int:
	_salt += 1
	return _salt


func _rng_from(salt: int) -> RandomNumberGenerator:
	var local := RandomNumberGenerator.new()
	local.seed = SEED + salt
	return local


func _sky_quiet() -> bool:
	if not _static_done:
		return false
	if _sky_next < _sky_jobs.size():
		return false
	for faller in _fallers:
		if not faller.settled:
			return false
	return true


func mini_int(a: int, b: int) -> int:
	if a < b:
		return a
	return b


func begin_bake() -> void:
	_baking = true


func rocks_planned() -> bool:
	return _stage == STAGE_BUILD


func _exit_tree() -> void:
	var holder := _sky_parent()
	if holder == null or holder == self:
		return
	var doomed: Array[Node] = []
	for child in holder.get_children():
		if str(child.name).begins_with("SkyRock"):
			doomed.append(child)
	for child in doomed:
		holder.remove_child(child)
		child.queue_free()


func _sky_parent() -> Node:
	if _scene != null:
		var marked := _scene.get_node_or_null("FallingRocks")
		if marked != null:
			return marked
	return self


func _baked_rocks() -> bool:
	if _baking or _scene == null:
		return false
	var host := _scene.get_node_or_null("StaticRocks")
	if host == null:
		return false
	return host.get_child_count() > 0


func _note_baked_counts() -> void:
	if _scene == null:
		return
	var host := _scene.get_node_or_null("StaticRocks")
	if host == null:
		return
	_n_top = 0
	_n_cave = 0
	for child in host.get_children():
		var label := str(child.name)
		if label.begins_with("CaveRock"):
			_n_cave += 1
		elif label.begins_with("Boulder"):
			_n_top += 1


func bake_rocks() -> Dictionary:
	var result := {
		"ok": false,
		"top": 0,
		"cave": 0,
		"jobs": 0,
		"top_min": 0.0,
		"top_max": 0.0,
		"top_avg": 0.0,
		"cave_avg": 0.0,
	}
	if _scene == null:
		return result
	var host := _scene.get_node_or_null("StaticRocks")
	if host == null:
		return result
	_rock_root = host
	var guard := 0
	while guard < 900:
		guard += 1
		var index := _next_open_rock()
		if index < 0:
			_force_remaining_rocks()
			index = _next_open_rock()
			if index < 0:
				break
		_build_rock(_rocks[index])
	_rocks_done = true
	var rock_script: Script = load("res://maps/caldera/caldera_rocks.gd") as Script
	if rock_script != null:
		host.set_script(rock_script)
	_drop_generated(host)
	_strip_saved_meshes(host)
	_claim_tree(host, host)
	var top_y := 0.0
	var top_n := 0
	var low_y := 0.0
	var low_n := 0
	var top_min := 100000.0
	var top_max := -100000.0
	for job in _rocks:
		if job.anchor == null:
			continue
		var y := job.anchor.global_position.y
		if job.lower:
			low_y += y
			low_n += 1
		else:
			top_y += y
			top_n += 1
			if y < top_min:
				top_min = y
			if y > top_max:
				top_max = y
	result["ok"] = top_n > 0
	result["top"] = top_n
	result["cave"] = low_n
	result["jobs"] = _rocks.size()
	result["top_min"] = top_min
	result["top_max"] = top_max
	result["top_avg"] = top_y / maxf(float(top_n), 1.0)
	result["cave_avg"] = low_y / maxf(float(low_n), 1.0)
	result["tiers"] = _copy_counts(_static_tiers)
	result["bands"] = _height_bands()
	return result


func _drop_generated(node: Node) -> void:
	var doomed: Array[Node] = []
	for child in node.get_children():
		var label := str(child.name)
		if label == "Collision" or label == "Handles":
			doomed.append(child)
		else:
			_drop_generated(child)
	for child in doomed:
		node.remove_child(child)
		child.free()


func _strip_saved_meshes(node: Node) -> void:
	if node is EditablePrimitive:
		var shape: EditablePrimitive = node as EditablePrimitive
		if shape.mesh != null:
			shape.set_surface_override_material(0, null)
			shape.mesh = null
		shape.material_override = null
	for child in node.get_children():
		_strip_saved_meshes(child)


func _height_bands() -> Array[int]:
	var bands: Array[int] = [0, 0, 0, 0, 0, 0]
	for job in _rocks:
		if job.anchor == null or job.lower:
			continue
		var y := job.anchor.global_position.y
		var slot := 5
		if y < 50.0:
			slot = 0
		elif y < 150.0:
			slot = 1
		elif y < 220.0:
			slot = 2
		elif y < 320.0:
			slot = 3
		elif y < 450.0:
			slot = 4
		bands[slot] = bands[slot] + 1
	return bands


func _claim_tree(node: Node, root: Node) -> void:
	if node != root:
		node.owner = root
	for child in node.get_children():
		if str(child.name) == "Collision":
			child.owner = null
			continue
		_claim_tree(child, root)


func _plateau_cells(cells: Array[Cell]) -> Array[Cell]:
	var found: Array[Cell] = []
	for cell in cells:
		if cell.top_h >= 200.0:
			found.append(cell)
	if found.size() < 40:
		return cells
	return found


# The outside plain sits near y 250, the same band as the arena floor.
# Static top rocks stay inside the inner slope, short of the crest rings.
func _arena_cells(cells: Array[Cell]) -> Array[Cell]:
	var center := _arena_center()
	var feet := _arena_feet(center)
	var found: Array[Cell] = []
	for cell in cells:
		if cell.top_h < 190.0 or cell.top_h > 305.0:
			continue
		if not _inside_arena(cell.x, cell.z, center, feet, 40.0):
			continue
		found.append(cell)
	if found.size() < 80:
		return _arena_disk(cells, center, 340.0)
	return found


func _arena_disk(cells: Array[Cell], center: Vector2, reach: float) -> Array[Cell]:
	var found: Array[Cell] = []
	var limit := reach * reach
	for cell in cells:
		if cell.top_h < 190.0 or cell.top_h > 305.0:
			continue
		var dx := cell.x - center.x
		var dz := cell.z - center.y
		if dx * dx + dz * dz > limit:
			continue
		found.append(cell)
	return found


func _arena_center() -> Vector2:
	if _spawns.is_empty():
		return Vector2(374.2, 239.9)
	var center := Vector2.ZERO
	for spot in _spawns:
		center += Vector2(spot.x, spot.z)
	return center / float(_spawns.size())


func _arena_feet(center: Vector2) -> PackedFloat32Array:
	var feet := PackedFloat32Array()
	feet.resize(36)
	for spoke in 36:
		var angle := float(spoke) * TAU / 36.0
		var crest_h := -1.0
		var crest_r := -1.0
		var radius := 280.0
		while radius <= 1100.0:
			var h := _grid_top(center.x + cos(angle) * radius, center.y + sin(angle) * radius)
			if is_finite(h) and h > crest_h:
				crest_h = h
				crest_r = radius
			radius += STEP
		var foot := -1.0
		if crest_r > 0.0 and crest_h > 380.0:
			radius = crest_r
			while radius > STEP * 4.0:
				var here := _grid_top(center.x + cos(angle) * radius, center.y + sin(angle) * radius)
				if is_finite(here) and here <= 285.0 and _inward_flat(center, angle, radius):
					foot = radius
					break
				radius -= STEP
		feet[spoke] = foot
	return feet


func _inward_flat(center: Vector2, angle: float, radius: float) -> bool:
	var sum := 0.0
	var seen := 0
	var back := STEP
	while back <= 56.0:
		var h := _grid_top(center.x + cos(angle) * (radius - back), center.y + sin(angle) * (radius - back))
		if not is_finite(h) or h > 300.0:
			return false
		sum += h
		seen += 1
		back += STEP
	if seen < 3:
		return false
	return sum / float(seen) <= 280.0


func _grid_top(x: float, z: float) -> float:
	var key := Vector2i(int(floor(x / STEP)), int(floor(z / STEP)))
	var cell := _cell_at(key)
	if cell == null or cell.top_hole or not is_finite(cell.top_h):
		return NAN
	return cell.top_h


func _inside_arena(x: float, z: float, center: Vector2, feet: PackedFloat32Array, margin: float) -> bool:
	if feet.is_empty():
		return false
	var dx := x - center.x
	var dz := z - center.y
	var radius := sqrt(dx * dx + dz * dz)
	var ang := atan2(dz, dx)
	if ang < 0.0:
		ang += TAU
	var slot := ang / TAU * float(feet.size())
	var i0 := int(floor(slot))
	if i0 < 0 or i0 >= feet.size():
		i0 = 0
	var i1 := i0 + 1
	if i1 >= feet.size():
		i1 = 0
	var whole := float(i0)
	var t := slot - whole
	if feet[i0] < 0.0 or feet[i1] < 0.0:
		return false
	return radius <= lerpf(feet[i0], feet[i1], t) - margin


func _roll_tier() -> int:
	var tier := _rng.randi_range(1, 4)
	if tier >= 0 and tier < _tier_counts.size():
		_tier_counts[tier] = _tier_counts[tier] + 1
	return tier


func _probe_tiered(x: float, z: float, lower: bool, base: float, tier: int) -> Vector3:
	var bad := Vector3(x, NAN, z)
	var step := tier
	while step >= 1:
		var want := base * float(step)
		var probed := _probe(x, z, lower, want)
		if is_finite(probed.y) and _probe_span + 0.001 >= want * 0.92:
			_probe_span = want
			if step != tier and tier >= 0 and tier < _tier_counts.size() and step < _tier_counts.size():
				_tier_counts[tier] = _tier_counts[tier] - 1
				_tier_counts[step] = _tier_counts[step] + 1
			return probed
		step -= 1
	if tier >= 0 and tier < _tier_counts.size():
		_tier_counts[tier] = _tier_counts[tier] - 1
	return bad


func _cluster_clear(pos: Vector3, placed: Array[Vector3], spans: Array[float], span: float) -> bool:
	for index in placed.size():
		var other: float = spans[index]
		var need := (span + other) * 0.34
		if need < 1.05:
			need = 1.05
		var dx := pos.x - placed[index].x
		var dz := pos.z - placed[index].z
		if dx * dx + dz * dz < need * need:
			return false
	return true


func _copy_counts(source: Array[int]) -> Array[int]:
	var copy: Array[int] = [0, 0, 0, 0, 0]
	var count := mini_int(source.size(), copy.size())
	for index in count:
		copy[index] = source[index]
	return copy

extends Node3D

## Real lights for Caldera lava. The surface shader emission only brightens
## the lava itself. These omnis throw that same molten color onto nearby rock.
## A small pool follows the camera so a browser export does not keep hundreds
## of lights in the world at once.

const _LAVA_BASE := 31
# Cells are wider than the light range, so a lava pixel sits in one light,
# sometimes two at a corner. The old 14 m grid with an 84-light pool stacked
# about ten lights on every pit pixel once the camera could see the lava.
const _CELL := 22.0
const _STORE_CAP := 2200
const _NEAR := 90.0
const _POOL := 32
const _POOL_WEB := 16
const _SURFACE_RANGE := 16.0
# The surface keeps the full throw. Under the ceiling the same lights drop
# to a short pool so the cave stays dark and the range stops pumping.
const _CAVE_LIGHT := 0.01
const _CAVE_RANGE := 3.0
const _CAVE_FALLOFF := 3.6

var _room := 1.0

var _flow := Vector2(1.0, 0.35)
var _speed := 8.0
var _sea := 1.0
var _wait := 0
var _queued := false
var _jobs: Array[Dictionary] = []
var _job_i := 0
var _job: Dictionary = {}
var _bowls: Array[Dictionary] = []
var _bowl_i := 0
var _max_h: Dictionary = {}
var _cells: Dictionary = {}
var _cell := _CELL
var _stage := 0
var _paint_hits := 0
var _bowl_hits := 0
var _spots: Array[Vector3] = []
var _spot_xz: Array[Vector2] = []
var _lights: Array[OmniLight3D] = []
var _bound: Array[int] = []
var _assign_wait := 0.0

func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	if not _queued:
		_try_queue()
		return
	if _stage == 0:
		_scan_budget()
		return
	if _stage == 1:
		_bowl_budget()
		return
	_assign_wait -= delta
	if _assign_wait <= 0.0:
		_assign_wait = 0.25
		_assign_near()
	_refresh(float(Time.get_ticks_msec()) * 0.001, delta)


func heat_at(xz: Vector2, time_s: float) -> float:
	return _molten(xz, time_s)


func color_for_heat(heat: float) -> Color:
	var glow := _smooth(0.22, 0.92, heat)
	var live := _temperature(heat)
	# A strong molten red, so a cooler channel still paints the rock beside it.
	var rgb := Vector3(1.0, 0.16, 0.02).lerp(live, clampf(glow, 0.0, 1.0))
	return Color(rgb.x, rgb.y, rgb.z, 1.0)


# Energy, range in meters, and attenuation. Low attenuation keeps the light
# strong out to the far rock instead of dying on the lava itself.
func throw_for_heat(heat: float) -> Vector3:
	var glow := _smooth(0.22, 0.92, heat)
	var core := _smooth(0.72, 1.0, heat)
	var energy := lerpf(2.4, 10.0, glow) + core * 6.0
	var reach := lerpf(16.0, 28.0, glow) + core * 12.0
	var falloff := lerpf(0.55, 0.22, glow)
	return Vector3(energy, reach, falloff)


# 1 on the open floor, 0 under the ceiling. SkyDrift drives this.
func set_room_light(amount: float) -> void:
	_room = clampf(amount, 0.0, 1.0)


func room_throw(heat: float) -> Vector3:
	var thrown := throw_for_heat(heat)
	if _room >= 0.999:
		return thrown
	return Vector3(
		lerpf(thrown.x * _CAVE_LIGHT, thrown.x, _room),
		lerpf(_CAVE_RANGE, 22.0, _room),
		lerpf(_CAVE_FALLOFF, 0.4, _room)
	)


func spot_count() -> int:
	return _spots.size()


func paint_hits() -> int:
	return _paint_hits


func bowl_hits() -> int:
	return _bowl_hits


func closest_spot(p: Vector3) -> Vector3:
	var best := Vector3(1.0e20, 1.0e20, 1.0e20)
	var best_d := -1.0
	for at in _spots:
		var d := at.distance_squared_to(p)
		if best_d < 0.0 or d < best_d:
			best_d = d
			best = at
	return best


func finish_now() -> void:
	var guard := 0
	while not _queued and guard < 4:
		_try_queue()
		guard += 1
	guard = 0
	while _stage == 0 and guard < 8000:
		_scan_budget()
		guard += 1
	guard = 0
	while _stage == 1 and guard < 8000:
		_bowl_budget()
		guard += 1


func _try_queue() -> void:
	var scene := get_parent()
	if scene == null:
		return
	var lower := scene.get_node_or_null("Terrain3D2")
	var top := scene.get_node_or_null("Terrain3D")
	var lower_n := _region_count(lower)
	var top_n := _region_count(top)
	if lower != null and top != null and (lower_n <= 0 or top_n <= 0):
		_wait += 1
		if _wait < 300:
			return
	elif lower_n <= 0 and top_n <= 0:
		_wait += 1
		if _wait < 300:
			return
	_read_sea(top)
	_queue_terrain(lower, true)
	_queue_terrain(top, false)
	_queued = true
	if _jobs.is_empty():
		_stage = 2
		_build_pool()


func _region_count(terrain: Node) -> int:
	if terrain == null:
		return 0
	var data = terrain.get("data")
	if data == null:
		return 0
	return int(data.call("get_region_count"))


func _read_sea(top: Node) -> void:
	_sea = 1.0
	_flow = Vector2(1.0, 0.35)
	_speed = 8.0
	if top == null or not bool(top.get("ocean_enabled")):
		return
	var mat = top.get("ocean_material")
	if mat == null or not (mat is ShaderMaterial):
		return
	var shader_mat := mat as ShaderMaterial
	var sea = shader_mat.get_shader_parameter("sea_level")
	if sea != null:
		_sea = float(sea)


func _queue_terrain(terrain: Node, lower: bool) -> void:
	if terrain == null:
		return
	var data = terrain.get("data")
	if data == null:
		return
	var spacing := float(terrain.get("vertex_spacing"))
	if spacing < 0.25:
		spacing = 1.0
	var region_size := int(terrain.get("region_size"))
	var packed: Array = []
	var all = data.call("get_regions_all")
	if all is Dictionary:
		var regions: Dictionary = all
		for key in regions.keys():
			packed.append(regions[key])
	if packed.is_empty():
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
		_jobs.append({
			"data": data,
			"region": region,
			"loc": loc,
			"spacing": spacing,
			"region_size": region_size,
			"lower": lower,
		})


func _scan_budget() -> void:
	var start := Time.get_ticks_usec()
	while _stage == 0 and Time.get_ticks_usec() - start < 10000:
		_scan_step()


func _scan_step() -> void:
	if _job.is_empty():
		if _job_i >= _jobs.size():
			_queue_bowls()
			_stage = 1
			return
		_begin_job(_jobs[_job_i])
		_job_i += 1
		if _job.is_empty():
			return
	_scan_rows(7000)
	if int(_job["z"]) >= int(_job["height"]):
		if bool(_job["lower"]):
			_max_h[_job["loc"]] = float(_job["max_h"])
		_job = {}


func _begin_job(src: Dictionary) -> void:
	_job = {}
	var region = src["region"]
	var control_v = region.call("get_map", Terrain3DRegion.TYPE_CONTROL)
	var height_v = region.call("get_map", Terrain3DRegion.TYPE_HEIGHT)
	if control_v == null or height_v == null:
		return
	if not (control_v is Image) or not (height_v is Image):
		return
	var control := control_v as Image
	var heights := height_v as Image
	if control.get_format() != Image.FORMAT_RF or heights.get_format() != Image.FORMAT_RF:
		return
	if control.get_width() < 2 or heights.get_width() < 2:
		return
	var spacing := float(src["spacing"])
	var step := maxi(1, int(round(8.0 / spacing)))
	_job = src.duplicate()
	_job["control"] = control.get_data()
	_job["heights"] = heights.get_data()
	_job["cw"] = control.get_width()
	_job["ch"] = control.get_height()
	_job["hw"] = heights.get_width()
	_job["hh"] = heights.get_height()
	_job["step"] = step
	_job["x"] = 0
	_job["z"] = 0
	_job["height"] = control.get_height()
	_job["max_h"] = -100000.0


func _scan_rows(budget: int) -> void:
	var control: PackedByteArray = _job["control"]
	var heights: PackedByteArray = _job["heights"]
	var cw := int(_job["cw"])
	var ch := int(_job["ch"])
	var hw := int(_job["hw"])
	var hh := int(_job["hh"])
	var step := int(_job["step"])
	var spacing := float(_job["spacing"])
	var region_size := int(_job["region_size"])
	var loc: Vector2i = _job["loc"]
	var lower := bool(_job["lower"])
	var x := int(_job["x"])
	var z := int(_job["z"])
	var max_h := float(_job["max_h"])
	var used := 0
	while z < ch and used < budget:
		while x < cw and used < budget:
			var hoff := _height_offset(x, z, cw, ch, hw, hh)
			var h := heights.decode_float(hoff)
			if h > max_h:
				max_h = h
			var bits := control.decode_u32((z * cw + x) * 4) & 0xFFFFFFFF
			if (bits & 4) == 0 and ((bits >> 27) & 31) == _LAVA_BASE:
				var wx := (float(loc.x * region_size) + float(x)) * spacing
				var wz := (float(loc.y * region_size) + float(z)) * spacing
				var at := _place(heights, hw, hh, x, z, cw, ch, wx, wz, h, spacing)
				var heat := _molten(Vector2(wx, wz), 0.0)
				_keep(at, Vector2(wx, wz), heat)
				_paint_hits += 1
			x += step
			used += 1
		if x >= cw:
			x = 0
			z += step
	_job["x"] = x
	_job["z"] = z
	_job["max_h"] = max_h


func _queue_bowls() -> void:
	_bowls.clear()
	_bowl_i = 0
	for src in _jobs:
		if not bool(src["lower"]):
			continue
		var loc: Vector2i = src["loc"]
		if not _region_has_rim(loc):
			continue
		_bowls.append(src)


func _region_has_rim(loc: Vector2i) -> bool:
	var limit := _sea + 4.0
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var key := Vector2i(loc.x + dx, loc.y + dz)
			if not _max_h.has(key):
				continue
			if float(_max_h[key]) > limit:
				return true
	return false


func _bowl_budget() -> void:
	var start := Time.get_ticks_usec()
	while _stage == 1 and Time.get_ticks_usec() - start < 10000:
		if _bowl_i >= _bowls.size():
			_stage = 2
			_build_pool()
			_assign_near()
			return
		_scan_bowl(_bowls[_bowl_i])
		_bowl_i += 1


func _scan_bowl(src: Dictionary) -> void:
	var data = src["data"]
	var region = src["region"]
	var spacing := float(src["spacing"])
	var region_size := int(src["region_size"])
	var loc: Vector2i = src["loc"]
	var height_v = region.call("get_map", Terrain3DRegion.TYPE_HEIGHT)
	var control_v = region.call("get_map", Terrain3DRegion.TYPE_CONTROL)
	if height_v == null or control_v == null:
		return
	if not (height_v is Image) or not (control_v is Image):
		return
	var heights := height_v as Image
	var control := control_v as Image
	if heights.get_format() != Image.FORMAT_RF or control.get_format() != Image.FORMAT_RF:
		return
	var hb := heights.get_data()
	var cb := control.get_data()
	var cw := control.get_width()
	var ch := control.get_height()
	var hw := heights.get_width()
	var hh := heights.get_height()
	var step := maxi(1, int(round(16.0 / spacing)))
	var z := 0
	while z < ch:
		var x := 0
		while x < cw:
			var bits := cb.decode_u32((z * cw + x) * 4) & 0xFFFFFFFF
			var h := hb.decode_float(_height_offset(x, z, cw, ch, hw, hh))
			if (bits & 4) == 0 and ((bits >> 27) & 31) != _LAVA_BASE and h < _sea + 0.35:
				var rim := _image_rim(hb, hw, hh, x, z, cw, ch, spacing)
				if rim == 0:
					x += step
					continue
				var wx := (float(loc.x * region_size) + float(x)) * spacing
				var wz := (float(loc.y * region_size) + float(z)) * spacing
				if rim == 1 or _has_rim(data, wx, wz):
					var at := Vector3(wx, _sea + 2.6, wz)
					var heat := _molten(Vector2(wx, wz), 0.0)
					_keep(at, Vector2(wx, wz), heat)
					_bowl_hits += 1
			x += step
		z += step


# 1 when a higher ledge is on this region image, 0 when the ring stays low,
# -1 when the ring leaves the image and the neighbor regions still need a look.
func _image_rim(heights: PackedByteArray, hw: int, hh: int, x: int, z: int, cw: int, ch: int, spacing: float) -> int:
	var reaches: Array[float] = [12.0, 24.0]
	var left := false
	for dist in reaches:
		var pixels := maxi(1, int(round(dist / spacing)))
		for step in 8:
			var angle := float(step) * TAU / 8.0
			var sx := x + int(round(cos(angle) * float(pixels)))
			var sz := z + int(round(sin(angle) * float(pixels)))
			if sx < 0 or sz < 0 or sx >= cw or sz >= ch:
				left = true
				continue
			var ground := heights.decode_float(_height_offset(sx, sz, cw, ch, hw, hh))
			if ground > _sea + 4.0:
				return 1
	if left:
		return -1
	return 0


func _has_rim(data, wx: float, wz: float) -> bool:
	var reaches: Array[float] = [12.0, 24.0]
	for dist in reaches:
		for step in 8:
			var angle := float(step) * TAU / 8.0
			var sample := Vector3(wx + cos(angle) * dist, 0.0, wz + sin(angle) * dist)
			if not bool(data.has_regionp(sample)):
				continue
			var bits := int(data.get_control(sample)) & 0xFFFFFFFF
			if (bits & 4) != 0:
				continue
			if ((bits >> 27) & 31) == _LAVA_BASE:
				continue
			var ground := float(data.get_height(sample))
			if is_finite(ground) and ground > _sea + 4.0:
				return true
	return false


func _keep(at: Vector3, xz: Vector2, heat: float) -> void:
	if _cells.size() > _STORE_CAP and _cell < 96.0:
		_cells = _rebucket(_cells, _cell * 1.6)
		_cell *= 1.6
	var key := Vector3i(int(floor(at.x / _cell)), int(floor(at.y / _cell)), int(floor(at.z / _cell)))
	if _cells.has(key):
		var prev: Dictionary = _cells[key]
		if heat <= float(prev["heat"]):
			return
		_cells[key] = {"at": at, "xz": xz, "heat": heat}
		return
	if _cells.size() > _STORE_CAP:
		return
	_cells[key] = {"at": at, "xz": xz, "heat": heat}


func _rebucket(src: Dictionary, cell: float) -> Dictionary:
	var next := {}
	for key in src.keys():
		var item: Dictionary = src[key]
		var at: Vector3 = item["at"]
		var packed := Vector3i(int(floor(at.x / cell)), int(floor(at.y / cell)), int(floor(at.z / cell)))
		if next.has(packed):
			var prev: Dictionary = next[packed]
			if float(item["heat"]) <= float(prev["heat"]):
				continue
		next[packed] = item
	return next


func _build_pool() -> void:
	_spots.clear()
	_spot_xz.clear()
	for key in _cells.keys():
		var item: Dictionary = _cells[key]
		_spots.append(item["at"])
		_spot_xz.append(item["xz"])
	_cells.clear()
	var count := _POOL
	if OS.has_feature("web"):
		count = _POOL_WEB
	if count > _spots.size():
		count = _spots.size()
	for _i in count:
		var light := OmniLight3D.new()
		light.shadow_enabled = false
		light.light_bake_mode = Light3D.BAKE_DISABLED
		light.light_specular = 0.0
		light.distance_fade_enabled = true
		light.distance_fade_begin = 70.0
		light.distance_fade_length = 24.0
		light.omni_range = _SURFACE_RANGE
		light.omni_attenuation = 0.4
		light.light_energy = 4.0
		light.visible = false
		add_child(light)
		_lights.append(light)
		_bound.append(-1)


func _assign_near() -> void:
	if _lights.is_empty():
		return
	var focus := _focus_point()
	var near: Array[int] = []
	var reach := _NEAR * _NEAR
	for i in _spots.size():
		if _spots[i].distance_squared_to(focus) <= reach:
			near.append(i)
	if near.size() > _lights.size():
		near.sort_custom(func(a: int, b: int) -> bool:
			return _spots[a].distance_squared_to(focus) < _spots[b].distance_squared_to(focus)
		)
		near.resize(_lights.size())
	var wanted := {}
	for si in near:
		wanted[si] = true
	var free: Array[int] = []
	for li in _lights.size():
		var si := _bound[li]
		if si >= 0 and wanted.has(si):
			wanted.erase(si)
		else:
			_bound[li] = -1
			free.append(li)
	var cursor := 0
	for si in wanted.keys():
		if cursor >= free.size():
			break
		var li: int = free[cursor]
		cursor += 1
		var spot_i := int(si)
		_bound[li] = spot_i
		_lights[li].global_position = _spots[spot_i]
		_lights[li].visible = true
	for li in free:
		if _bound[li] < 0:
			_lights[li].visible = false


func _refresh(time_s: float, delta: float) -> void:
	# Range rides the room, not the vein. Writing omni_range every frame
	# rebuilds the Forward+ cluster grid for the whole pool.
	var range_target := _SURFACE_RANGE
	var atten_target := 0.4
	if _room < 0.999:
		range_target = lerpf(_CAVE_RANGE, _SURFACE_RANGE, _room)
		atten_target = lerpf(_CAVE_FALLOFF, 0.4, _room)
	for li in _lights.size():
		var si := _bound[li]
		if si < 0:
			continue
		var light := _lights[li]
		var heat := _molten(_spot_xz[si], time_s)
		var thrown := room_throw(heat)
		var target: Color = color_for_heat(heat)
		if _room >= 0.999:
			light.light_color = target
			light.light_energy = thrown.x
		else:
			# A hot vein crosses a light several times a second. Following it
			# made the cave strobe, so color and energy ease underground.
			var follow := 1.0
			if light.light_energy <= thrown.x * 2.5:
				follow = minf(delta * 1.6, 1.0)
			light.light_color = light.light_color.lerp(target, minf(delta * 1.6, 1.0))
			light.light_energy = lerpf(light.light_energy, thrown.x, follow)
		if absf(light.omni_range - range_target) > 0.5:
			light.omni_range = range_target
		if absf(light.omni_attenuation - atten_target) > 0.05:
			light.omni_attenuation = atten_target


# The chase camera dips through slopes. Lights follow the cart, so that dip
# does not drag the whole pool down into the pit.
func _focus_point() -> Vector3:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return global_position
	var node: Node = cam
	while node != null:
		if node is CharacterBody3D:
			return (node as Node3D).global_position
		node = node.get_parent()
	return cam.global_position


func _place(heights: PackedByteArray, hw: int, hh: int, x: int, z: int, cw: int, ch: int, wx: float, wz: float, h: float, spacing: float) -> Vector3:
	var slope := Vector2.ZERO
	if x + 1 < cw and x - 1 >= 0:
		slope.x = _sample_h(heights, hw, hh, x + 1, z, cw, ch) - _sample_h(heights, hw, hh, x - 1, z, cw, ch)
	if z + 1 < ch and z - 1 >= 0:
		slope.y = _sample_h(heights, hw, hh, x, z + 1, cw, ch) - _sample_h(heights, hw, hh, x, z - 1, cw, ch)
	if slope.length() > spacing * 3.0:
		var side := slope.normalized()
		return Vector3(wx - side.x * 1.8, h + 2.2, wz - side.y * 1.8)
	var surface_y := h
	if h < _sea + 0.35:
		surface_y = _sea
	return Vector3(wx, surface_y + 2.6, wz)


func _sample_h(heights: PackedByteArray, hw: int, hh: int, x: int, z: int, cw: int, ch: int) -> float:
	return heights.decode_float(_height_offset(x, z, cw, ch, hw, hh))


func _height_offset(x: int, z: int, cw: int, ch: int, hw: int, hh: int) -> int:
	var hx := x
	var hz := z
	if hw != cw and cw > 1:
		hx = int(float(x) * float(hw - 1) / float(cw - 1))
	if hh != ch and ch > 1:
		hz = int(float(z) * float(hh - 1) / float(ch - 1))
	hx = clampi(hx, 0, hw - 1)
	hz = clampi(hz, 0, hh - 1)
	return (hz * hw + hx) * 4


func _molten(pos: Vector2, time_s: float) -> float:
	var dir := (_flow + Vector2(0.0001, 0.0001)).normalized()
	var side := Vector2(-dir.y, dir.x)
	var bend := sin(side.dot(pos) * 0.006) * 0.16
	dir = (dir + side * bend).normalized()
	side = Vector2(-dir.y, dir.x)
	var along := dir.dot(pos)
	var across := side.dot(pos)
	var along_m := along - time_s * _speed
	var warp := _fbm(Vector2(along_m * 0.008, across * 0.022))
	var warp_b := _noise(Vector2(along_m * 0.015 + 11.0, across * 0.04))
	var cord := across * 0.055 + along_m * 0.01 + warp * 2.1
	var vein := pow(0.5 + 0.5 * sin(cord), 4.0)
	var feather := pow(0.5 + 0.5 * sin(cord * 2.15 + warp_b * 2.4), 2.2)
	feather *= _smooth(0.25, 0.7, warp_b)
	var thread := pow(0.5 + 0.5 * sin(cord * 4.6 + along_m * 0.02), 7.0)
	thread *= _smooth(0.45, 0.8, vein + feather * 0.35)
	var pool := _smooth(0.55, 0.9, warp) * vein
	return clampf(vein * 0.72 + feather * 0.38 + thread * 0.22 + pool * 0.28, 0.0, 1.0)


func _fbm(p: Vector2) -> float:
	var value := 0.0
	var weight := 0.5
	var sum := 0.0
	for _i in 1:
		value += _noise(p) * weight
		sum += weight
		var nx := (1.6 * p.x - 1.2 * p.y) * 1.85
		var ny := (1.2 * p.x + 1.6 * p.y) * 1.85
		p = Vector2(nx, ny)
		weight *= 0.5
	if sum <= 0.0001:
		return 0.0
	return value / sum


func _noise(p: Vector2) -> float:
	var x0 := int(floor(p.x))
	var y0 := int(floor(p.y))
	var fx := p.x - float(x0)
	var fy := p.y - float(y0)
	var ux := fx * fx * (3.0 - 2.0 * fx)
	var uy := fy * fy * (3.0 - 2.0 * fy)
	var a := _hash2(x0, y0)
	var b := _hash2(x0 + 1, y0)
	var c := _hash2(x0, y0 + 1)
	var d := _hash2(x0 + 1, y0 + 1)
	return lerpf(lerpf(a, b, ux), lerpf(c, d, ux), uy)


func _hash2(ix: int, iy: int) -> float:
	var qx := _mul_u32(ix & 0xFFFFFFFF, 1597334673)
	var qy := _mul_u32(iy & 0xFFFFFFFF, 3812015801)
	var n := _mul_u32(qx ^ qy, 1597334673)
	return float(n) / 4294967295.0


func _mul_u32(a: int, b: int) -> int:
	a = a & 0xFFFFFFFF
	b = b & 0xFFFFFFFF
	var a_lo := a & 0xFFFF
	var a_hi := (a >> 16) & 0xFFFF
	var b_lo := b & 0xFFFF
	var b_hi := (b >> 16) & 0xFFFF
	var lo := a_lo * b_lo
	var mid := a_hi * b_lo + a_lo * b_hi
	return (lo + ((mid & 0xFFFF) << 16)) & 0xFFFFFFFF


func _temperature(heat: float) -> Vector3:
	var color := Vector3(0.01, 0.007, 0.006)
	var t := _smooth(0.18, 0.96, heat)
	color = color.lerp(Vector3(0.11, 0.012, 0.006), _smooth(0.0, 0.22, t))
	color = color.lerp(Vector3(0.62, 0.03, 0.0), _smooth(0.12, 0.36, t))
	color = color.lerp(Vector3(1.0, 0.28, 0.015), _smooth(0.3, 0.55, t))
	color = color.lerp(Vector3(1.0, 0.72, 0.16), _smooth(0.5, 0.74, t))
	color = color.lerp(Vector3(1.0, 0.94, 0.72), _smooth(0.74, 0.96, t))
	return color


func _smooth(edge0: float, edge1: float, value: float) -> float:
	var span := edge1 - edge0
	if absf(span) < 0.00001:
		return 0.0
	var t := clampf((value - edge0) / span, 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)

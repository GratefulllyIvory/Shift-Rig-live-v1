@tool
extends Node3D
## Builds the Silicon Underground deck in the editor and at runtime.
## Generated meshes are cleared before a save so the text scene stays lean.

const CUBE := 12.0
const RISE := 24.0
const L1_TOP := 14.0
const L2_TOP := 38.0
const L3_TOP := 62.0
# Visual cap only. A few centimeters above the cubes stops the top-face flicker.
# The hex mesh has no collider. Ramp mouths use a separate floor at L2_TOP.
const HEX_Y := L2_TOP + 0.05
const HEX_R := 16.0
const L1_CENTER_Y := 8.0
const L2_CENTER_Y := 32.0
const L3_CENTER_Y := 56.0
const BORDER_UPPER_Y := 20.0
# One full turn is about 52 seconds. Yaw only, and only while playing.
# An editor tick would dirty the open scene every frame.
const DRAGON_YAW := 0.12
# Index ±12 is about twice the old ±6 ring. The wall cube stays 12 m.
const RING := 12
const GLASS_THICK := 0.42
const GLASS_Y := L1_TOP + 0.02 - GLASS_THICK * 0.5

var _built := false
var _dragon_yaw := 0.0
var _metal: ShaderMaterial
var _rune_card: ShaderMaterial
var _rune_plane: PlaneMesh
var _split_rune_cards := false
var _web_wells := PackedVector4Array()
var _web_well_colors := PackedVector3Array()
var _slab: ShaderMaterial
var _hex: ShaderMaterial
var _silver: ShaderMaterial
var _glass: ShaderMaterial
var _glass_wall: ShaderMaterial
var _strip: ShaderMaterial
var _rune_shader: Shader
var _beam_shader: Shader
var _hex_center := PackedVector2Array()
var _hex_rot := PackedFloat32Array()
var _notes := PackedStringArray()


func _ready() -> void:
	_build()
	_offer_test_cart()


func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	var dragon := get_node_or_null("Dragon/Dragon") as Node3D
	if dragon == null:
		return
	_dragon_yaw = wrapf(_dragon_yaw + DRAGON_YAW * delta, 0.0, TAU)
	dragon.rotation = Vector3(0.0, _dragon_yaw, 0.0)


# A saved cart camera next to this Terrain3D crashes the editor on open.
# Direct play spawns one cart at TestDrive after the deck exists. A match
# load already has its own carts, so this stays out of that path.
# _ready runs while the map is still setting up children, so the add waits.
# Terrain physics stays off until that cart camera exists. A tick with no
# target prints the clipmap error and then stops LOD updates.
func _offer_test_cart() -> void:
	if Engine.is_editor_hint():
		return
	_park_test_terrain()
	_spawn_test_cart.call_deferred()


func _park_test_terrain() -> void:
	var host := get_parent()
	if host == null:
		return
	var terrain := host.get_node_or_null("Terrain3D")
	if terrain == null:
		return
	terrain.set_physics_process(false)


func _spawn_test_cart() -> void:
	var host := get_parent() as Node3D
	if host == null or host.get_node_or_null("basecart") != null:
		return
	var session = get_tree().root.get_node_or_null("Match")
	if session != null and session.has_method("waiting_for_map") and bool(session.call("waiting_for_map")):
		return
	if session != null and session.has_method("driving_round") and bool(session.call("driving_round")):
		return
	var packed: PackedScene = load("res://RigBases/basecart.tscn") as PackedScene
	if packed == null:
		return
	var cart := packed.instantiate() as Node3D
	if cart == null:
		return
	cart.name = "basecart"
	var marker := host.get_node_or_null("TestDrive") as Node3D
	if marker != null:
		cart.position = marker.position
		cart.rotation = marker.rotation
	else:
		cart.position = Vector3(-18.01825, 14.392435, -106.326035)
	host.add_child(cart)
	_aim_test_terrain(host, cart)


func _aim_test_terrain(host: Node, cart: Node3D) -> void:
	var camera := cart.get_node_or_null("Camera3D") as Camera3D
	if camera == null:
		return
	if not camera.current:
		camera.current = true
	var terrain := host.get_node_or_null("Terrain3D")
	if terrain == null:
		return
	# Clipmap and collision follow the cart. The camera is the view target.
	# Clipmap is set first so set_camera will keep terrain physics running.
	terrain.set("collision_target", cart)
	terrain.set("clipmap_target", cart)
	if terrain.has_method("set_camera"):
		terrain.call("set_camera", camera)
	if terrain.has_method("snap"):
		terrain.call("snap")
	terrain.set_physics_process(true)


func _notification(what: int) -> void:
	if what == NOTIFICATION_EDITOR_PRE_SAVE:
		_built = false
		_wipe()
	elif what == NOTIFICATION_EDITOR_POST_SAVE:
		_build()


func audit() -> String:
	var tally := {"mesh": 0, "body": 0, "bad": 0, "empty": 0}
	_tally(self, tally)
	var head := "meshes %d bodies %d bad_layer %d empty_shapes %d" % [
		int(tally["mesh"]), int(tally["body"]), int(tally["bad"]), int(tally["empty"])
	]
	if _notes.is_empty():
		return head
	return head + "\n" + "\n".join(_notes)


func _build() -> void:
	if _built:
		return
	_built = true
	_wipe()
	_notes = PackedStringArray()
	_hex_center = PackedVector2Array()
	_hex_rot = PackedFloat32Array()
	_make_materials()
	var decks := _folder("Decks")
	var glass := _folder("Glass")
	var hexes := _folder("Hexes")
	var ramps := _folder("Ramps")
	var rails := _folder("Rails")
	_floors(decks, glass)
	_stage_glow()
	_hex_junctions(hexes, ramps, rails)
	_edge_ramps(ramps, rails)
	_sentinels(_folder("Sentinels"))
	_dragon(_folder("Dragon"))
	_art(_folder("Art"))
	_detach_owners(self)


func _wipe() -> void:
	var kids: Array = get_children()
	for node in kids:
		remove_child(node)
		node.free()


func _folder(label: String) -> Node3D:
	var folder := Node3D.new()
	folder.name = label
	add_child(folder)
	return folder


func _make_materials() -> void:
	_metal = ShaderMaterial.new()
	_metal.shader = load("res://maps/shaders/silicon_metal.gdshader")
	_rune_card = ShaderMaterial.new()
	_rune_card.shader = load("res://maps/shaders/silicon_rune_card.gdshader")
	_rune_card.set_shader_parameter("cover", 0.78)
	var method := RenderingServer.get_current_rendering_method()
	_split_rune_cards = OS.has_feature("web") or method == "gl_compatibility"
	_rune_plane = PlaneMesh.new()
	_rune_plane.orientation = PlaneMesh.FACE_Y
	_rune_plane.size = Vector2(CUBE * 0.78, CUBE * 0.78)
	_slab = ShaderMaterial.new()
	_slab.shader = load("res://maps/shaders/silicon_slab.gdshader")
	_hex = ShaderMaterial.new()
	_hex.shader = load("res://maps/shaders/silicon_hex.gdshader")
	_silver = ShaderMaterial.new()
	_silver.shader = load("res://maps/shaders/silicon_silver.gdshader")
	var glass_shader: Shader = load("res://maps/shaders/silicon_glass.gdshader")
	_glass = ShaderMaterial.new()
	_glass.shader = glass_shader
	_glass.render_priority = 2
	_glass.set_shader_parameter("alpha_face", 0.012)
	_glass.set_shader_parameter("alpha_rim", 0.08)
	_glass.set_shader_parameter("metal", 0.92)
	_glass_wall = ShaderMaterial.new()
	_glass_wall.shader = glass_shader
	_glass_wall.render_priority = 2
	_glass_wall.set_shader_parameter("alpha_face", 0.04)
	_glass_wall.set_shader_parameter("alpha_rim", 0.2)
	_glass_wall.set_shader_parameter("metal", 0.88)
	_strip = ShaderMaterial.new()
	_strip.shader = load("res://maps/shaders/silicon_neon_strip.gdshader")
	_strip.set_shader_parameter("strip_width", 0.55)
	_strip.set_shader_parameter("neon_color", Vector3(0.55, 0.96, 1.0))
	_rune_shader = load("res://maps/shaders/silicon_rune.gdshader")
	_beam_shader = load("res://maps/shaders/silicon_beam.gdshader")


func _floors(decks: Node3D, glass: Node3D) -> void:
	for i in range(-RING, RING + 1):
		for k in range(-RING, RING + 1):
			var ax := absi(i)
			var az := absi(k)
			var x := float(i) * CUBE
			var z := float(k) * CUBE
			if ax == RING or az == RING:
				# Thin pane at the deck, then one full cube above it.
				# The cube is the hedge that boxes the carts in.
				var lip := _pane(glass, Vector3(x, GLASS_Y, z), "GlassEdge")
				lip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				var wall := _cube(glass, Vector3(x, BORDER_UPPER_Y, z), CUBE, _glass_wall, "GlassBorder")
				wall.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				continue
			if (ax <= 1 and az <= 1) or _side_glass_cell(i, k):
				var pane := _pane(glass, Vector3(x, GLASS_Y, z), "Glass")
				pane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				continue
			if ax <= RING - 1 and az <= RING - 1:
				_cube(decks, Vector3(x, L1_CENTER_Y, z), CUBE, _metal, "Deck")
	for i in range(-5, 6):
		for k in range(-5, 6):
			var ax2 := absi(i)
			var az2 := absi(k)
			if ax2 > 5 or az2 > 5:
				continue
			if ax2 < 4 and az2 < 4:
				continue
			var x2 := float(i) * CUBE
			var z2 := float(k) * CUBE
			_cube(decks, Vector3(x2, L2_CENTER_Y, z2), CUBE, _metal, "Ring")
	for i2 in range(-1, 2):
		for k2 in range(-1, 2):
			_cube(decks, Vector3(float(i2) * CUBE, L3_CENTER_Y, float(k2) * CUBE), CUBE, _metal, "Crown")


# 2x2 panes on the middle of each lower side, two blocks in from the wall.
func _side_glass_cell(i: int, k: int) -> bool:
	if i >= -1 and i <= 0 and k >= 9 and k <= 10:
		return true
	if i >= 0 and i <= 1 and k <= -9 and k >= -10:
		return true
	if k >= -1 and k <= 0 and i >= 9 and i <= 10:
		return true
	if k >= 0 and k <= 1 and i <= -9 and i >= -10:
		return true
	return false


func _near_side_glass(x: float, z: float, margin: float) -> bool:
	var i := int(round(x / CUBE))
	var k := int(round(z / CUBE))
	for di in range(-2, 3):
		for dk in range(-2, 3):
			if not _side_glass_cell(i + di, k + dk):
				continue
			var dx := x - float(i + di) * CUBE
			var dz := z - float(k + dk) * CUBE
			if Vector2(dx, dz).length() <= CUBE * 0.5 + margin:
				return true
	return false


# Above the water, under the glass. Crystals sit around the lamp and do not cast.
func _stage_glow() -> void:
	_web_wells = PackedVector4Array()
	_web_well_colors = PackedVector3Array()
	_light_well(Vector3(0.0, 2.6, 0.0), Color(0.2, 1.0, 0.45), "Stage")
	_remember_well(Vector3(0.0, 2.6, 0.0), Color(0.2, 1.0, 0.45), 30.0)
	var cuts: Array[Vector3] = [
		Vector3(-6.0, 2.6, 114.0),
		Vector3(114.0, 2.6, -6.0),
		Vector3(6.0, 2.6, -114.0),
		Vector3(-114.0, 2.6, 6.0),
	]
	var neon: Array[Color] = [
		Color(1.0, 0.82, 0.16),
		Color(1.0, 0.32, 0.74),
		Color(1.0, 0.82, 0.16),
		Color(1.0, 0.32, 0.74),
	]
	for index in cuts.size():
		_light_well(cuts[index], neon[index], "Cut%d" % index)
		_remember_well(cuts[index], neon[index], 22.0)
	call_deferred("_paint_web_wells")


func _remember_well(origin: Vector3, color: Color, radius: float) -> void:
	_web_wells.append(Vector4(origin.x, origin.y, origin.z, radius))
	_web_well_colors.append(Vector3(color.r, color.g, color.b))


# The ocean mesh can only take a handful of lights in Compatibility, and that
# renderer has no HDR bloom. The glass wells stay dark there unless the water
# and the columns carry the color themselves.
func _paint_web_wells() -> void:
	if not _split_rune_cards or _web_wells.size() != 5:
		return
	var map := get_parent()
	if map == null:
		return
	var terrain := map.get_node_or_null("Terrain3D")
	if terrain == null:
		return
	var source = terrain.get("ocean_material")
	if not source is ShaderMaterial:
		return
	var mat := (source as ShaderMaterial).duplicate() as ShaderMaterial
	if mat == null:
		return
	mat.set_shader_parameter("well_data", _web_wells)
	mat.set_shader_parameter("well_color", _web_well_colors)
	mat.set_shader_parameter("well_glow", 1.45)
	terrain.set("ocean_material", mat)


func _light_well(origin: Vector3, color: Color, label: String) -> void:
	var light := OmniLight3D.new()
	light.name = label + "Glow"
	light.position = origin
	light.light_color = color
	light.light_energy = 84.0
	light.omni_range = 52.0
	light.omni_attenuation = 0.65
	light.shadow_enabled = false
	add_child(light)
	_stage_spots(origin, color, label)
	_stage_crystal(origin, color, label)
	_stage_shafts(origin, color, label)


func _stage_spots(origin: Vector3, color: Color, label: String) -> void:
	var down := SpotLight3D.new()
	down.name = label + "Down"
	down.position = origin
	down.light_color = color
	down.light_energy = 48.0
	down.spot_range = 16.0
	down.spot_angle = 58.0
	down.shadow_enabled = false
	add_child(down)
	_aim_spot(down, Vector3(origin.x, 0.2, origin.z))
	for index in 4:
		var ang := float(index) * TAU / 4.0 + 0.4
		var spot := SpotLight3D.new()
		spot.name = "%sBeam%d" % [label, index]
		spot.position = origin + Vector3(cos(ang) * 1.6, 0.2, sin(ang) * 1.6)
		spot.light_color = color.lightened(0.15)
		spot.light_energy = 36.0
		spot.spot_range = 22.0
		spot.spot_angle = 12.0
		spot.shadow_enabled = false
		add_child(spot)
		var top := origin + Vector3(cos(ang) * 4.5, 13.9, sin(ang) * 4.5)
		_aim_spot(spot, top)


func _aim_spot(spot: SpotLight3D, target: Vector3) -> void:
	var dir := target - spot.position
	if dir.length_squared() < 0.001:
		return
	dir = dir.normalized()
	var up := Vector3.UP
	if absf(dir.dot(Vector3.UP)) > 0.95:
		up = Vector3.RIGHT
	spot.basis = Basis.looking_at(dir, up)


func _stage_crystal(origin: Vector3, color: Color, label: String) -> void:
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var crystal_alpha := 0.42 if _split_rune_cards else 0.22
	var crystal_energy := 12.0 if _split_rune_cards else 6.0
	mat.albedo_color = Color(color.r, color.g, color.b, crystal_alpha)
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = crystal_energy
	mat.roughness = 0.02
	mat.metallic = 0.12
	for index in 3:
		var ang := float(index) * TAU / 3.0
		var pos := origin + Vector3(cos(ang) * 4.2, -0.4, sin(ang) * 4.2)
		var shard: EditableTetra = _tetra(self, pos, 3.6, mat, "%sCrystal%d" % [label, index])
		shard.rotation.y = -ang
		shard.scale = Vector3(1.15, 2.6, 1.15)
		shard.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var body := shard.get_node_or_null("Collision") as StaticBody3D
		if body != null:
			body.collision_layer = 0


func _stage_shafts(origin: Vector3, color: Color, label: String) -> void:
	var mat := ShaderMaterial.new()
	mat.shader = load("res://maps/shaders/silicon_shaft.gdshader")
	mat.set_shader_parameter("beam_color", color)
	if _split_rune_cards:
		mat.set_shader_parameter("gain", 1.85)
	for index in 5:
		var ang := float(index) * TAU / 5.0
		var beam := MeshInstance3D.new()
		beam.name = "%sShaft%d" % [label, index]
		var mesh := CylinderMesh.new()
		mesh.top_radius = 0.28
		mesh.bottom_radius = 1.35
		mesh.height = 14.0
		mesh.radial_segments = 10
		beam.mesh = mesh
		var lean := 0.0 if index == 0 else 0.1
		var radius := 0.0 if index == 0 else 2.4
		beam.position = origin + Vector3(cos(ang) * radius, 6.6, sin(ang) * radius)
		beam.rotation = Vector3(sin(ang) * lean, 0.0, -cos(ang) * lean)
		beam.material_override = mat
		beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(beam)


func _hex_junctions(hexes: Node3D, ramps: Node3D, rails: Node3D) -> void:
	var landings: Array[Vector2] = [
		Vector2(35.0, 35.0),
		Vector2(-35.0, 35.0),
		Vector2(35.0, -35.0),
		Vector2(-35.0, -35.0),
	]
	var apothem := HEX_R * cos(PI / 6.0)
	for landing in landings:
		var away := landing.normalized()
		var center := landing + away * apothem
		var face := atan2(landing.y - center.y, landing.x - center.x)
		var rot := face - PI / 6.0
		_hex_center.append(center)
		_hex_rot.append(rot)
		var points := PackedVector3Array()
		for corner in 6:
			var ang := rot + float(corner) * TAU / 6.0
			points.append(Vector3(center.x + cos(ang) * HEX_R, HEX_Y, center.y + sin(ang) * HEX_R))
		_polygon(hexes, points, 10.0, _hex, false, "Hex")
		_hex_entry(hexes, landing, away)
		var lamp := OmniLight3D.new()
		lamp.name = "HexLight%d" % (_hex_center.size() - 1)
		lamp.position = Vector3(center.x, HEX_Y + 1.4, center.y)
		lamp.light_color = Color(0.45, 0.95, 1.0)
		lamp.light_energy = 2.4
		lamp.omni_range = 20.0
		lamp.shadow_enabled = false
		hexes.add_child(lamp)
		var start_xz := landing - away * RISE
		var high := Vector3(start_xz.x, L3_TOP + 0.03, start_xz.y)
		var low := Vector3(landing.x, L2_TOP, landing.y)
		_ramp(ramps, rails, high, low, 8.0, "CrownRamp")
		_note_ramp(high, low)
	_hex.set_shader_parameter("centers", _hex_center)
	_hex.set_shader_parameter("rots", _hex_rot)


# Floor for the crown-ramp mouth only. The raised hex mesh stays visual.
# Local +Z points from the landing toward the level 2 cubes. The box top is L2_TOP.
# Landing (35, 35): into (0.707, 0, 0.707), side (0.707, 0, -0.707), top y 38.
func _hex_entry(parent: Node3D, landing: Vector2, away: Vector2) -> void:
	var into := Vector3(away.x, 0.0, away.y).normalized()
	var side := Vector3(into.z, 0.0, -into.x)
	var pad := StaticBody3D.new()
	pad.name = "HexRampPad"
	pad.collision_layer = 1
	pad.collision_mask = 0
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	var length := 13.0
	var thick := 0.4
	box.size = Vector3(16.5, thick, length)
	shape.shape = box
	pad.add_child(shape)
	pad.basis = Basis(side, Vector3.UP, into)
	pad.position = Vector3(landing.x, L2_TOP - thick * 0.5, landing.y) + into * 4.5
	parent.add_child(pad)


func _edge_ramps(ramps: Node3D, rails: Node3D) -> void:
	var pads: Array[Vector3] = [
		Vector3(0.0, L1_TOP, 18.0),
		Vector3(0.0, L2_TOP, 42.0),
		Vector3(0.0, L1_TOP, -18.0),
		Vector3(0.0, L2_TOP, -42.0),
		Vector3(18.0, L1_TOP, 0.0),
		Vector3(42.0, L2_TOP, 0.0),
		Vector3(-18.0, L1_TOP, 0.0),
		Vector3(-42.0, L2_TOP, 0.0),
	]
	for index in range(0, pads.size(), 2):
		_ramp(ramps, rails, pads[index], pads[index + 1], 10.0, "EdgeRamp")
		_note_ramp(pads[index], pads[index + 1])


func _note_ramp(a: Vector3, b: Vector3) -> void:
	var run := Vector2(b.x - a.x, b.z - a.z).length()
	var rise := absf(b.y - a.y)
	var angle := rad_to_deg(atan2(rise, run))
	_notes.append("ramp run %.2f rise %.2f angle %.2f" % [run, rise, angle])


func _sentinels(root: Node3D) -> void:
	var palette: Array[Color] = [
		Color(1.0, 0.84, 0.16),
		Color(0.28, 1.0, 0.42),
		Color(1.0, 0.32, 0.72),
	]
	var spots: Array[Vector3] = [
		Vector3(24.0, L1_TOP, 24.0),
		Vector3(-24.0, L1_TOP, 24.0),
		Vector3(24.0, L1_TOP, -24.0),
		Vector3(-24.0, L1_TOP, -24.0),
		Vector3(60.0, L2_TOP, 60.0),
		Vector3(-60.0, L2_TOP, 60.0),
		Vector3(60.0, L2_TOP, -60.0),
		Vector3(-60.0, L2_TOP, -60.0),
		Vector3(0.0, L3_TOP, 13.0),
		Vector3(0.0, L3_TOP, -13.0),
		Vector3(13.0, L3_TOP, 0.0),
		Vector3(-13.0, L3_TOP, 0.0),
	]
	for index in spots.size():
		var body: Color = palette[index % palette.size()]
		var beam := 8.0 + float(index % 4) * 2.0
		_sentinel(root, spots[index], index % 3, body, _sword_color(index), _sword_color(index + 1), beam, "Sentinel%d" % index)


func _sword_color(index: int) -> Color:
	var blades: Array[Color] = [
		Color(1.0, 0.28, 0.74),
		Color(1.0, 0.84, 0.16),
		Color(0.28, 1.0, 0.42),
	]
	var count := blades.size()
	var slot := index % count
	if slot < 0:
		slot += count
	return blades[slot]


func _sentinel(root: Node3D, pos: Vector3, style: int, body: Color, sword_a: Color, sword_b: Color, beam_len: float, label: String) -> void:
	var group := Node3D.new()
	group.name = label
	group.position = pos
	root.add_child(group)
	_face_horizontal(group, Vector3(-pos.x, 0.0, -pos.z))
	group.scale = Vector3(1.55, 1.55, 1.55)
	var suit := _rune(style, body, 4.2)
	_cube(group, Vector3(0.0, 0.7, 0.0), 1.5, suit, "Plinth")
	_sphere(group, Vector3(0.0, 2.15, 0.0), 1.2, suit, "Torso")
	var chest := _cube(group, Vector3(0.0, 2.2, -0.05), 0.95, suit, "Chest")
	chest.scale = Vector3(1.2, 1.35, 0.7)
	_cube(group, Vector3(0.0, 3.4, 0.0), 0.72, suit, "Head")
	var visor := _cube(group, Vector3(0.0, 3.42, -0.32), 0.24, _glow(body), "Visor")
	visor.scale = Vector3(2.2, 0.42, 0.3)
	_arm(group, Vector3(0.5, 2.75, 0.0), Vector3(1.0, 1.0, 0.0), body, sword_a, beam_len, style)
	_arm(group, Vector3(-0.5, 2.75, 0.0), Vector3(-1.0, 1.0, 0.0), body, sword_b, beam_len * 0.86, (style + 1) % 3)
	var light := OmniLight3D.new()
	light.name = "Aura"
	light.position = Vector3(0.0, 3.8, 0.0)
	light.light_color = body
	light.light_energy = 2.8
	light.omni_range = 12.0
	light.shadow_enabled = false
	group.add_child(light)


func _arm(group: Node3D, shoulder: Vector3, aim: Vector3, limb_color: Color, sword_color: Color, beam_len: float, style: int) -> void:
	var rig := Node3D.new()
	rig.name = "Arm"
	rig.position = shoulder
	var dir := aim.normalized()
	var z_axis := dir.cross(Vector3.FORWARD)
	if z_axis.length_squared() < 0.0001:
		z_axis = dir.cross(Vector3.UP)
	z_axis = z_axis.normalized()
	var y_axis := z_axis.cross(dir).normalized()
	rig.basis = Basis(dir, y_axis, z_axis)
	group.add_child(rig)
	var limb_mat := _rune(style, limb_color, 4.2)
	var limb := _cube(rig, Vector3(1.15, 0.0, 0.0), 1.0, limb_mat, "Limb")
	limb.scale = Vector3(2.3, 0.28, 0.28)
	var sword := _cube(rig, Vector3(3.5, 0.0, 0.0), 1.0, _glow(sword_color), "Sword")
	sword.scale = Vector3(2.4, 0.1, 0.08)
	_beam(rig, 4.7, beam_len, 0.11, sword_color, 5.2)
	_beam(rig, 4.7, beam_len, 0.032, sword_color.lightened(0.4), 8.0)


func _beam(rig: Node3D, along: float, length: float, thick: float, color: Color, energy: float) -> void:
	var beam := MeshInstance3D.new()
	beam.name = "Beam"
	var mesh := BoxMesh.new()
	mesh.size = Vector3(thick, length, thick)
	beam.mesh = mesh
	beam.position = Vector3(along + length * 0.5, 0.0, 0.0)
	beam.rotation.z = -PI * 0.5
	var mat := ShaderMaterial.new()
	mat.shader = _beam_shader
	mat.set_shader_parameter("beam_color", Vector3(color.r, color.g, color.b))
	mat.set_shader_parameter("energy", energy)
	mat.set_shader_parameter("half_length", length * 0.5)
	mat.set_shader_parameter("half_thick", thick * 0.5)
	beam.material_override = mat
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	rig.add_child(beam)


func _dragon(root: Node3D) -> void:
	var group := Node3D.new()
	group.name = "Dragon"
	group.position = Vector3(0.0, L1_TOP, 0.0)
	root.add_child(group)
	var glow := _rune(2, Color(0.22, 1.0, 0.4), 5.6)
	var tooth_mat := _glow(Color(1.0, 0.86, 0.16))
	var count := 18
	var samples: Array[Vector3] = []
	for index in count:
		var t := float(index) / float(count - 1)
		var ang := t * TAU * 1.7 - 0.35
		var radius := lerpf(4.8, 2.05, t)
		var y := lerpf(0.55, 8.4, t)
		var point := Vector3(cos(ang) * radius, y, sin(ang) * radius)
		samples.append(point)
		var body := lerpf(1.45, 0.72, t)
		_sphere(group, point, body, glow, "Coil")
		if index > 0 and index < count - 1:
			var spike := _tetra(group, point + Vector3(0.0, body * 0.72, 0.0), lerpf(0.48, 0.26, t), glow, "Spine")
			spike.rotation = Vector3(-0.55, ang, 0.0)
		if index % 4 == 2:
			var fin := _tetra(group, point + Vector3(cos(ang) * 0.15, body * 0.15, sin(ang) * 0.15), lerpf(0.7, 0.32, t), glow, "Fin")
			fin.rotation.y = ang
	var head: Vector3 = samples[count - 1]
	var prev: Vector3 = samples[count - 2]
	var aim := head - prev
	aim.y = maxf(aim.y, 0.05)
	if aim.length_squared() < 0.0001:
		aim = Vector3(1.0, 0.15, 0.0)
	aim = aim.normalized()
	var mouth := Node3D.new()
	mouth.name = "Mouth"
	mouth.position = head + Vector3(0.0, 0.15, 0.0)
	var x_axis := aim
	var z_axis := x_axis.cross(Vector3.UP)
	if z_axis.length_squared() < 0.0001:
		z_axis = x_axis.cross(Vector3.FORWARD)
	z_axis = z_axis.normalized()
	var y_axis := z_axis.cross(x_axis).normalized()
	mouth.basis = Basis(x_axis, y_axis, z_axis)
	group.add_child(mouth)
	var skull := _cube(mouth, Vector3(-0.15, 0.12, 0.0), 1.05, glow, "Skull")
	skull.scale = Vector3(0.85, 0.72, 0.9)
	var upper := _cube(mouth, Vector3(0.85, 0.34, 0.0), 0.5, glow, "UpperJaw")
	upper.scale = Vector3(2.3, 0.28, 1.15)
	var lower := _cube(mouth, Vector3(0.78, -0.22, 0.0), 0.5, glow, "LowerJaw")
	lower.scale = Vector3(2.05, 0.24, 1.0)
	for tooth in 4:
		var along := 0.42 + float(tooth) * 0.32
		var upper_tooth := _tetra(mouth, Vector3(along, 0.12, 0.0), 0.26, tooth_mat, "Tooth")
		upper_tooth.rotation = Vector3(PI, 0.15 * float(tooth), 0.0)
		var lower_tooth := _tetra(mouth, Vector3(along - 0.08, -0.06, 0.0), 0.22, tooth_mat, "Tooth")
		lower_tooth.rotation = Vector3(0.0, -0.15 * float(tooth), 0.0)
	var horn_a := _tetra(mouth, Vector3(-0.05, 0.85, 0.32), 0.7, glow, "Horn")
	horn_a.rotation = Vector3(-0.7, 0.3, 0.45)
	var horn_b := _tetra(mouth, Vector3(-0.05, 0.85, -0.32), 0.7, glow, "Horn")
	horn_b.rotation = Vector3(-0.7, -0.3, -0.45)
	var whisker_a := _cube(mouth, Vector3(0.7, 0.02, 0.42), 0.35, glow, "Whisker")
	whisker_a.scale = Vector3(0.16, 0.16, 3.2)
	whisker_a.rotation = Vector3(0.15, 0.4, -0.7)
	var whisker_b := _cube(mouth, Vector3(0.7, 0.02, -0.42), 0.35, glow, "Whisker")
	whisker_b.scale = Vector3(0.16, 0.16, 3.2)
	whisker_b.rotation = Vector3(0.15, -0.4, 0.7)
	var breath := Node3D.new()
	breath.name = "Breath"
	breath.position = Vector3(1.55, 0.04, 0.0)
	mouth.add_child(breath)
	_beam(breath, 0.12, 3.4, 0.62, Color(1.0, 0.38, 0.06), 3.6)
	_beam(breath, 0.2, 2.5, 0.28, Color(1.0, 0.78, 0.18), 5.4)
	_beam(breath, 0.18, 1.5, 0.1, Color(1.0, 0.95, 0.72), 4.2)
	var light := OmniLight3D.new()
	light.name = "DragonLight"
	light.position = Vector3(0.2, 0.8, 0.0)
	light.light_color = Color(0.22, 1.0, 0.4)
	light.light_energy = 3.6
	light.omni_range = 22.0
	light.shadow_enabled = false
	mouth.add_child(light)
	var flame := OmniLight3D.new()
	flame.name = "FlameLight"
	flame.position = Vector3(2.4, 0.05, 0.0)
	flame.light_color = Color(1.0, 0.46, 0.08)
	flame.light_energy = 2.4
	flame.omni_range = 9.0
	flame.shadow_enabled = false
	breath.add_child(flame)


func _art(root: Node3D) -> void:
	_monolith(root, Vector3(34.0, L1_TOP, 16.0), 0, Color(1.0, 0.86, 0.15), 7.5)
	_gateway(root, Vector3(-34.0, L1_TOP, 20.0), 1, Color(1.0, 0.35, 0.72))
	_ring_art(root, Vector3(26.0, L1_TOP, -32.0), 2, Color(0.35, 1.0, 0.5))
	_cluster(root, Vector3(-22.0, L1_TOP, -34.0), 0, Color(1.0, 0.78, 0.2), 0.0)
	_monolith(root, Vector3(-30.0, L1_TOP, 34.0), 2, Color(0.4, 1.0, 0.55), 5.5)
	_chevron(root, Vector3(28.0, L2_TOP, 56.0), 2, Color(1.0, 0.88, 0.2))
	_monolith(root, Vector3(-56.0, L2_TOP, 22.0), 1, Color(0.3, 1.0, 0.5), 6.5)
	_prism(root, Vector3(54.0, L2_TOP, -28.0), 0, Color(1.0, 0.38, 0.7))
	_cluster(root, Vector3(-48.0, L2_TOP, -50.0), 1, Color(0.45, 1.0, 0.55), 0.6)
	_inlay(root, Vector3(0.0, L3_TOP, 0.0), 2, Color(0.4, 1.0, 0.55), 8.0)
	_cluster(root, Vector3(8.0, L3_TOP, -8.0), 0, Color(1.0, 0.84, 0.2), 1.4)
	var occupied: Array[Vector2] = _lower_gallery(root)
	_garden(root, occupied)


func _lower_gallery(root: Node3D) -> Array[Vector2]:
	# Outer lower plaza, past the ramps and the center glass.
	var rng := RandomNumberGenerator.new()
	rng.seed = 41017
	var taken: Array[Vector2] = [
		Vector2(34.0, 16.0),
		Vector2(-34.0, 20.0),
		Vector2(26.0, -32.0),
		Vector2(-22.0, -34.0),
		Vector2(-30.0, 34.0),
	]
	# Kept off the returned list so the ring gardens can still use the spots.
	var reserved: Array[Vector2] = _ring_garden_spots()
	var made := 0
	var guard := 0
	while made < 40 and guard < 800:
		guard += 1
		var x := rng.randf_range(-118.0, 118.0)
		var z := rng.randf_range(-118.0, 118.0)
		if maxf(absf(x), absf(z)) < 58.0:
			continue
		if _near_side_glass(x, z, 6.0):
			continue
		if not _gallery_clear(taken, x, z, 16.0):
			continue
		if not _gallery_clear(reserved, x, z, 16.0):
			continue
		taken.append(Vector2(x, z))
		_gallery_piece(root, Vector3(x, L1_TOP, z), made, rng)
		made += 1
	_notes.append("lower gallery %d" % made)
	return taken


func _gallery_piece(root: Node3D, pos: Vector3, index: int, rng: RandomNumberGenerator) -> void:
	var style := index % 3
	var color := _gallery_color(index)
	var scale := rng.randf_range(0.84, 1.16)
	match index % 6:
		0:
			_monolith(root, pos, style, color, rng.randf_range(4.6, 8.0))
			_yaw_last(root, rng.randf() * TAU)
		1:
			_gateway(root, pos, style, color)
		2:
			_ring_art(root, pos, style, color)
			_yaw_last(root, rng.randf() * TAU)
		3:
			_cluster(root, pos, style, color, rng.randf_range(0.0, 1.3))
			_yaw_last(root, rng.randf() * TAU)
		4:
			_chevron(root, pos, style, color)
			_yaw_last(root, rng.randf() * TAU)
		_:
			_prism(root, pos, style, color)
			_yaw_last(root, rng.randf() * TAU)
	_scale_last(root, scale)


func _gallery_color(index: int) -> Color:
	match index % 6:
		0:
			return Color(1.0, 0.86, 0.16)
		1:
			return Color(1.0, 0.36, 0.72)
		2:
			return Color(0.36, 1.0, 0.52)
		3:
			return Color(1.0, 0.78, 0.22)
		4:
			return Color(1.0, 0.42, 0.68)
		_:
			return Color(0.42, 1.0, 0.58)


func _gallery_clear(taken: Array[Vector2], x: float, z: float, gap: float) -> bool:
	var spot := Vector2(x, z)
	for other in taken:
		var point := Vector2(other)
		if spot.distance_squared_to(point) < gap * gap:
			return false
	return true


func _yaw_last(root: Node3D, yaw: float) -> void:
	var group := root.get_child(root.get_child_count() - 1) as Node3D
	if group == null:
		return
	group.rotation.y = yaw


func _scale_last(root: Node3D, amount: float) -> void:
	var group := root.get_child(root.get_child_count() - 1) as Node3D
	if group == null:
		return
	group.scale = Vector3(amount, amount, amount)


func _monolith(root: Node3D, pos: Vector3, style: int, color: Color, tall: float) -> void:
	var group := _art_group(root, "Monolith", pos)
	var mat := _rune(style, color)
	var slab := _cube(group, Vector3(0.0, tall * 0.5, 0.0), 1.0, mat, "Stone")
	slab.scale = Vector3(1.4, tall, 0.45)
	_cube(group, Vector3(0.0, 0.15, 0.0), 2.2, mat, "Base")
	_rune_light(group, color, tall * 0.55, maxf(9.0, tall * 1.35))


func _gateway(root: Node3D, pos: Vector3, style: int, color: Color) -> void:
	var group := _art_group(root, "Gateway", pos)
	_face_horizontal(group, Vector3(-pos.x, 0.0, -pos.z))
	var mat := _rune(style, color)
	var left := _cube(group, Vector3(-1.6, 2.2, 0.0), 1.0, mat, "Post")
	left.scale = Vector3(0.45, 4.4, 0.45)
	var right := _cube(group, Vector3(1.6, 2.2, 0.0), 1.0, mat, "Post")
	right.scale = Vector3(0.45, 4.4, 0.45)
	var lintel := _cube(group, Vector3(0.0, 4.5, 0.0), 1.0, mat, "Lintel")
	lintel.scale = Vector3(4.0, 0.4, 0.5)
	_rune_light(group, color, 3.2, 12.0)


func _ring_art(root: Node3D, pos: Vector3, style: int, color: Color) -> void:
	var group := _art_group(root, "Ring", pos)
	var mat := _rune(style, color)
	for index in 8:
		var ang := float(index) * TAU / 8.0
		var point := Vector3(cos(ang) * 2.4, 1.6 + sin(ang * 2.0) * 0.35, sin(ang) * 2.4)
		var block := _cube(group, point, 0.7, mat, "Segment")
		_face_horizontal(block, Vector3(-point.x, 0.0, -point.z))
	_cube(group, Vector3(0.0, 0.2, 0.0), 1.4, mat, "Base")
	_rune_light(group, color, 2.2, 10.0)


func _cluster(root: Node3D, pos: Vector3, style: int, color: Color, lift: float) -> void:
	var group := _art_group(root, "Cluster", pos)
	var mat := _rune(style, color)
	_cube(group, Vector3(0.0, 0.4, 0.0), 1.6, mat, "Base")
	var offsets: Array[Vector3] = [
		Vector3(-0.7, 1.8 + lift, 0.2),
		Vector3(0.75, 2.4 + lift, -0.3),
		Vector3(0.1, 3.3 + lift, 0.45),
		Vector3(-0.2, 4.1 + lift, -0.15),
	]
	var spans: Array[float] = [0.9, 0.7, 0.55, 0.4]
	for index in offsets.size():
		var block := _cube(group, offsets[index], spans[index], mat, "Float")
		block.rotation = Vector3(0.3 * float(index), 0.5 * float(index), 0.15)
	_rune_light(group, color, 2.8 + lift, 10.0)


func _chevron(root: Node3D, pos: Vector3, style: int, color: Color) -> void:
	var group := _art_group(root, "Chevron", pos)
	var mat := _rune(style, color)
	var slab := _cube(group, Vector3(0.0, 1.3, 0.0), 1.0, mat, "Slab")
	slab.scale = Vector3(3.2, 2.4, 0.35)
	slab.rotation.y = 0.4
	_cube(group, Vector3(0.0, 0.2, 0.0), 1.8, mat, "Base")
	_rune_light(group, color, 1.8, 9.0)


func _prism(root: Node3D, pos: Vector3, style: int, color: Color) -> void:
	var group := _art_group(root, "Prism", pos)
	var mat := _rune(style, color)
	var body := _tetra(group, Vector3(0.0, 1.8, 0.0), 2.2, mat, "Prism")
	body.rotation.y = 0.6
	_cube(group, Vector3(0.0, 0.25, 0.0), 1.7, mat, "Base")
	_rune_light(group, color, 2.2, 10.0)


func _inlay(root: Node3D, pos: Vector3, style: int, color: Color, wide: float) -> void:
	var group := _art_group(root, "Inlay", pos)
	var mat := _rune(style, color)
	var plate := _cube(group, Vector3(0.0, 0.04, 0.0), 1.0, mat, "Plate")
	plate.scale = Vector3(wide, 0.06, wide)
	# The crown inlay was a raised plate. Seat its top on the deck and
	# drop its collision so carts roll across the middle of the top.
	if pos.y > L2_TOP:
		plate.position.y = -0.015
		var plate_body := plate.get_node_or_null("Collision") as StaticBody3D
		if plate_body != null:
			plate_body.collision_layer = 0
	_rune_light(group, color, 1.2, maxf(7.0, wide))


# Garden pieces stay axis-aligned. The corners and radii carry the pose,
# and a piece is never more than four editable shapes tall.
func _garden(root: Node3D, occupied: Array[Vector2]) -> void:
	var taken: Array[Vector2] = []
	taken.append_array(occupied)
	var blocked: Array[Vector2] = [
		Vector2(24.0, 24.0), Vector2(-24.0, 24.0), Vector2(24.0, -24.0), Vector2(-24.0, -24.0),
		Vector2(6.0, 0.0), Vector2(-3.0, 5.196152), Vector2(-3.0, -5.196152),
		Vector2(0.0, 60.0), Vector2(60.0, 0.0), Vector2(0.0, -60.0),
		Vector2(14.142136, 14.142136), Vector2(-14.142136, 14.142136), Vector2(-14.142136, -14.142136),
		Vector2(-18.02, -106.33),
		Vector2(28.0, 56.0), Vector2(-56.0, 22.0), Vector2(54.0, -28.0), Vector2(-48.0, -50.0),
		Vector2(60.0, 60.0), Vector2(-60.0, 60.0), Vector2(60.0, -60.0), Vector2(-60.0, -60.0),
		Vector2(0.0, 0.0), Vector2(8.0, -8.0),
		Vector2(0.0, 13.0), Vector2(0.0, -13.0), Vector2(13.0, 0.0), Vector2(-13.0, 0.0),
	]
	for spot in blocked:
		taken.append(spot)
	var rng := RandomNumberGenerator.new()
	rng.seed = 77241
	var base_made := _garden_scatter(root, taken, rng, 1, 20, 12.0, 1.0)
	_notes.append("garden base %d" % base_made)
	var ring_spots: Array[Vector2] = _ring_garden_spots()
	var ring_made := _garden_fixed(root, taken, rng, 2, ring_spots, 8.0, 0.82, 20)
	_notes.append("garden ring %d" % ring_made)
	var crown_spots: Array[Vector2] = [
		Vector2(11.0, 6.0),
		Vector2(-11.0, 6.0),
		Vector2(-11.0, -8.0),
		Vector2(14.0, -12.0),
		Vector2(6.0, 13.0),
	]
	var crown_made := _garden_fixed(root, taken, rng, 3, crown_spots, 6.0, 0.55, 25)
	_notes.append("garden crown %d" % crown_made)


func _garden_scatter(root: Node3D, taken: Array[Vector2], rng: RandomNumberGenerator, level: int, count: int, gap: float, unit: float) -> int:
	var made := 0
	var guard := 0
	while made < count and guard < 4000:
		guard += 1
		var x := rng.randf_range(-126.0, 126.0)
		var z := rng.randf_range(-126.0, 126.0)
		if not _garden_spot_ok(level, x, z, taken, gap):
			continue
		taken.append(Vector2(x, z))
		_garden_piece(root, _garden_pos(level, x, z), made, rng, unit)
		made += 1
	return made


func _garden_fixed(root: Node3D, taken: Array[Vector2], rng: RandomNumberGenerator, level: int, spots: Array[Vector2], gap: float, unit: float, index_from: int) -> int:
	var made := 0
	for spot in spots:
		var point := Vector2(spot)
		if not _garden_spot_ok(level, point.x, point.y, taken, gap):
			continue
		taken.append(point)
		_garden_piece(root, _garden_pos(level, point.x, point.y), index_from + made, rng, unit)
		made += 1
	return made


func _ring_garden_spots() -> Array[Vector2]:
	var spots: Array[Vector2] = [
		Vector2(-22.0, 56.0),
		Vector2(20.0, -56.0),
		Vector2(56.0, 20.0),
		Vector2(-56.0, -16.0),
		Vector2(8.0, 60.0),
	]
	return spots


func _garden_pos(level: int, x: float, z: float) -> Vector3:
	var y := L1_TOP
	if level == 2:
		y = L2_TOP
	elif level == 3:
		y = L3_TOP
	return Vector3(x, y, z)


func _garden_spot_ok(level: int, x: float, z: float, taken: Array[Vector2], gap: float) -> bool:
	if not _garden_on_deck(level, x, z):
		return false
	if level == 1 and not _garden_clear_of_glass(x, z, 3.6):
		return false
	if level == 1 and (absf(x) > 132.0 or absf(z) > 132.0):
		return false
	if level == 1 and not _gallery_clear(_ring_garden_spots(), x, z, 12.0):
		return false
	if level == 2 and _in_any_hex(Vector2(x, z)):
		return false
	if level != 3 and _garden_on_ramp(level, x, z):
		return false
	return _gallery_clear(taken, x, z, gap)


func _garden_on_deck(level: int, x: float, z: float) -> bool:
	var i := int(round(x / CUBE))
	var k := int(round(z / CUBE))
	if absf(x - float(i) * CUBE) > CUBE * 0.5:
		return false
	if absf(z - float(k) * CUBE) > CUBE * 0.5:
		return false
	if level == 1:
		if absi(i) >= RING or absi(k) >= RING:
			return false
		if absi(i) <= 1 and absi(k) <= 1:
			return false
		if _side_glass_cell(i, k):
			return false
		return true
	if level == 2:
		if absi(i) > 5 or absi(k) > 5:
			return false
		return absi(i) >= 4 or absi(k) >= 4
	return absi(i) <= 1 and absi(k) <= 1


func _garden_clear_of_glass(x: float, z: float, margin: float) -> bool:
	var dx := maxf(absf(x) - 18.0, 0.0)
	var dz := maxf(absf(z) - 18.0, 0.0)
	if dx <= 0.0 and dz <= 0.0:
		return false
	if _near_side_glass(x, z, margin):
		return false
	if dx > 0.0 and dz > 0.0:
		return Vector2(dx, dz).length() >= margin
	return maxf(dx, dz) >= margin


func _garden_on_ramp(level: int, x: float, z: float) -> bool:
	var axial := 9.0
	var reach := 48.0
	if level == 2:
		axial = 14.0
		reach = 52.0
	if absf(x) < axial and absf(z) > 16.0 and absf(z) < reach:
		return true
	if absf(z) < axial and absf(x) > 16.0 and absf(x) < reach:
		return true
	return false


func _garden_piece(root: Node3D, pos: Vector3, index: int, rng: RandomNumberGenerator, unit: float) -> void:
	var group := _art_group(root, "Garden%d" % (index + 1), pos)
	var color := _gallery_color(index + 1)
	var mat := _rune(index % 3, color, 4.0)
	var sway := rng.randf_range(0.86, 1.14)
	match index % 10:
		0:
			_garden_slab(group, mat, rng, unit * sway)
		1:
			_garden_stele(group, mat, rng, unit * sway)
		2:
			_garden_boulder(group, mat, rng, unit * sway)
		3:
			_garden_cairn(group, mat, rng, unit * sway)
		4:
			_garden_lens(group, mat, rng, unit * sway)
		5:
			_garden_cantilever(group, mat, rng, unit * sway)
		6:
			_garden_shard(group, mat, rng, unit * sway)
		7:
			_garden_pod(group, mat, rng, unit * sway)
		8:
			_garden_totem(group, mat, rng, unit * sway)
		_:
			_garden_relic(group, mat, rng, unit * sway)
	_rune_light(group, color, 2.2 * unit + 0.4, maxf(6.0, 8.0 * unit))


func _garden_slab(group: Node3D, mat: Material, rng: RandomNumberGenerator, unit: float) -> void:
	var lean := rng.randf_range(0.85, 1.25) * unit
	_morphed_box(group, Vector3.ZERO, mat, "Slab", 0.16 * unit, 1.35 * unit, 0.12 * unit, 1.05 * unit, 3.5 * unit, Vector3(lean, 0.0, rng.randf_range(-0.2, 0.2) * unit), 0.0, 0.85 * unit)


func _garden_stele(group: Node3D, mat: Material, rng: RandomNumberGenerator, unit: float) -> void:
	_morphed_box(group, Vector3.ZERO, mat, "Stele", 0.95 * unit, 0.8 * unit, 0.18 * unit, 0.26 * unit, 3.9 * unit, Vector3(rng.randf_range(-0.2, 0.35) * unit, 0.0, rng.randf_range(-0.15, 0.15) * unit), 0.08 * unit, 0.7 * unit)


func _garden_boulder(group: Node3D, mat: Material, rng: RandomNumberGenerator, unit: float) -> void:
	var bulk := rng.randf_range(0.9, 1.2)
	_morphed_box(group, Vector3.ZERO, mat, "Boulder", 1.05 * unit * bulk, 0.95 * unit * bulk, 0.85 * unit, 1.15 * unit, 1.9 * unit, Vector3(rng.randf_range(-0.25, 0.4) * unit, 0.15 * unit, rng.randf_range(-0.3, 0.3) * unit), 0.48 * unit, 0.35 * unit)


func _garden_cairn(group: Node3D, mat: Material, rng: RandomNumberGenerator, unit: float) -> void:
	var base := _morphed_box(group, Vector3.ZERO, mat, "Plinth", 1.45 * unit, 1.2 * unit, 1.15 * unit, 1.05 * unit, 0.7 * unit, Vector3(rng.randf_range(-0.15, 0.2) * unit, 0.0, 0.1 * unit), 0.12 * unit, 0.0)
	_morphed_box(group, Vector3(rng.randf_range(-0.25, 0.45) * unit, _top_of(base) - 0.03, rng.randf_range(-0.2, 0.25) * unit), mat, "Cap", 0.55 * unit, 0.7 * unit, 0.28 * unit, 0.34 * unit, 1.45 * unit, Vector3(0.35 * unit, 0.2 * unit, -0.15 * unit), 0.16 * unit, 0.4 * unit)


func _garden_lens(group: Node3D, mat: Material, rng: RandomNumberGenerator, unit: float) -> void:
	var dish := _morphed_box(group, Vector3.ZERO, mat, "Dish", 1.5 * unit, 1.15 * unit, 1.25 * unit, 0.9 * unit, 0.32 * unit, Vector3(0.1 * unit, 0.0, -0.08 * unit), 0.1 * unit, 0.0)
	_morphed_sphere(group, Vector3(rng.randf_range(-0.15, 0.2) * unit, _top_of(dish) - 0.04, 0.05 * unit), mat, "Lens", 0.55 * unit, 1.15 * unit, 0.4)


func _garden_cantilever(group: Node3D, mat: Material, rng: RandomNumberGenerator, unit: float) -> void:
	var y := 0.0
	var shift := 0.0
	var widths: Array[float] = [1.25, 0.95, 0.62]
	for index in widths.size():
		shift += rng.randf_range(0.28, 0.48) * unit
		var wide: float = widths[index] * unit
		var block := _morphed_box(group, Vector3(shift * 0.35, y, rng.randf_range(-0.08, 0.08) * unit), mat, "Step", wide, wide * 0.8, wide * 0.72, wide * 0.55, 0.95 * unit, Vector3(shift * 0.25, 0.05 * unit, 0.0), 0.06 * unit, 0.15 * unit)
		y = _top_of(block) - 0.03


func _garden_shard(group: Node3D, mat: Material, rng: RandomNumberGenerator, unit: float) -> void:
	var spread := 1.35 * unit
	var wedge := _morphed_tetra(group, Vector3.ZERO, mat, "Wedge", Vector3(spread, 0.04, rng.randf_range(-0.2, 0.3) * unit), Vector3(-0.55 * spread, 0.05, spread * 0.85), Vector3(-0.35 * spread, 0.04, -spread * 0.7), Vector3(rng.randf_range(-0.2, 0.45) * unit, 0.72 * unit, 0.15 * unit))
	_morphed_tetra(group, Vector3(0.15 * unit, _top_of(wedge) - 0.04, 0.0), mat, "Needle", Vector3(0.28 * unit, 0.04, 0.22 * unit), Vector3(-0.34 * unit, 0.04, 0.16 * unit), Vector3(0.05 * unit, 0.05, -0.32 * unit), Vector3(rng.randf_range(0.1, 0.55) * unit, 2.5 * unit, rng.randf_range(-0.2, 0.25) * unit))


func _garden_pod(group: Node3D, mat: Material, rng: RandomNumberGenerator, unit: float) -> void:
	_morphed_sphere(group, Vector3.ZERO, mat, "Pod", rng.randf_range(1.35, 1.9) * unit, rng.randf_range(0.85, 1.25) * unit, 0.55)


func _garden_totem(group: Node3D, mat: Material, rng: RandomNumberGenerator, unit: float) -> void:
	var y := 0.0
	var widths: Array[float] = [1.15, 0.86, 0.58, 0.36]
	for index in widths.size():
		var wide: float = widths[index] * unit
		var side := 1.0 if index % 2 == 0 else -1.0
		var block := _morphed_box(group, Vector3(side * 0.12 * unit, y, side * -0.06 * unit), mat, "Drum", wide, wide * 0.92, wide * 0.7, wide * 0.62, 0.82 * unit, Vector3(side * 0.42 * unit, rng.randf_range(0.0, 0.18) * unit, side * 0.08 * unit), 0.05 * unit, 0.22 * unit)
		y = _top_of(block) - 0.02


func _garden_relic(group: Node3D, mat: Material, rng: RandomNumberGenerator, unit: float) -> void:
	var wedge := _morphed_tetra(group, Vector3.ZERO, mat, "Root", Vector3(1.2 * unit, 0.04, 0.35 * unit), Vector3(-0.9 * unit, 0.05, 0.8 * unit), Vector3(-0.2 * unit, 0.04, -1.05 * unit), Vector3(0.4 * unit, 0.55 * unit, 0.1 * unit))
	var belly := _morphed_box(group, Vector3(rng.randf_range(-0.1, 0.35) * unit, _top_of(wedge) - 0.03, 0.0), mat, "Belly", 0.7 * unit, 0.55 * unit, 0.95 * unit, 0.4 * unit, 1.05 * unit, Vector3(0.2 * unit, 0.12 * unit, -0.18 * unit), 0.28 * unit, 0.2 * unit)
	_morphed_sphere(group, Vector3(0.1 * unit, _top_of(belly) - 0.05, 0.08 * unit), mat, "Bud", 0.42 * unit, 0.62 * unit, 0.35)


func _morphed_box(parent: Node3D, at: Vector3, mat: Material, label: String, low_x: float, low_z: float, high_x: float, high_z: float, height: float, shift: Vector3, bulge: float, peak: float) -> EditableBox:
	var box := _cube(parent, at, 1.0, mat, label)
	var y0 := 0.04
	var y1 := maxf(height, y0 + 0.2)
	var next := PackedVector3Array()
	next.resize(8)
	next[0] = Vector3(-low_x, y0, -low_z)
	next[1] = Vector3(low_x, y0, -low_z)
	next[4] = Vector3(-low_x, y0, low_z)
	next[5] = Vector3(low_x, y0, low_z)
	next[2] = Vector3(-high_x + shift.x, y1, -high_z + shift.z)
	next[3] = Vector3(high_x + shift.x, y1 + shift.y, -high_z + shift.z)
	next[6] = Vector3(-high_x + shift.x * 0.65, y1, high_z + shift.z)
	var crown := Vector3(high_x + shift.x, y1 + peak, high_z + shift.z * 0.5)
	next[7] = crown
	box.corners = next
	if bulge > 0.001:
		var lifts := PackedFloat32Array()
		lifts.resize(24)
		lifts.fill(0.0)
		for face in 6:
			for slot in 4:
				lifts[face * 4 + slot] = bulge
		box.face_lifts = lifts
	_park(box)
	return box


func _morphed_tetra(parent: Node3D, at: Vector3, mat: Material, label: String, a: Vector3, b: Vector3, c: Vector3, apex: Vector3) -> EditableTetra:
	var wedge := _tetra(parent, at, 1.0, mat, label)
	var next := PackedVector3Array()
	next.append(a)
	next.append(b)
	next.append(c)
	next.append(apex)
	wedge.corners = next
	_park(wedge)
	return wedge


func _morphed_sphere(parent: Node3D, at: Vector3, mat: Material, label: String, tall: float, wide: float, lump: float) -> EditableSphere:
	var ball := _sphere(parent, at, 1.0, mat, label)
	var radii := ball.radii.duplicate()
	for index in radii.size():
		var wave := 0.5 + 0.5 * sin(float(index) * 1.7 + tall * 3.0)
		radii[index] = wide * (1.0 - lump + lump * 2.0 * wave)
	if radii.size() > 5:
		radii[2] = tall
		radii[3] = wide * 0.42
		radii[0] = wide * (1.0 + lump * 0.65)
		radii[1] = wide * (1.0 - lump * 0.35)
		radii[4] = wide * (1.0 + lump * 0.2)
		radii[5] = wide * (0.75 + lump * 0.15)
	ball.radii = radii
	_park(ball)
	return ball


func _park(shape: MeshInstance3D) -> void:
	if shape.mesh == null:
		return
	var aabb := shape.mesh.get_aabb()
	if aabb.position.y < 0.02:
		shape.position.y += 0.02 - aabb.position.y


func _top_of(shape: MeshInstance3D) -> float:
	if shape.mesh == null:
		return shape.position.y
	var aabb := shape.mesh.get_aabb()
	return shape.position.y + aabb.position.y + aabb.size.y


func _face_horizontal(node: Node3D, direction: Vector3) -> void:
	var flat := Vector3(direction.x, 0.0, direction.z)
	if flat.length_squared() < 0.0001:
		return
	flat = flat.normalized()
	var z_axis := -flat
	var x_axis := Vector3.UP.cross(z_axis).normalized()
	var y_axis := z_axis.cross(x_axis).normalized()
	node.basis = Basis(x_axis, y_axis, z_axis)


func _art_group(root: Node3D, label: String, pos: Vector3) -> Node3D:
	var group := Node3D.new()
	group.name = label
	group.position = pos
	root.add_child(group)
	return group


func _rune(style: int, color: Color, energy: float = 3.6) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = _rune_shader
	mat.set_shader_parameter("style", style)
	mat.set_shader_parameter("rune_color", color)
	mat.set_shader_parameter("energy", energy)
	return mat


func _rune_light(group: Node3D, color: Color, height: float, radius: float) -> void:
	var light := OmniLight3D.new()
	light.name = "RuneLight"
	light.position = Vector3(0.0, height, 0.0)
	light.light_color = color
	light.light_energy = 2.0
	light.omni_range = radius
	light.shadow_enabled = false
	group.add_child(light)


func _glow(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = color
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = 3.4
	mat.roughness = 0.22
	return mat


func _ramp(ramps: Node3D, rails: Node3D, a: Vector3, b: Vector3, width: float, label: String) -> void:
	_line(ramps, a, b, width, 0.8, _slab, true, label)
	var flat := Vector3(b.x - a.x, 0.0, b.z - a.z)
	var side := Vector3.UP.cross(flat)
	if side.length_squared() < 0.001:
		side = Vector3.RIGHT
	side = side.normalized()
	var half := side * (width * 0.5 + 0.15)
	var lift := Vector3(0.0, 1.12, 0.0)
	var crest := Vector3(0.0, 0.05, 0.0)
	_line(rails, a + half + lift, b + half + lift, 0.14, 1.12, _silver, true, label + "Rail")
	_line(rails, a - half + lift, b - half + lift, 0.14, 1.12, _silver, true, label + "Rail")
	_line(rails, a + half + lift + crest, b + half + lift + crest, 0.55, 0.06, _strip, false, label + "RailNeon")
	_line(rails, a - half + lift + crest, b - half + lift + crest, 0.55, 0.06, _strip, false, label + "RailNeon")
	_line(ramps, a + crest, b + crest, 0.55, 0.06, _strip, false, label + "Neon")


func _line(parent: Node3D, a: Vector3, b: Vector3, width: float, height: float, mat: Material, solid: bool, label: String) -> void:
	var points := PackedVector3Array()
	points.append(a)
	points.append(b)
	_path(parent, points, width, height, mat, solid, false, label)


func _polygon(parent: Node3D, points: PackedVector3Array, height: float, mat: Material, solid: bool, label: String) -> void:
	_path(parent, points, 0.0, height, mat, solid, true, label)


func _path(parent: Node3D, points: PackedVector3Array, width: float, height: float, mat: Material, solid: bool, filled: bool, label: String) -> void:
	var shape := Goshape.new()
	shape.name = label
	var curve := GoCurve3D.new()
	for point in points:
		curve.add_point(point)
	shape.curve = curve
	var options := PathOptions.new()
	options.flatten = false
	options.twist = false
	options.line = 0.0 if filled else width
	options.interpolate = 1
	shape.path_options = options
	var cap: CapShaper = CapFlatShaper.new() if filled else CapLineShaper.new()
	cap.material = mat
	cap.build_collider = solid
	cap.collision_layer = 1
	cap.enabled = true
	var wall := WallBevelShaper.new()
	wall.height = height
	wall.bevel = 0.0
	wall.taper = 0.0
	wall.material = mat
	wall.build_collider = solid
	wall.collision_layer = 1
	wall.enabled = true
	var block := BlockShaper.new()
	block.cap_shaper = cap
	block.wall_shaper = wall
	block.collider_type = BlockShaper.ColliderType.Simple if solid else BlockShaper.ColliderType.None
	shape.shaper = block
	parent.add_child(shape)
	_force_build(shape)


func _force_build(shape: Goshape) -> void:
	if shape.shaper == null or shape.curve == null or shape.curve.point_count < 2:
		_notes.append(str(shape.name) + " skipped")
		return
	var data := GoshapeBuildData.new()
	data.parent = shape
	data.path = shape.get_path_data()
	data.rebuild = true
	var jobs: Array[GoshapeJob] = shape.shaper.get_build_jobs(data)
	jobs.sort_custom(func(a: GoshapeJob, b: GoshapeJob) -> bool:
		return a.order < b.order
	)
	for job in jobs:
		job.callable.call(job.data)


func _pane(parent: Node3D, pos: Vector3, label: String) -> EditableBox:
	var pane := _cube(parent, pos, CUBE, _glass, label)
	pane.scale.y = GLASS_THICK / CUBE
	return pane


func _cube(parent: Node3D, pos: Vector3, span: float, mat: Material, label: String) -> EditableBox:
	var box := EditableBox.new()
	box.span = span
	box.material_override = mat
	box.position = pos
	parent.add_child(box)
	box.name = label
	_arm_body(box)
	if mat == _metal and _rune_square(pos):
		_rune_card_on(box, span, pos)
	return box


# Deck, ring, and crown share one grid. Even ix + iz gets the print.
func _rune_square(origin: Vector3) -> bool:
	var ix := int(round(origin.x / CUBE))
	var iz := int(round(origin.z / CUBE))
	return posmod(ix + iz, 2) == 0


# Print sits just above the cube. The mesh has no body, so the deck stays the drive surface.
func _rune_card_on(box: EditableBox, span: float, origin: Vector3) -> void:
	var card := MeshInstance3D.new()
	card.name = "RuneCard"
	card.mesh = _rune_plane
	card.position = Vector3(0.0, span * 0.5 + 0.04, 0.0)
	card.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if _split_rune_cards:
		var mat := _rune_card.duplicate() as ShaderMaterial
		mat.set_shader_parameter("card_center", origin)
		mat.set_shader_parameter("card_on", 1.0)
		card.material_override = mat
	else:
		card.material_override = _rune_card
	box.add_child(card)
	if not _split_rune_cards:
		card.set_instance_shader_parameter("block_center", origin)
		card.set_instance_shader_parameter("forced", 1.0)


func _sphere(parent: Node3D, pos: Vector3, span: float, mat: Material, label: String) -> EditableSphere:
	var ball := EditableSphere.new()
	ball.span = span
	ball.material_override = mat
	ball.position = pos
	parent.add_child(ball)
	ball.name = label
	_arm_body(ball)
	return ball


func _tetra(parent: Node3D, pos: Vector3, span: float, mat: Material, label: String) -> EditableTetra:
	var wedge := EditableTetra.new()
	wedge.span = span
	wedge.material_override = mat
	wedge.position = pos
	parent.add_child(wedge)
	wedge.name = label
	_arm_body(wedge)
	return wedge


func _arm_body(shape: Node3D) -> void:
	var body := shape.get_node_or_null("Collision") as StaticBody3D
	if body == null:
		return
	body.collision_layer = 1
	body.collision_mask = 0


func _in_any_hex(point: Vector2) -> bool:
	for index in _hex_center.size():
		if _in_hex(point, _hex_center[index], _hex_rot[index]):
			return true
	return false


func _in_hex(point: Vector2, center: Vector2, rot: float) -> bool:
	var sign := 0.0
	for index in 6:
		var a_ang := rot + float(index) * TAU / 6.0
		var b_ang := a_ang + TAU / 6.0
		var a := center + Vector2(cos(a_ang), sin(a_ang)) * HEX_R
		var b := center + Vector2(cos(b_ang), sin(b_ang)) * HEX_R
		var cross := (b.x - a.x) * (point.y - a.y) - (b.y - a.y) * (point.x - a.x)
		if absf(cross) <= 0.05:
			continue
		var side := 1.0 if cross > 0.0 else -1.0
		if sign == 0.0:
			sign = side
		elif side != sign:
			return false
	return true


func _detach_owners(node: Node) -> void:
	for child in node.get_children():
		child.owner = null
		_detach_owners(child)


func _tally(node: Node, tally: Dictionary) -> void:
	if node is Goshape:
		var shaped := false
		for child in node.get_children():
			if child is MeshInstance3D and (child as MeshInstance3D).mesh != null:
				shaped = true
		if not shaped:
			tally["empty"] = int(tally["empty"]) + 1
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		tally["mesh"] = int(tally["mesh"]) + 1
	if node is StaticBody3D:
		tally["body"] = int(tally["body"]) + 1
		if (node as StaticBody3D).collision_layer != 1:
			tally["bad"] = int(tally["bad"]) + 1
	for child in node.get_children():
		_tally(child, tally)

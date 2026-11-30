@tool
extends Node3D
## Chicken1 through Chicken9 are the statues in the scene tree.
## Move those nodes. The body pieces are rebuilt and left out of the save.

const UNIT := 0.66
const PIECES := 18

var _built := false
var _seat_tries := 0
var _cream: Image
var _orange: Image
var _red: Image


func _ready() -> void:
	_build()
	_seat_tries = 0
	set_process(true)


func _notification(what: int) -> void:
	if what == NOTIFICATION_EDITOR_PRE_SAVE:
		_built = false
		_wipe_pieces()
	elif what == NOTIFICATION_EDITOR_POST_SAVE:
		_build()


func _process(_delta: float) -> void:
	_seat_tries += 1
	if _seat_all() or _seat_tries >= 180:
		set_process(false)


func _build() -> void:
	if _built:
		return
	_built = true
	_wipe_pieces()
	_make_cloth()
	for child in get_children():
		if not (child is Node3D):
			continue
		if not str(child.name).begins_with("Chicken"):
			continue
		var anchor := child as Node3D
		anchor.add_to_group("chicken_statue")
		for piece in PIECES:
			_add_piece(anchor, piece)
	_release_owners()
	call_deferred("_release_owners")


func _wipe_pieces() -> void:
	for child in get_children():
		if not str(child.name).begins_with("Chicken"):
			continue
		var doomed: Array[Node] = []
		for piece in child.get_children(true):
			doomed.append(piece)
		for piece in doomed:
			child.remove_child(piece)
			piece.free()


func _release_owners() -> void:
	for child in get_children():
		if not str(child.name).begins_with("Chicken"):
			continue
		for piece in child.get_children(true):
			_null_owner(piece)


func _null_owner(node: Node) -> void:
	node.owner = null
	for sub in node.get_children(true):
		_null_owner(sub)


func _seat_all() -> bool:
	var ready := true
	for child in get_children():
		if not (child is Node3D):
			continue
		if not str(child.name).begins_with("Chicken"):
			continue
		var anchor := child as Node3D
		var ground := _ground_y(anchor.global_position)
		if not is_finite(ground):
			ready = false
			continue
		var seat := ground + 0.02
		if absf(anchor.global_position.y - seat) >= 0.08:
			anchor.global_position.y = seat
	return ready


# Feet sit on the surface under the node. A statue lowered into the cave uses
# the lower mesh. The upper height there is the roof, or a hole, and would
# leave the statue under the cave floor.
func _ground_y(at: Vector3) -> float:
	var scene := get_parent()
	if scene == null:
		return NAN
	var top_h := _layer_height(scene, "Terrain3D", at)
	var low_h := _layer_height(scene, "Terrain3D2", at)
	var top_hole := _layer_hole(scene, "Terrain3D", at)
	# The upper heightmap can sit under the cave mesh. A statue in that
	# column belongs on the cave floor, including one that already slipped through.
	if is_finite(low_h) and is_finite(top_h) and low_h > top_h + 4.0 and at.y < low_h + 2.0:
		return low_h
	var in_cave := false
	if is_finite(top_h):
		if top_hole:
			in_cave = at.y < top_h - 2.0
		else:
			in_cave = at.y < top_h - 4.0
	if top_hole and not in_cave:
		return NAN
	if in_cave and is_finite(low_h):
		return low_h
	if is_finite(top_h) and not top_hole:
		return top_h
	if is_finite(low_h):
		return low_h
	return NAN


func _layer_height(scene: Node, node_name: String, at: Vector3) -> float:
	var terrain := scene.get_node_or_null(node_name)
	if terrain == null:
		return NAN
	var data = terrain.get("data")
	if data == null or not data.has_method("get_height"):
		return NAN
	if not bool(data.has_regionp(at)):
		return NAN
	var height := float(data.get_height(at))
	if not is_finite(height):
		return NAN
	return height


func _layer_hole(scene: Node, node_name: String, at: Vector3) -> bool:
	var terrain := scene.get_node_or_null(node_name)
	if terrain == null:
		return false
	var data = terrain.get("data")
	if data == null or not data.has_method("get_control_hole"):
		return false
	if not bool(data.has_regionp(at)):
		return false
	return bool(data.get_control_hole(at))


func _add_piece(anchor: Node3D, piece: int) -> void:
	var part := _part(piece)
	var kind := int(part["kind"])
	var shape: EditablePrimitive = EditableBox.new()
	if kind == 1:
		shape = EditableTetra.new()
	elif kind == 2:
		shape = EditableSphere.new()
	shape.span = UNIT
	shape.name = str(part["label"])
	shape.position = part["at"]
	shape.basis = part["aim"]
	shape.set_meta("_edit_lock_", true)
	anchor.add_child(shape, false, Node.INTERNAL_MODE_BACK)
	var tint := int(part["tint"])
	var image := _cream
	if tint == 1:
		image = _orange
	elif tint == 2:
		image = _red
	if image != null and not image.is_empty():
		shape.apply_texture(image)
	var body := shape.get_node_or_null("Collision") as StaticBody3D
	if body != null:
		body.collision_layer = 1
		body.collision_mask = 1


func _part(piece: int) -> Dictionary:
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


func _make_cloth() -> void:
	_cream = _cloth(Color(0.94, 0.86, 0.62), 151)
	_orange = _cloth(Color(0.93, 0.52, 0.12), 163)
	_red = _cloth(Color(0.78, 0.14, 0.1), 173)


func _cloth(base: Color, salt: int) -> Image:
	var image := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	for y in 64:
		for x in 64:
			var n := _noise01(float(x) * 0.18, float(y) * 0.18, salt)
			var color := base.lerp(base.darkened(0.16), n * 0.4)
			image.set_pixel(x, y, Color(color.r, color.g, color.b, 1.0))
	return image


func _noise01(x: float, y: float, salt: int) -> float:
	var x0 := int(floor(x))
	var y0 := int(floor(y))
	var tx := x - float(x0)
	var ty := y - float(y0)
	tx = tx * tx * (3.0 - 2.0 * tx)
	ty = ty * ty * (3.0 - 2.0 * ty)
	var a := _hash01(x0, y0, salt)
	var b := _hash01(x0 + 1, y0, salt)
	var c := _hash01(x0, y0 + 1, salt)
	var d := _hash01(x0 + 1, y0 + 1, salt)
	return lerpf(lerpf(a, b, tx), lerpf(c, d, tx), ty)


func _hash01(ix: int, iy: int, salt: int) -> float:
	var n := ix * 374761393 + iy * 668265263 + salt * 1442695041
	n = (n ^ (n >> 13)) * 1274126177
	n = n ^ (n >> 16)
	return float(absi(n % 1000003)) / 1000002.0

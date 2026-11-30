extends Node
class_name Skyfall

## Place shapes up in the sky, parent them under this node, and press play.
## A shape in the skyfall group falls too, even when it lives somewhere else in the map.
## Editable shapes already have the Collision body this uses.

## Downward pull. 16 is heavy, and a shape placed high still takes a few seconds to land.
@export var gravity := 16.0
## Top speed in meters per second. Falling, bouncing, and sideways kicks all stop here.
@export var terminal_speed := 18.0
## Share of the impact that comes back as a hop. A full-speed landing hops about a meter and a half.
@export var bounce := 0.4
## Sideways speed that survives a hit.
@export var slide := 0.62
## Under this speed, a shape sitting on a supportive face stays where it landed.
@export var settle_speed := 0.75
## World and terrain are layer 1, editable shapes are layer 2, carts are layer 4.
@export_flags_3d_physics var collision_mask := 1 | 2 | 4

const _PROBE_LAYER := 32
const _MAX_STEP := 0.35
const _SKIN := 0.02

var _drops: Array = []
var _params := PhysicsTestMotionParameters3D.new()
var _result := PhysicsTestMotionResult3D.new()


func _ready() -> void:
	if Engine.is_editor_hint():
		return
	_params.recovery_as_collision = true
	_params.max_collisions = 1
	_params.margin = _SKIN
	_collect(self)
	for node in get_tree().get_nodes_in_group("skyfall"):
		if node is Node3D and node != self:
			_try_add(node)
			_collect(node)
	if _drops.is_empty():
		set_physics_process(false)


func _exit_tree() -> void:
	for drop in _drops:
		_free_probe(drop)
	_drops.clear()


func _physics_process(delta: float) -> void:
	var awake := 0
	for drop in _drops:
		if _live(drop):
			awake += 1
	if awake == 0:
		set_physics_process(false)
		return
	_drops.sort_custom(_lower_first)
	var pending := delta
	while pending > 0.00001:
		var slice := pending
		for drop in _drops:
			if not _live(drop):
				continue
			var speed: float = drop.velocity.length()
			if speed > 0.01:
				slice = minf(slice, _MAX_STEP / speed)
		for drop in _drops:
			if _live(drop):
				_step(drop, slice)
		pending -= slice


func _lower_first(a, b) -> bool:
	return a.node.global_position.y < b.node.global_position.y


func _collect(root: Node) -> void:
	for child in root.get_children():
		if child is Node3D:
			_try_add(child)
		_collect(child)


func _try_add(node: Node3D) -> void:
	if node.name == "SkyfallProbe":
		return
	for drop in _drops:
		if drop.node == node:
			return
	var body := node.get_node_or_null("Collision") as StaticBody3D
	if body == null:
		return
	var shape_node := _shape_on(body)
	if shape_node == null:
		return
	var probe := _make_probe(node, body, shape_node)
	if probe == null:
		return
	_drops.append({
		"node": node,
		"body": body,
		"probe": probe,
		"velocity": Vector3.ZERO,
		"asleep": false,
	})


func _shape_on(body: StaticBody3D) -> CollisionShape3D:
	var named := body.get_node_or_null("Shape") as CollisionShape3D
	if named and named.shape:
		return named
	for child in body.get_children():
		if child is CollisionShape3D and (child as CollisionShape3D).shape:
			return child
	return null


func _make_probe(node: Node3D, body: StaticBody3D, shape_node: CollisionShape3D) -> StaticBody3D:
	var convex := _as_convex(shape_node.shape)
	if convex == null:
		push_warning("Skyfall left %s in place. Its collision needs a solid shape." % node.name)
		return null
	var probe := StaticBody3D.new()
	probe.name = "SkyfallProbe"
	probe.collision_layer = _PROBE_LAYER
	probe.collision_mask = collision_mask
	probe.transform = body.transform
	var marker := CollisionShape3D.new()
	marker.name = "Shape"
	marker.transform = shape_node.transform
	marker.shape = convex
	probe.add_child(marker)
	node.add_child(probe)
	return probe


func _as_convex(shape: Shape3D) -> Shape3D:
	if shape is ConcavePolygonShape3D:
		var points := _hull_points((shape as ConcavePolygonShape3D).get_faces())
		if points.size() < 4:
			return null
		var hull := ConvexPolygonShape3D.new()
		hull.points = points
		if hull.points.size() < 4:
			return null
		return hull
	if shape is BoxShape3D or shape is SphereShape3D or shape is CapsuleShape3D or shape is CylinderShape3D or shape is ConvexPolygonShape3D:
		return shape.duplicate()
	return null


func _hull_points(faces: PackedVector3Array) -> PackedVector3Array:
	var unique := PackedVector3Array()
	for point in faces:
		var known := false
		for have in unique:
			if have.distance_squared_to(point) < 0.000001:
				known = true
				break
		if known:
			continue
		unique.append(point)
	if unique.size() <= 255:
		return unique
	var stepped := PackedVector3Array()
	var stride := int(ceil(float(unique.size()) / 255.0))
	var index := 0
	while index < unique.size() and stepped.size() < 255:
		stepped.append(unique[index])
		index += stride
	return stepped


func _live(drop) -> bool:
	return not drop.asleep and is_instance_valid(drop.node) and is_instance_valid(drop.probe)


func _step(drop, delta: float) -> void:
	# Dictionary values are copied on read, so the velocity has to be stored back.
	var velocity: Vector3 = drop.velocity
	velocity.y -= gravity * delta
	var speed := velocity.length()
	if speed > terminal_speed:
		velocity *= terminal_speed / speed
	drop.velocity = velocity
	var motion := velocity * delta
	_params.from = drop.probe.global_transform
	_params.motion = motion
	_params.exclude_bodies = _skip(drop)
	if not PhysicsServer3D.body_test_motion(drop.probe.get_rid(), _params, _result):
		_move(drop, motion)
		return
	_move(drop, _result.get_travel())
	var normal := _result.get_collision_normal()
	if normal.length_squared() < 0.0001:
		normal = Vector3.UP
	else:
		normal = normal.normalized()
	var impact := -velocity.dot(normal)
	if impact <= 0.0:
		var remainder := _result.get_remainder()
		if remainder.length_squared() > 0.0:
			_move(drop, remainder)
		return
	if impact < settle_speed:
		var sideways := Vector3(velocity.x, 0.0, velocity.z).length()
		if normal.y > 0.45 and sideways < settle_speed:
			_sleep(drop)
			return
		var tangent := velocity.slide(normal)
		drop.velocity = tangent * clampf(1.0 - 2.2 * delta, 0.0, 1.0)
		return
	_bounce(drop, normal, impact)
	velocity = drop.velocity
	if velocity.length() < settle_speed and normal.y > 0.45:
		_sleep(drop)


func _bounce(drop, normal: Vector3, impact: float) -> void:
	var pop := impact * bounce
	var inherited := _inherited(drop, normal)
	var velocity: Vector3 = drop.velocity
	if normal.y >= 0.2:
		var carry := Vector3(velocity.x, 0.0, velocity.z)
		var tilt := Vector3(normal.x, 0.0, normal.z)
		var tilt_len := tilt.length()
		if tilt_len > 0.001:
			tilt /= tilt_len
			var into := carry.dot(tilt)
			if into < 0.0:
				carry -= tilt * into
		else:
			tilt = Vector3.ZERO
		velocity = carry * slide + tilt * pop + Vector3.UP * pop + inherited
	else:
		velocity = velocity.slide(normal) * slide + normal * pop + inherited
	var speed := velocity.length()
	if speed > terminal_speed:
		velocity *= terminal_speed / speed
	drop.velocity = velocity


func _inherited(drop, normal: Vector3) -> Vector3:
	var rid: RID = _result.get_collider_rid()
	for other in _drops:
		if other == drop or other.asleep or not is_instance_valid(other.body):
			continue
		if other.body.get_rid() != rid:
			continue
		var shove: Vector3 = other.velocity
		var extra := Vector3.ZERO
		var away := shove.dot(normal)
		if away > 0.0:
			extra += normal * away * 0.5
		extra += Vector3(shove.x, 0.0, shove.z) * 0.25
		return extra
	return Vector3.ZERO


func _skip(drop) -> Array[RID]:
	var skip: Array[RID] = []
	skip.append(drop.body.get_rid())
	for other in _drops:
		if is_instance_valid(other.probe):
			skip.append(other.probe.get_rid())
	return skip


func _move(drop, travel: Vector3) -> void:
	drop.node.global_position += travel
	if is_instance_valid(drop.body) and drop.body.get_rid().is_valid():
		PhysicsServer3D.body_set_state(drop.body.get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM, drop.body.global_transform)
	if is_instance_valid(drop.probe) and drop.probe.get_rid().is_valid():
		PhysicsServer3D.body_set_state(drop.probe.get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM, drop.probe.global_transform)


func _sleep(drop) -> void:
	drop.velocity = Vector3.ZERO
	drop.asleep = true
	_free_probe(drop)


func _free_probe(drop) -> void:
	if drop.probe and is_instance_valid(drop.probe):
		drop.probe.queue_free()
		drop.probe = null

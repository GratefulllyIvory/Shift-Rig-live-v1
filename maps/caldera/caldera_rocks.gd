extends Node3D

# Baked caldera boulders. Collision is rebuilt when each shape loads, on the
# editable default layer. This puts the bodies on the cart's layer.


func _ready() -> void:
	_arm(self)


func _arm(node: Node) -> void:
	for child in node.get_children():
		if child is StaticBody3D:
			var body: StaticBody3D = child as StaticBody3D
			body.collision_layer = 1
			body.collision_mask = 1
		else:
			_arm(child)

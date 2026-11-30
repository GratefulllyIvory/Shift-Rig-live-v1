class_name SpawnPoint
extends Marker3D

## Drop one of these in a map for each cart slot.
## Team 0 is hunters, team 1 is hiders, team 2 is ghosts. Slot is 0, 1, or 2.
@export var team := 0
@export var slot := 0


func _ready() -> void:
	add_to_group("spawn_point")

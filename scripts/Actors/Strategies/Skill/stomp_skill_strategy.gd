extends SkillStrategy

var shockwave_radius = 2
var damage = 1

@export var StompVFX: PackedScene


func _ready():
	super()


func use_skill(grid_entity: GridEntity):
	var new_stomp_VFX = StompVFX.instantiate()
	add_child(new_stomp_VFX)
	new_stomp_VFX.global_position = grid_entity.global_position
	var grid_coords = grid_entity.grid_coords
	var offset = -shockwave_radius + 1
	for i in range(shockwave_radius * 2 - 1):
		for j in range(shockwave_radius * 2 - 1):
			var check_coords = grid_coords + Vector2i(offset + i, offset + j)
			if (
				Global.entity_positions.has(check_coords)
				and is_instance_valid(Global.entity_positions[check_coords])
			):
				if Global.entity_positions[check_coords] == grid_entity:
					continue
				grid_entity.hit(Global.entity_positions[check_coords], damage)
	super(grid_entity)

extends SkillStrategy

var max_distance = 3
var base_damage = 3


func ready_skill(_grid_entity: GridEntity) -> bool:
	request_direction()
	return false


func use_skill(grid_entity: GridEntity):
	state = SkillStrategy.States.PLAYING_ANIMATION
	for i in range(max_distance):
		var check_coords = grid_entity.grid_coords + (direction * (i + 1))
		if (
			Global.entity_positions.has(check_coords)
			and is_instance_valid(Global.entity_positions[check_coords])
		):
			var target = Global.entity_positions[check_coords]
			grid_entity.hit(target, base_damage)
	state = SkillStrategy.States.IDLE
	super(grid_entity)

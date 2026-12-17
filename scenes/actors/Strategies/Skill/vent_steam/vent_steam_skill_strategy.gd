extends SkillStrategy

var shockwave_radius = 2


func _ready():
	super()


func use_skill(grid_entity: GridEntity):
	%SteamParticles.restart()
	%SteamParticles.emitting = true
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
				shove_back(grid_entity, Global.entity_positions[check_coords])
			if not Tiles.is_obstructed(check_coords):
				Tiles.spawn_steam(check_coords)
	super(grid_entity)


func shove_back(grid_parent: GridEntity, victim: GridEntity):
	var offset = (victim.grid_coords - grid_parent.grid_coords).clamp(
		Vector2i(-1, -1), Vector2i(1, 1)
	)
	victim.shift(offset)
	victim.shift(offset)

extends SkillStrategy

var max_distance = 3
var base_damage = 3
var tween


func ready_skill(_grid_entity: GridEntity) -> bool:
	request_direction()
	return false


func use_skill(grid_entity: GridEntity):
	state = SkillStrategy.States.PLAYING_ANIMATION
	%AnimationPlayer.play("RESET")
	%AnimationPlayer.play("sword_appear")
	%SwordSprite.play("sword")
	%SwordSprite.global_position = grid_entity.global_position
	%SwordSprite.look_at(global_position + Vector2(direction))
	%SwordSprite.rotate(PI / 2)
	if tween:
		tween.kill()
	tween = get_tree().create_tween()
	tween.tween_property(
		%SwordSprite,
		"global_position",
		%SwordSprite.global_position + Vector2(direction * 200),
		0.25
	)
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

extends Node2D

class_name CreatureAI

#signal aggroed_towards_player(grid_entity)

@export var visual: Node2D

@onready var grid_entity = $GridEntity as GridEntity
@onready var display = $Display
@onready var displayLerpTime = 0.0
@onready var turn_component = $GridEntity/TurnComponent as TurnComponent
@onready var stack_component = $GridEntity/SkillStackComponent as SkillStackComponent
@onready var health_component = $GridEntity/UI/HealthComponent as HealthComponent
@onready
var status_manager_component = $GridEntity/UI/StatusManagerComponent as StatusManagerComponent
@onready var random_skill_planner = $BaseRandomSkillPlanner
@onready var intent_arrow = $IntentArrow

@export_category("Behaviors")
@export var wander_when_no_target := true
@export var move_when_aggro := true
@export var auto_aggro_against_player := true
@export var auto_aggro_against_others := false
@export var aggro_against_same_species := false
@export var aggro_in_retaliation := true

var friendliness_particles_scene := preload("uid://dcih2lf15xrkq")

var initialized = false
var in_darkness = true
var has_invisible_status := false
var level: Node2D
var angry_at: GridEntity
@onready var intent := "Do Nothing"
@onready var intent_label = $IntentLabel
var intent_direction := Vector2i.ZERO
var potential_targets: Array[GridEntity] = []

var health_percent := 1.0

var thread: Thread


# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	intent_label.hide()
	grid_entity.global_position = global_position
	grid_entity.team = grid_entity
	display.global_position = grid_entity.global_position
	global_position = grid_entity.position
	stack_component.initialize(grid_entity, false, turn_component)
	random_skill_planner.set_stack_component(stack_component)

	grid_entity.turned_invisible.connect(_update_visibility)
	if visual and visual.has_method("initialize"):
		visual.initialize(grid_entity)

	#turn_component.turn_ended.connect(status_manager_component.on_turn_ended)


# Called every frame. 'delta' is the elapsed time since thfe previous frame.
func _process(delta: float) -> void:
	if not initialized or not grid_entity:
		return
	global_position = grid_entity.position
	displayLerpTime += delta * 1.8
	display.global_position = display.global_position.lerp(
		grid_entity.global_position, min(1, displayLerpTime)
	)
	if visual:
		visual.global_position = display.global_position
		var shakiness = (1.0 - health_percent) * 2.5
		visual.global_position += Vector2(
			randf_range(-shakiness, shakiness), randf_range(-shakiness, shakiness)
		)


func take_turn():
	if (
		not grid_entity.is_alive()
		or (
			stack_component.state
			in [
				SkillStackComponent.States.EXECUTING_STACK,
				SkillStackComponent.States.AWAITING_DIRECTIONAL_INPUT,
				SkillStackComponent.States.AWAITING_CURSOR_INPUT
			]
		)
	):
		turn_component.end_turn()
		return
	match intent:
		"Move":
			move_in_direction(intent_direction)
		"Queue Skill":
			random_skill_planner.perform_plan("Queue Skill")
		"Execute Stack":
			random_skill_planner.perform_plan("Execute Stack")
		_:
			#print("%s did %s" % [name, intent])
			pass
	_update_visibility()
	update_intent()
	turn_component.end_turn()


func update_intent():
	if not angry_at:
		intent = random_skill_planner.make_plan(grid_entity, null)
		if not intent:
			intent = "Move"
			if grid_entity.team != grid_entity and is_instance_valid(grid_entity.team):
				intent_direction = get_direction_towards(grid_entity.team)
			elif wander_when_no_target and not has_invisible_status:
				intent_direction = get_random_direction() as Vector2i
			else:
				intent = "Do Nothing"
		call_deferred("check_for_targets")
	else:
		intent = "Move"
		intent_direction = pursue_entity(angry_at)
	if intent_arrow:
		intent_arrow.visible = intent == "Move"
		intent_arrow.look_at(intent_arrow.global_position + Vector2(intent_direction))
	if intent_label:
		intent_label.text = (
			"%s - %s" % [intent, stack_component.States.keys()[stack_component.state]]
		)


func get_random_direction() -> Vector2i:
	var move_direction = grid_entity.get_valid_moves()
	if move_direction:
		return move_direction.pick_random()
	else:
		return Vector2i.ZERO


func move_in_direction(moveDirection):
	if visual:
		visual.global_position = grid_entity.global_position
	display.global_position = grid_entity.global_position
	var move_successful = grid_entity.walk(moveDirection, angry_at == null, true)
	if not move_successful:
		display.global_position += Vector2(moveDirection) * 25


func _on_grid_entity_moved(old_coord: Vector2i, _new_coord: Vector2i):
	display.global_position = Global.floors.map_to_local(old_coord)
	displayLerpTime = 0.0


func get_direction_towards(
	entity: GridEntity, allow_diagonals := false, allow_moving_into_entities := false
) -> Vector2i:
	var validMoves = grid_entity.get_valid_moves(allow_moving_into_entities)
	if validMoves:
		# Pick a move pointing towards target, otherwise pick a random move.
		var directionToEntity = (entity.global_position - grid_entity.global_position).normalized()
		directionToEntity = Vector2i(round(directionToEntity.x), round(directionToEntity.y))

		if allow_diagonals:
			return directionToEntity

		var movesTowardsEntity = []
		if directionToEntity in validMoves:
			movesTowardsEntity.append(directionToEntity)
		if Vector2i(directionToEntity.x, 0) in validMoves:
			movesTowardsEntity.append(Vector2i(directionToEntity.x, 0))
		if Vector2i(0, directionToEntity.y) in validMoves:
			movesTowardsEntity.append(Vector2i(0, directionToEntity.y))

		if movesTowardsEntity:
			return movesTowardsEntity.pick_random()
		else:
			return validMoves.pick_random()
	return Vector2i.ZERO


func pursue_entity(entity: GridEntity) -> Vector2i:
	if move_when_aggro and (randf() > 0.5 or in_darkness):
		#if move_when_aggro and (in_darkness):
		return get_direction_towards(entity, false, true)
	else:
		intent = random_skill_planner.make_plan(grid_entity, angry_at)

		#stack_component.preview_queueing_skill(intent == "Queue Skill")
		#stack_component.preview_executing_stack(intent == "Execute Stack")
		if intent == "Execute Stack":
			if visual:
				#visual.use_parent_material = false
				if visual.has_method("set_charging"):
					visual.set_charging(true)

		if not intent:
			intent = "Move"
			if move_when_aggro:
				return get_direction_towards(entity, false, true)
		return Vector2i.ZERO


func _update_visibility() -> void:
	in_darkness = grid_entity.is_in_darkness()
	has_invisible_status = grid_entity.status_component.has_status(StatusStrategy.Status_IDs.HIDDEN)
	visible = (not in_darkness and not has_invisible_status) or Debug.fog_visible == false


func _on_grid_entity_grid_entity_initialized() -> void:
	if initialized:
		return
	grid_entity.name = name
	initialized = true
	if not turn_component.turn_ended.is_connected(health_component.turn_ended):
		turn_component.turn_ended.connect(health_component.turn_ended)
	if not turn_component.turn_ended.is_connected(_on_turn_component_turn_ended):
		turn_component.turn_ended.connect(_on_turn_component_turn_ended)
	grid_entity.stack_component.emptied_stack.connect(_on_skill_stack_component_emptied_stack)
	grid_entity.moved.connect(_on_grid_entity_moved)
	_update_visibility()


func _on_grid_entity_died(_is_despawning) -> void:
	_update_angry_at(null)
	queue_free()


func _on_grid_entity_hurt(attacker: GridEntity, _damage_amount: int) -> void:
	if grid_entity.is_alive() and aggro_in_retaliation:
		_update_angry_at(attacker)
	health_percent = health_component.get_health_percentage()
	if visual:
		visual.modulate = Color(1.0, health_percent, health_percent)


func _update_angry_at(new_target: GridEntity):
	if not initialized:
		return
	if new_target == angry_at:
		return
	if new_target == null:
		if angry_at and angry_at.is_in_group("Player"):
			Global.deaggroed_towards_player.emit(grid_entity)
		angry_at = null
		if grid_entity.team and grid_entity.team.is_in_group("Player"):
			health_component.set_color(Color.HOT_PINK)
		else:
			health_component.set_color(Color.WHITE)
	if not can_aggro_against(new_target):
		return
	if new_target.is_in_group("Player"):
		Global.aggroed_towards_player.emit(grid_entity)
		health_component.set_color(Color.RED)
	elif angry_at and angry_at.is_in_group("Player"):
		Global.deaggroed_towards_player.emit(grid_entity)
		if grid_entity.team and grid_entity.team.is_in_group("Player"):
			health_component.set_color(Color.HOT_PINK)
		else:
			health_component.set_color(Color.WHITE)
	angry_at = new_target
	if not angry_at.died.is_connected(_on_angry_at_died):
		angry_at.died.connect(_on_angry_at_died)
		angry_at.turned_invisible.connect(_on_angry_at_died)
	print(name, " pissed at ", new_target.name)


func check_for_targets():
	if potential_targets.is_empty():
		return
	var random_target_index = randi_range(0, potential_targets.size() - 1)
	if not potential_targets[random_target_index]:
		potential_targets.remove_at(random_target_index)
	else:
		var potential_target = potential_targets[random_target_index]
		# Check for LOS to target
		var space_state = get_world_2d().direct_space_state
		var query = PhysicsRayQueryParameters2D.create(
			global_position, potential_target.global_position
		)
		var result = space_state.intersect_ray(query)
		if result.is_empty():
			_update_angry_at(potential_target)


func set_team(new_team: GridEntity):
	if not new_team or not new_team.team:
		grid_entity.team = grid_entity
	else:
		grid_entity.team = new_team.team
		grid_entity.team.slapped.connect(_on_teammate_slapped_entity)
		grid_entity.team.hurt.connect(_on_teammate_hurt)
		if grid_entity.team.is_in_group("Player"):
			var new_friendliness_particles = friendliness_particles_scene.instantiate()
			add_child(new_friendliness_particles)
			health_component.set_color(Color.HOT_PINK)
			health_component.set_text_color(Color.HOT_PINK)


func _on_teammate_hurt(attacker: GridEntity, _damage_amount):
	_update_angry_at(attacker)


func _on_teammate_slapped_entity(victim: GridEntity):
	_update_angry_at(victim)


func can_aggro_against(new_target: GridEntity) -> bool:
	if (
		new_target == null
		or not is_instance_valid(new_target)
		or not is_instance_valid(grid_entity)
	):
		return false
	if new_target.team == grid_entity.team:
		return false
	if new_target == grid_entity or new_target is not GridEntity:
		return false
	if new_target.status_component.has_status(StatusStrategy.Status_IDs.HIDDEN):
		return false
	if new_target.team == new_target and grid_entity.team == grid_entity:  # If neither creature is on a team, same species are allied by default
		if not aggro_against_same_species and new_target.species_type == grid_entity.species_type:
			return false
	if new_target.state == GridEntity.States.DEAD:
		return false
	return true


func _on_angry_at_died(_is_despawning):
	_update_angry_at(null)


func _on_turn_component_turn_started() -> void:
	#if thread and thread.is_alive():
	#return
	#thread = Thread.new()
	#thread.start(take_turn)
	take_turn()


func _on_turn_component_turn_ended() -> void:
	if not grid_entity.is_on_floor():
		grid_entity.on_death()


func _on_base_random_skill_planner_awaited_directional_input() -> void:
	if angry_at:
		random_skill_planner.set_direction(get_direction_towards(angry_at, false, true))
	else:
		random_skill_planner.set_direction(get_random_direction())


func _on_base_random_skill_planner_awaited_cursor_input() -> void:
	if angry_at:
		random_skill_planner.set_cursor(get_direction_towards(angry_at, true))
	else:
		random_skill_planner.set_direction(get_random_direction())


func _on_detection_radius_body_entered(body: Node2D) -> void:
	if can_aggro_against(body) and body not in potential_targets:
		if (body.is_in_group("Player") and auto_aggro_against_player) or auto_aggro_against_others:
			potential_targets.append(body)


func _on_detection_radius_body_exited(body: Node2D) -> void:
	if body in potential_targets:
		potential_targets.remove_at(potential_targets.find(body))


func _on_skill_stack_component_emptied_stack() -> void:
	visual.use_parent_material = true
	if visual.has_method("set_charging"):
		visual.set_charging(false)


func _exit_tree() -> void:
	if thread:
		thread.wait_to_finish()

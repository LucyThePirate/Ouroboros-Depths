extends Node2D

class_name GridEntity

signal grid_entity_initialized
signal walked(direction: Vector2i)
signal manually_hit_entity(direction: Vector2i)
signal moved(old_coord: Vector2i, new_coord: Vector2i)
signal opened_door(cell_coord)
signal pushed_object(object_coord, direction)
signal started_stack_execution
signal finished_stack_execution
signal spawn_tile(tile_coord)
signal spawn_wall(wall_coord)
signal spawn_entity(entity_coord: Vector2i, entity_type: Species, summoning_skill: SkillStrategy)
signal slapped(victim)
signal thumped(old_coords: Vector2i, new_coords: Vector2i)
signal hurt(attacker, damage_amount)
signal fell_off_map
signal descended
signal died(is_despawning)
signal turned_invisible(is_despawning)
signal performed_action
signal reload_started
signal absorbed_souls(soul_position)

#@export var soul_scene: PackedScene

@export var description_scene: PackedScene

@export_category("Lore")
enum Species {
	DEFAULT,
	WASP,
	LICH,
	FUZZER,
	CONK,
	PLAYER,
	SCARECROW,
	BOGO_EGG,
	CHORUSTONE,
	RAT,
	SLIME,
	WASP_KNIGHT,
	GEM_ROACH,
	SNAKE_BLOCK,
	BOMB,
	SWARMER,
	FALSE_WALL,
	SIR_GEIS,
	GLIREK,
}
@export var species_type := Species.DEFAULT
@export var creature_name := "Default Entity"
@export_multiline var species_desc := "Default creature description"
@export var soul_count := 1
@export var challenge_rating := 1.0
@export var can_walk_through_walls := false
@export var immovable := false
var team: GridEntity

@onready var health_component = $UI/HealthComponent as HealthComponent
@onready var status_component = $UI/StatusManagerComponent as StatusManagerComponent
@onready var turn_component = $TurnComponent as TurnComponent
@onready var stack_component = $SkillStackComponent as SkillStackComponent

var grid_coords: Vector2i
var grid_offset := Vector2i.ONE * (CELL_SIZE / 2)

enum States { IDLE, DEAD }
var state = States.IDLE

const CELL_SIZE = 100
var initialized = false
var my_turn = false
var moved_by_skill := false

var kills := 0
var last_hit_by: GridEntity


# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	turn_component.turn_ended.connect(on_turn_ended)
	stack_component.reload_started.connect(reload_started.emit)
	stack_component.started_execution.connect(func(): started_stack_execution.emit())
	stack_component.emptied_stack.connect(func(): finished_stack_execution.emit())


func initialize():
	if initialized:
		return
	# Snap to grid
	global_position = Global.floors.map_to_local(Global.floors.local_to_map(global_position))
	grid_coords = Global.floors.local_to_map(global_position)
	initialized = true
	status_component.health_component = health_component
	grid_entity_initialized.emit()
	Global.entity_positions[grid_coords] = self


func get_skills() -> Array[Node]:
	return Debug.find_children_in_group(self, "Skill", true)


func move(
	direction: Vector2i,
	safe_walk_entities := false,
	safe_walk_pits := false,
	manually_walked := false
) -> bool:
	if not initialized or state == States.DEAD or immovable:
		return false

	var old_coords = grid_coords
	var new_coords = old_coords + direction

	# Test for other bodies
	var other_entity = Global.entity_positions.has(new_coords)
	if other_entity and not Global.entity_positions[new_coords]:
		Global.entity_positions.erase(new_coords)
		other_entity = false
	if other_entity and Global.entity_positions[new_coords] != self:
		other_entity = Global.entity_positions[new_coords] as GridEntity
		# Test if entity is on this creature's team. If so, swap with them instead.
		if is_in_group("Player") and other_entity.team == team:
			swap(other_entity)
			performed_action.emit()
			return true
		if not safe_walk_entities:
			hit(other_entity)
			if manually_walked:
				manually_hit_entity.emit(direction)
			performed_action.emit()
			return false
		else:  # safe walk on and we don't want to bump into this entity
			performed_action.emit()
			return false

	# Wall interaction
	var wall_data = Global.walls.get_cell_tile_data(new_coords)
	if wall_data and not can_walk_through_walls:
		if wall_data.get_custom_data("is_door"):
			Tiles.open_door(new_coords)
			opened_door.emit(new_coords)
			moved.emit(old_coords, old_coords)
			thumped.emit(old_coords, new_coords)
			performed_action.emit()
			return false
		if wall_data.get_custom_data("is_pushable"):
			Tiles.push_tile(new_coords, direction)
			pushed_object.emit(new_coords, direction)
			moved.emit(old_coords, old_coords)
			thumped.emit(old_coords, new_coords)
			performed_action.emit()
			return false
		if wall_data.get_custom_data("is_solid"):
			Tiles.play_thump_sound(new_coords)
			thumped.emit(old_coords, new_coords)
			return false

	# Pit detection
	var floor_data = Global.floors.get_cell_tile_data(new_coords)
	if not floor_data and safe_walk_pits:
		return false

	# Movement
	Global.entity_positions.erase(old_coords)
	Global.entity_positions[new_coords] = self
	global_position = new_coords * CELL_SIZE + grid_offset
	grid_coords = new_coords
	moved.emit(old_coords, new_coords)
	performed_action.emit()
	if not floor_data:
		fell_off_map.emit()
	else:
		Tiles.play_walk_sound(new_coords)
	return true


func walk(direction: Vector2i, safe_walk_entities := false, safe_walk_pits := false) -> bool:
	var move_successful = move(direction, safe_walk_entities, safe_walk_pits, true)
	if move_successful:
		walked.emit(direction)
	return move_successful


func shift(direction: Vector2i) -> bool:
	if not initialized or state == States.DEAD or immovable:
		return false

	var old_coords = grid_coords
	var new_coords = old_coords + direction

	# Test for other bodies
	var other_entity = Global.entity_positions.has(new_coords)
	if other_entity and not Global.entity_positions[new_coords]:
		Global.entity_positions.erase(new_coords)
		other_entity = false
	if other_entity and Global.entity_positions[new_coords] != self:
		return false

	# Wall interaction
	var wall_data = Global.walls.get_cell_tile_data(new_coords)
	if wall_data and not can_walk_through_walls:
		if wall_data.get_custom_data("is_solid"):
			return false

	# Pit detection
	var floor_data = Global.floors.get_cell_tile_data(new_coords)

	# Movement
	Global.entity_positions.erase(old_coords)
	Global.entity_positions[new_coords] = self
	global_position = new_coords * CELL_SIZE + grid_offset
	grid_coords = new_coords
	moved.emit(old_coords, new_coords)
	if not floor_data:
		fell_off_map.emit()
	return true


func warp(new_coords: Vector2i) -> bool:
	if not initialized or immovable:
		return false

	var old_coords = grid_coords
	var floor_data = Global.floors.get_cell_tile_data(new_coords)

	# Check for walls
	var wall_data = Global.walls.get_cell_tile_data(new_coords)
	if wall_data and wall_data.get_custom_data("is_solid") and not can_walk_through_walls:
		Tiles.play_thump_sound(new_coords)
		return false

	# Testing if there is already another entity on the target location
	if Global.entity_positions.has(new_coords):
		return false

	# Movement
	Global.entity_positions.erase(old_coords)
	Global.entity_positions[new_coords] = self
	grid_coords = new_coords
	moved.emit(old_coords, new_coords)
	global_position = new_coords * CELL_SIZE + grid_offset
	if not floor_data:
		fell_off_map.emit()
	else:
		Tiles.play_walk_sound(new_coords)
	return true


func swap(swapping_with: GridEntity):
	if immovable:
		return
	var temp_coords = grid_coords
	var swap_coords = swapping_with.grid_coords
	Global.entity_positions[temp_coords] = swapping_with
	Global.entity_positions[swap_coords] = self
	grid_coords = swap_coords
	swapping_with.grid_coords = temp_coords
	global_position = swap_coords * CELL_SIZE + grid_offset
	swapping_with.global_position = temp_coords * CELL_SIZE + grid_offset
	moved.emit(temp_coords, swap_coords)
	swapping_with.moved.emit(swap_coords, temp_coords)


func get_valid_moves(allow_moving_into_entities = false) -> Array:
	var move_options = []
	if not initialized:
		return move_options
	for direction in [Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, -1), Vector2i(0, 1)]:
		var check_coords = grid_coords + direction
		if is_obstructed(check_coords, true, allow_moving_into_entities):
			continue

		# Nothing blocking movement in this direction.
		move_options.append(direction)
	return move_options


func is_obstructed(
	check_coords: Vector2i, check_floor = true, allow_moving_into_entities = false
) -> bool:
	if check_floor:
		var floor_data = Global.floors.get_cell_tile_data(check_coords)
		if not floor_data:
			return true

	var wall_data = Global.walls.get_cell_tile_data(check_coords)
	if wall_data and wall_data.get_custom_data("is_solid") and not can_walk_through_walls:
		return true

	if not allow_moving_into_entities:
		if Global.entity_positions.has(check_coords):
			return true
	return false


func try_attacking(entity):
	for direction in [Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, -1), Vector2i(0, 1)]:
		var check_coords = grid_coords + direction

		# Test for other bodies
		if (
			Global.entity_positions.has(check_coords)
			and Global.entity_positions[check_coords] == entity
		):
			hit(entity)
			return true
	return false


func hit(entity, damage := 1, allow_friendly_fire := false):
	if entity and entity.has_method("_on_hit") and (allow_friendly_fire or entity.team != team):
		slapped.emit(entity)

		damage = status_component.modify_outgoing_damage(damage)
		entity._on_hit(self, damage)


func _on_hit(attacker, damage := 1):
	if self == attacker or not attacker:
		return
	else:
		last_hit_by = attacker
		damage = status_component.modify_incoming_damage(damage)
		health_component.deal_damage(damage)
		var audio2D = AudioStreamPlayer2D.new()
		audio2D.global_position = global_position
		audio2D.bus = "SFX"
		audio2D.volume_db = 7.9
		get_tree().current_scene.add_child(audio2D)
		match true:
			_ when damage <= 1:
				audio2D.stream = preload("uid://dosciq8dj5usl")  # punch_hit_light.tres
			_ when damage > 1 && damage <= 2:
				audio2D.stream = preload("uid://2fur0mivnjub")  # meaty_slap_hit_medium.tres
			_:
				audio2D.stream = preload("uid://72s7l3iptt21")  # heavy_slam_heavy_hit.tres
		audio2D.play()
		audio2D.finished.connect(audio2D.queue_free)
		hurt.emit(attacker, damage)


func heal(heal_amount := 1):
	health_component.heal(heal_amount)


func harm(damage_amount := 1):
	health_component.deal_damage(damage_amount)


func inflict_status(_condition: StatusStrategy):
	pass


func on_turn_ended():
	var free_turn = status_component.on_turn_ended()
	if free_turn:
		pass


func on_death(is_despawning := false) -> void:
	if state == States.IDLE:
		var death_prevented = status_component.on_grid_entity_died(is_despawning)
		if death_prevented:
			return
		if not is_despawning:
			if is_instance_valid(last_hit_by) and last_hit_by is GridEntity:
				if soul_count > 0:
					last_hit_by.soul_count += soul_count
					last_hit_by.kills += 1
					last_hit_by.absorbed_souls.emit(global_position)
		Global.entity_positions.erase(grid_coords)
		state = States.DEAD
		died.emit(is_despawning)


func is_alive() -> bool:
	if health_component.health > 0:
		return true
	else:
		return false


func is_on_floor() -> bool:
	var floor_data = Global.floors.get_cell_tile_data(grid_coords)
	if not floor_data:
		return false
	# While we're at it, resolve floor effects
	if (
		floor_data.get_custom_data("affects_creatures")
		and floor_data.get_custom_data("material") == "conveyor"
	):
		var direction = floor_data.get_custom_data("direction")
		shift(direction)
	return true


func is_on_path_down() -> bool:
	var floor_data = Global.floors.get_cell_tile_data(grid_coords)
	if not floor_data:
		return false
	if (
		floor_data.get_custom_data("affects_creatures")
		and floor_data.get_custom_data("material") == "stairs"
	):
		return true
	return false


func is_in_darkness() -> bool:
	if status_component.has_status(StatusStrategy.Status_IDs.HIDDEN):
		return true
	if not Global.floors:
		return false
	if not Global.shade:
		return false
	var darkness_data = Global.shade.get_cell_tile_data(grid_coords)
	if not darkness_data:
		return false
	return true


func _on_skill_stack_component_gained_status(status: StatusStrategy) -> void:
	gain_status(status)


func gain_status(status: StatusStrategy):
	status_component.add_status(status)


func _on_info_button_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.is_released() and event.button_index == MOUSE_BUTTON_RIGHT:
			var new_creature_description = description_scene.instantiate() as CreatureDescription
			get_tree().current_scene.add_child(new_creature_description)
			#new_creature_description.icon.texture = icon.texture
			new_creature_description.creature_name.text = (
				"%s [color=GRAY](%s)" % [creature_name, get_parent().name]
			)
			new_creature_description.creature_desc.text = species_desc
			new_creature_description.set_status_descriptions(
				status_component.get_status_descriptions()
			)

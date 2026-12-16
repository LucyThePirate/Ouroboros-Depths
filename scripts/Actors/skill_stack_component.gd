extends Node2D

# TODO: Add spell counts/limited uses
# TODO: Tweak automatic usage to first require manual usage of skill
# TODO: Add automatic usage for manually attacking/getting hurt
# TODO: Rework reload to move spells in hand to the bottom of bag
# FIXME: Remove stack parts of the stack component. Hell, maybe rename it to "Magic component"

class_name SkillStackComponent

#signal used_skill
#signal queued_skill
signal crammed_skill
signal stack_full
signal started_execution
signal emptied_stack
signal awaited_directional_input
signal awaited_cursor_input
signal gained_status(status)
signal reload_started
signal skill_removed
signal tried_queueieng(skill_number)
signal tried_executing
signal tried_reloading

@export var max_uses_per_floor := 4
@onready var current_max_uses_per_floor := max_uses_per_floor
@export var hand_size := 4
@export var turns_to_reload := 5
var shuffle_turns := 0
@export var allow_skill_cramming := true
@export var preview_queue_skill_texture := Texture2D
@export var null_skill_texture := Texture2D
@export var reload_status: PackedScene
@onready var skill_icon_scene := preload("uid://c1t1yix0mdkeh")
var auto_boots_texture = preload("uid://c3a7a1aohdmuv")  # boots_icon.png
var auto_armor_texture = preload("uid://crrkmm8anlh1p")  # armor_icon.png
var auto_sword_texture = preload("uid://bvduxxa81xrbc")  # sword_icon.png
@export var text_scene: PackedScene
@onready var current_error_text

@onready var skill_bag = %HandCanvasLayer/AvailableSkills/PanelContainer/SkillBagButton as Button
@onready
var skill_bag_list = %HandCanvasLayer/SkillBagList/Control/VBoxContainer/ScrollContainer/HFlowContainer
@onready var skill_bag_prompt = (
	%HandCanvasLayer/SkillBagList/Control/VBoxContainer/RichTextLabel as RichTextLabel
)
@onready
var execute_prompt = %HandCanvasLayer/AvailableSkills/MarginContainer/CenterContainer/ExecutePrompt
var stack_icons = []
var skills = []
var auto_skill_move: SkillStrategy
var auto_skill_attack: SkillStrategy
var auto_skill_hurt: SkillStrategy
var total_skill_count := 0
var stack = []
var current_uses_per_floor := 0
var deck = []
var hand = []
var current_skill: SkillStrategy
enum States {
	IDLE, DEAD, EXECUTING_STACK, AWAITING_DIRECTIONAL_INPUT, AWAITING_CURSOR_INPUT, RELOADING
}
var state = States.IDLE
var grid_entity: GridEntity
var turn_component: TurnComponent
var grid_entity_is_player := false

var moved_by_skill := false
var used_auto_skill_this_turn := false


func _ready() -> void:
	show()
	#%Stack.hide()
	%HandCanvasLayer/SkillBagList.hide()


func initialize(grid_entity_parent: GridEntity, is_player: bool, new_turn_component: TurnComponent):
	grid_entity = grid_entity_parent
	grid_entity.descended.connect(on_next_floor_reached)
	grid_entity.died.connect(func(_is_despawning): %HandCanvasLayer.hide())
	%HandCanvasLayer.visible = is_player
	grid_entity_is_player = is_player
	if not is_player:
		%Stack.hide()
	turn_component = new_turn_component
	turn_component.turn_ended.connect(_update_turn_cooldown)
	grid_entity.moved.connect(_on_grid_entity_moved)
	skills = Debug.find_children_in_group(self, "Skill", false)
	for hand_count in range(hand_size):
		var new_skill_icon = skill_icon_scene.instantiate()
		%HandIconHolder.add_child(new_skill_icon)
	_shuffle_skills()


func reload_deck() -> bool:
	if state == States.IDLE:  # and stack.is_empty():
		#print("%s is reloading!" % [grid_entity.name])
		if grid_entity_is_player:
			$ReloadStart.play()
			$Reload.emitting = true
		reload_started.emit()
		state = States.RELOADING
		hand = []
		deck = []
		shuffle_turns = turns_to_reload
		_update_hand_visuals()
		_update_cooldown_visuals()
		_update_stack_visuals()
		var new_status = reload_status.instantiate() as StatusStrategy
		add_child(new_status)
		gained_status.emit(new_status)
		return true
	return false


func can_queue_skill(skill_number) -> bool:
	if state == States.RELOADING:
		_display_error("Reloading!")
		return false
	if hand.is_empty() or not hand[skill_number]:
		reload_deck()
		return false
	if hand[skill_number].current_count <= 0:
		return false
	if allow_skill_cramming:
		if not is_full():
			return true
	elif current_uses_per_floor + hand[skill_number].uses_per_floor <= current_max_uses_per_floor:
		return true
	return false


func queue_skill(skill_number) -> bool:
	if can_queue_skill(skill_number):
		if %SkillAdded:
			%SkillAdded.pitch_scale = 0.7 + (0.20 * stack.size())
			%SkillAdded.play()
		_update_cooldown_visuals()
		if $Stack:
			$Stack.show()
		var new_skill = hand[skill_number]
		if not new_skill:
			return false
		match new_skill.automatic_mode:
			SkillStrategy.AutomaticMode.MANUAL:
				stack.append(new_skill)
			SkillStrategy.AutomaticMode.AUTO_MOVE:
				auto_skill_move = new_skill
				if grid_entity.walked.is_connected(use_skill):
					grid_entity.walked.disconnect(use_skill)
				grid_entity.walked.connect(use_skill.bind(auto_skill_move))
				new_skill.current_count = 0
				emptied_stack.emit()
			SkillStrategy.AutomaticMode.AUTO_ATTACK:
				auto_skill_attack = new_skill
				if grid_entity.manually_hit_entity.is_connected(use_skill):
					grid_entity.manually_hit_entity.disconnect(use_skill)
				grid_entity.manually_hit_entity.connect(use_skill.bind(auto_skill_attack))
				new_skill.current_count = 0
				emptied_stack.emit()
			SkillStrategy.AutomaticMode.AUTO_HURT:
				auto_skill_hurt = new_skill
				if grid_entity.hurt.is_connected(use_skill_on_hurt):
					grid_entity.hurt.disconnect(use_skill_on_hurt)
				grid_entity.hurt.connect(use_skill_on_hurt.bind(auto_skill_hurt))
				new_skill.current_count = 0
				emptied_stack.emit()
		new_skill.on_skill_queued()
		_update_stack_visuals()
		if new_skill.current_count <= 0:
			new_skill = null
			if not deck.is_empty():
				_draw_skill_into_hand(skill_number)
		_update_hand_visuals()

		return true
	else:
		if is_full():
			_display_error("Stack is full!")
	return false


func is_full() -> bool:
	if current_uses_per_floor >= current_max_uses_per_floor:
		return true
	return false


func can_execute_stack() -> bool:
	if stack.is_empty() or (state != States.IDLE):
		return false
	return true


func execute_stack() -> bool:
	grid_entity.moved_by_skill = false
	if not can_execute_stack():
		if stack.is_empty():
			#_display_error("Stack is empty!")
			pass
		elif state == States.RELOADING:
			_display_error("Reloading!")
		return false
	state = States.EXECUTING_STACK
	for skill in stack:
		skill.on_stack_execution_started(grid_entity)
	started_execution.emit()
	_handle_stack_execution()
	return true


func _handle_stack_execution():
	_update_stack_visuals()
	if %HandCanvasLayer:
		%HandCanvasLayer.hide()
	if stack.is_empty():
		state = States.IDLE
		if grid_entity_is_player:
			%HandCanvasLayer.show()
		emptied_stack.emit()
		_update_cooldown_visuals()
		for skill in skills:
			skill.on_stack_execution_finished(grid_entity)
		if not grid_entity_is_player:
			await get_tree().create_timer(1).timeout
		return
	if not grid_entity_is_player:
		await get_tree().create_timer(0.25).timeout
	current_skill = stack.pop_front() as SkillStrategy
	if not current_skill.is_connected("moved_self", _on_moved_by_skill):
		current_skill.connect("moved_self", _on_moved_by_skill)
	#%StackIconHolder.get_child(0).get_child(0).get_child(0).show()
	if await current_skill.ready_skill(grid_entity):
		await get_tree().create_timer(0.1).timeout
		#await current_skill.skill_finished
		_handle_stack_execution()

	elif current_skill.state == SkillStrategy.States.AWAITING_DIRECTION:
		state = States.AWAITING_DIRECTIONAL_INPUT
		awaited_directional_input.emit()

	elif current_skill.state == SkillStrategy.States.AWAITING_CURSOR:
		state = States.AWAITING_CURSOR_INPUT
		awaited_cursor_input.emit()


func flip_execute_prompt(is_flipped := true):
	if is_flipped:
		%ExecuteText.scale.x = -1.0
	else:
		%ExecuteText.scale.x = 1.0


func reverse_stack_order():
	stack.reverse()
	_update_stack_visuals()


func _on_moved_by_skill():
	grid_entity.moved_by_skill = true


func _on_grid_entity_moved(old_coords: Vector2i, new_coords: Vector2i):
	for skill in stack:
		skill.on_grid_entity_moved(old_coords, new_coords)


func _on_gained_status(status: StatusStrategy):
	gained_status.emit(status)


func add_skill(new_skill: SkillStrategy):
	new_skill.reparent(self)
	skills.append(new_skill)
	deck.push_back(new_skill)
	total_skill_count += 1
	_update_hand_visuals()


func remove_skill(new_skill: SkillStrategy) -> bool:
	var existing_skill = find_skill_by_ID(new_skill.skill_ID)
	if existing_skill and existing_skill.count >= 1 and existing_skill.current_count >= 1:
		existing_skill.count -= 1
		existing_skill.current_count -= 1
		deck.remove_at(deck.find(existing_skill))
		#new_skill.queue_free()
		total_skill_count -= 1
		#if existing_skill.count <= 0:
		#existing_skill.queue_free()
		#_shuffle_skills()
		_update_hand_visuals()
		_on_skill_bag_list_close_requested()
		skill_removed.emit()
		return true
	else:
		# Couldn't remove skill
		return false


func use_skill(direction: Vector2i, skill: SkillStrategy):
	if used_auto_skill_this_turn:
		return
	used_auto_skill_this_turn = true
	skill.set_direction(direction)
	skill.use_skill(grid_entity)


func use_skill_on_hurt(attacker: GridEntity, _damage_amount, skill: SkillStrategy):
	if not grid_entity.is_alive():
		return
	var direction = attacker.grid_coords - grid_entity.grid_coords
	use_skill(direction, skill)


func find_skill_by_ID(skill_ID := SkillStrategy.SkillIDs.NONE, group = skills) -> SkillStrategy:
	for skill in group:
		if skill.skill_ID == skill_ID and skill_ID != SkillStrategy.SkillIDs.NONE:
			return skill
	return null


func set_direction(moveDirection: Vector2i):
	current_skill.set_direction(moveDirection)
	state = States.EXECUTING_STACK
	current_skill.use_skill(grid_entity)
	if current_skill.state == SkillStrategy.States.PLAYING_ANIMATION:
		await current_skill.skill_finished
	_handle_stack_execution()


func move_cursor(moveDirection: Vector2i):
	current_skill.move_cursor(moveDirection, grid_entity)


func set_cursor_position(cursor_position: Vector2i):
	current_skill.set_cursor_position(cursor_position, grid_entity)
	#if set_cursor_only:
	#return
	#state = States.EXECUTING_STACK
	#current_skill.use_skill(grid_entity)
	#if current_skill.state == SkillStrategy.States.PLAYING_ANIMATION:
	#await current_skill.skill_finished
	#_handle_stack_execution()


func accept_cursor():
	current_skill.use_skill(grid_entity)
	state = States.EXECUTING_STACK
	_handle_stack_execution()


func _on_emptied_stack() -> void:
	#if not grid_entity_is_player:
	#$Stack.hide()
	pass
	#%StackIconHolder.get_child(0).get_child(0).get_child(0).hide()


func _shuffle_skills() -> void:
	state = States.IDLE
	deck = []
	#stack = []
	hand = []
	hand.resize(hand_size)
	hand.fill(null)
	total_skill_count = 0
	for skill in skills:
		if skill.current_count <= 0:
			continue
		total_skill_count += 1
		deck.append(skill)
	deck.shuffle()
	for hand_index in range(hand_size):
		if not _draw_skill_into_hand(hand_index):
			break
	_update_hand_visuals()
	_update_stack_visuals()


func _draw_skill_into_hand(hand_index: int) -> bool:
	if deck.is_empty() or hand_index >= hand.size():
		return false
	else:
		var new_skill = deck.pop_front() as SkillStrategy
		hand[hand_index] = new_skill
		if not new_skill.is_connected("gained_status", _on_gained_status):
			new_skill.connect("gained_status", _on_gained_status)
		new_skill.on_skill_drawn(grid_entity)
		total_skill_count -= 1
		return true


func on_next_floor_reached() -> void:
	for skill in skills:
		skill.on_next_floor_reached()
	stack = []
	current_uses_per_floor = 0
	current_max_uses_per_floor = max_uses_per_floor
	auto_skill_move = null
	auto_skill_attack = null
	auto_skill_hurt = null
	if grid_entity.walked.is_connected(use_skill):
		grid_entity.walked.disconnect(use_skill)
	if grid_entity.manually_hit_entity.is_connected(use_skill):
		grid_entity.manually_hit_entity.disconnect(use_skill)
	if grid_entity.hurt.is_connected(use_skill_on_hurt):
		grid_entity.hurt.disconnect(use_skill_on_hurt)
	_shuffle_skills()


func _update_stack_visuals() -> void:
	#if not grid_entity_is_player:
	#return
	if current_uses_per_floor == current_max_uses_per_floor:
		%StackSizeLabel.text = (
			"[color=yellow]%s/%s[/color]" % [current_uses_per_floor, current_max_uses_per_floor]
		)
	elif current_max_uses_per_floor > max_uses_per_floor:
		%StackSizeLabel.text = (
			"[color=orange]%s/%s[/color]" % [current_uses_per_floor, current_max_uses_per_floor]
		)
	else:
		%StackSizeLabel.text = "%s/%s" % [current_uses_per_floor, current_max_uses_per_floor]
	execute_prompt.visible = false
	if can_execute_stack():
		execute_prompt.visible = true

	for stack_icon in stack_icons:
		stack_icon.queue_free()
	stack_icons = []

	for stack_item in range(stack.size()):
		var new_stack_icon = skill_icon_scene.instantiate() as SkillIcon
		stack_icons.append(new_stack_icon)
		new_stack_icon.set_skill(stack[stack_item], SkillIcon.IconPositions.STACK)
		%StackIconHolder.add_child(new_stack_icon)
		#%StackIconHolder.get_child(stack_item).get_child(0).texture = (
		#stack[stack_item].icon.texture
		#)


func _update_hand_visuals() -> void:
	if not grid_entity_is_player:
		return
	skill_bag.text = "x%s" % total_skill_count
	for skill in range(hand_size):
		var hand_skill_icon = %HandIconHolder.get_child(skill) as SkillIcon
		if hand.size() <= skill or not hand[skill] or hand[skill].current_count <= 0:
			hand_skill_icon.set_skill(null, SkillIcon.IconPositions.HAND)
			continue
		hand_skill_icon.set_skill(hand[skill], SkillIcon.IconPositions.HAND)
		if not hand_skill_icon.is_connected("right_clicked", hand[skill].display_skill_info):
			hand_skill_icon.right_clicked.connect(hand[skill].display_skill_info)
		if not hand_skill_icon.is_connected("left_clicked", try_queueing):
			hand_skill_icon.left_clicked.connect(try_queueing.bind(skill))
	if deck.is_empty():
		%NextSkillPreview.texture = null_skill_texture
	else:
		%NextSkillPreview.texture = deck.front().icon.texture
	if auto_skill_attack:
		%AutoSkillAttack.texture = auto_skill_attack.icon.texture
	else:
		%AutoSkillAttack.texture = auto_sword_texture
	if auto_skill_move:
		%AutoSkillMove.texture = auto_skill_move.icon.texture
	else:
		%AutoSkillMove.texture = auto_boots_texture
	if auto_skill_hurt:
		%AutoSkillHurt.texture = auto_skill_hurt.icon.texture
	else:
		%AutoSkillHurt.texture = auto_armor_texture


func try_queueing(skill_number):
	tried_queueieng.emit(skill_number)


func _update_turn_cooldown():
	if state == States.RELOADING:
		shuffle_turns -= 1
		if shuffle_turns <= 0:
			state = States.IDLE
			if %HandCanvasLayer.visible:
				$ReloadEnd.play()
			_shuffle_skills()
	if state == States.IDLE:
		for hand_index in range(hand.size()):
			if not hand[hand_index]:
				_draw_skill_into_hand(hand_index)

				break
	_update_cooldown_visuals()
	_update_stack_visuals()
	_update_hand_visuals()
	used_auto_skill_this_turn = false


func _update_cooldown_visuals():
	if not grid_entity_is_player:
		return
	if state == States.RELOADING:
		%TurnsTilReloadText.show()
		if shuffle_turns != 1:
			%TurnsTilReloadText.text = "%s turns 'til reload complete" % shuffle_turns
		else:
			%TurnsTilReloadText.text = "%s turn 'til reload complete" % shuffle_turns
		return
	else:
		%TurnsTilReloadText.hide()


func _on_info_button_1_pressed() -> void:
	if hand[0]:
		hand[0].display_skill_info()


func _on_info_button_2_pressed() -> void:
	if hand[1]:
		hand[1].display_skill_info()


func _on_info_button_3_pressed() -> void:
	if hand[2]:
		hand[2].display_skill_info()


func _on_info_button_4_pressed() -> void:
	if hand[3]:
		hand[3].display_skill_info()


func _on_skill_bag_button_pressed() -> void:
	if not %HandCanvasLayer/SkillBagList.visible:
		skill_bag_prompt.text = "Click: view skill info"
		var skills_in_display = []
		var skill_counts = {}
		for skill in deck:
			var existing_skill = find_skill_by_ID(skill.skill_ID, skills_in_display)
			if existing_skill:
				skill_counts[existing_skill] += 1
			else:
				skills_in_display.append(skill)
				skill_counts[skill] = 1
		skills_in_display.sort_custom(func(a, b): return a.skill_ID < b.skill_ID)
		for skill in skills_in_display:
			var new_skill_icon = skill_icon_scene.instantiate()
			new_skill_icon.clicked.connect(skill.display_skill_info)
			new_skill_icon.set_skill(skill, SkillIcon.IconPositions.BAG)
			skill_bag_list.add_child(new_skill_icon)
		skill_bag_list.get_children().shuffle()
		%HandCanvasLayer/SkillBagList.show()
		$OpenBag.play()
		%SkillDescriptionMusic.play()
		Global.UI_opened.emit()
	else:
		_on_skill_bag_list_close_requested()


func _on_skill_bag_list_close_requested() -> void:
	%HandCanvasLayer/SkillBagList.hide()
	$CloseBag.play()
	%SkillDescriptionMusic.stop()
	for skill in skill_bag_list.get_children():
		skill.queue_free()
	Global.UI_closed.emit()


func open_skill_bag_for_skill_removal():
	if not %HandCanvasLayer/SkillBagList.visible:
		skill_bag_prompt.text = "Left click: remove skill\nRight click: view skill info"
		var skills_in_display = []
		var skill_counts = {}
		for skill in deck:
			var existing_skill = find_skill_by_ID(skill.skill_ID, skills_in_display)
			if existing_skill:
				skill_counts[existing_skill] += 1
			else:
				skills_in_display.append(skill)
				skill_counts[skill] = 1
		skills_in_display.sort_custom(func(a, b): return a.skill_ID < b.skill_ID)
		for skill in skills_in_display:
			var new_skill_icon = skill_icon_scene.instantiate()
			new_skill_icon.left_clicked.connect(remove_skill.bind(skill))
			new_skill_icon.right_clicked.connect(skill.display_skill_info)
			new_skill_icon.set_skill(skill, SkillIcon.IconPositions.BAG)
			skill_bag_list.add_child(new_skill_icon)
		skill_bag_list.get_children().shuffle()
		%HandCanvasLayer/SkillBagList.show()
		$OpenBag.play()
		Global.UI_opened.emit()
	#else:
	#_on_skill_bag_list_close_requested()


func _on_close_skill_bag_pressed() -> void:
	_on_skill_bag_list_close_requested()


func _display_error(error_msg: String):
	if not grid_entity.is_in_group("Player"):
		return
	$Error.play()
	if not current_error_text:
		var new_text_scene = text_scene.instantiate() as TextComponent
		current_error_text = new_text_scene
		new_text_scene.global_position = grid_entity.global_position
		get_tree().current_scene.add_child(new_text_scene)
		new_text_scene.set_error_text(error_msg)


func _on_execute_button_pressed() -> void:
	tried_executing.emit()


func _on_reload_button_pressed() -> void:
	tried_reloading.emit()

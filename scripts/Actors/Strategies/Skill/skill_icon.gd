extends PanelContainer

class_name SkillIcon

signal clicked
signal left_clicked
signal right_clicked

@onready var reload_texture = %TextureRect.texture

@export var border_default_texture = preload("uid://73gcb7ha8dq4")
@export var border_cursor_texture = preload("uid://bxkca84uofc70")
@export var border_directional_texture = preload("uid://kbypq2vn6bka")

var sword_icon = preload("uid://bqtuol0db5v6p")  # mini_sword.png
var shield_icon = preload("uid://dp42c3j6fba04")  # mini_shield.png
var boots_icon = preload("uid://du46fy0fwtivk")  # mini_boots.png

enum IconPositions { HAND, BAG, STACK, METAMORPHOSIS }
var icon_position := IconPositions.HAND


func set_skill(new_skill: SkillStrategy, new_position := IconPositions.HAND):
	icon_position = new_position
	if not new_skill:
		set_icon_texture(null)
		set_text("Nothing...")
		update_border(null)
	else:
		set_icon_texture(new_skill.icon.texture)
		set_count(new_skill.current_count)
		set_text(new_skill.skill_name)
		update_border(new_skill)
	match new_position:
		IconPositions.HAND:
			%NameLabel.show()
			%CountLabel.show()
		IconPositions.STACK:
			%NameLabel.hide()
			%CountLabel.show()
		IconPositions.BAG:
			%NameLabel.show()
			%CountLabel.show()
		IconPositions.METAMORPHOSIS:
			%NameLabel.show()
			%CountLabel.show()


func update_border(skill: SkillStrategy):
	if not skill:
		%BorderTexture.texture = null
		return
	match skill.skill_type:
		SkillStrategy.SkillTypes.DEFAULT:
			%BorderTexture.texture = border_default_texture
		SkillStrategy.SkillTypes.CURSOR:
			%BorderTexture.texture = border_cursor_texture
		SkillStrategy.SkillTypes.DIRECTIONAL:
			%BorderTexture.texture = border_directional_texture
		_:
			%BorderTexture.texture = null
	match skill.rarity:
		SkillStrategy.SkillRarities.CURSE:
			%BorderTexture.self_modulate = Color.BLACK
		SkillStrategy.SkillRarities.COMMON:
			%BorderTexture.self_modulate = Color.LIME
		SkillStrategy.SkillRarities.RARE:
			%BorderTexture.self_modulate = Color.PURPLE
		SkillStrategy.SkillRarities.RAINBOW:
			%BorderTexture.self_modulate = Color.YELLOW
	match skill.automatic_mode:
		SkillStrategy.AutomaticMode.MANUAL:
			%AutoIcon.hide()
		SkillStrategy.AutomaticMode.AUTO_MOVE:
			%AutoIcon.show()
			%AutoIcon.texture = boots_icon
		SkillStrategy.AutomaticMode.AUTO_HURT:
			%AutoIcon.show()
			%AutoIcon.texture = shield_icon
		SkillStrategy.AutomaticMode.AUTO_ATTACK:
			%AutoIcon.show()
			%AutoIcon.texture = sword_icon


func set_icon_texture(new_icon: Texture2D):
	if not new_icon:
		%TextureRect.texture = reload_texture
		%CountLabel.hide()
	else:
		%AutoIcon.show()
		%TextureRect.texture = new_icon


func set_count(new_count := 1):
	if new_count == 1:
		%CountLabel.hide()
		%CountLabel.text = ""
	else:
		%CountLabel.show()
		%CountLabel.text = "x%s" % new_count


func set_text(new_text := ""):
	%NameLabel.text = new_text


func _on_button_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		clicked.emit()
		if event.is_released() and event.button_index == MOUSE_BUTTON_LEFT:
			left_clicked.emit()
		if event.is_released() and event.button_index == MOUSE_BUTTON_RIGHT:
			right_clicked.emit()

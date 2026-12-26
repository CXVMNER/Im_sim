extends Control
## Key rebinding page, opened from Options. Built in code.

const GAME_SETTINGS = preload("res://scripts/game_settings.gd")

signal closed

var settings_path := ""
var _buttons := {}
var _waiting_for := ""


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var backdrop := ColorRect.new()
	backdrop.color = Color(0, 0, 0, 0.85)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(backdrop)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	center.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	panel.add_child(box)

	var title := Label.new()
	title.text = "CONTROLS"
	title.add_theme_font_size_override("font_size", 30)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(520, 400)
	scroll.follow_focus = true
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("v_separation", 6)
	scroll.add_child(grid)
	for entry in GAME_SETTINGS.ACTIONS:
		var label := Label.new()
		label.text = entry[1]
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(label)
		var button := Button.new()
		button.custom_minimum_size = Vector2(230, 34)
		button.pressed.connect(_start_waiting.bind(entry[0]))
		grid.add_child(button)
		_buttons[entry[0]] = button

	for item in [["Reset to defaults", _reset], ["Back", _back]]:
		var button := Button.new()
		button.text = item[0]
		button.custom_minimum_size = Vector2(0, 40)
		button.pressed.connect(item[1])
		box.add_child(button)

	visibility_changed.connect(_refresh)
	_refresh()


func focus_first() -> void:
	_buttons[GAME_SETTINGS.ACTIONS[0][0]].grab_focus()


func _refresh() -> void:
	_waiting_for = ""
	for action in _buttons:
		_buttons[action].text = GAME_SETTINGS.binding_text(action)


func _start_waiting(action: String) -> void:
	_refresh()
	_waiting_for = action
	_buttons[action].text = "Press a key... (Esc cancels)"


func _input(event: InputEvent) -> void:
	if _waiting_for == "" or not is_visible_in_tree():
		return
	if not (event is InputEventKey or event is InputEventMouseButton):
		return
	# Swallow it, so the key being assigned doesn't also act on the game or the menu
	get_viewport().set_input_as_handled()
	if not event.pressed or event.is_echo():
		return
	var action := _waiting_for
	var escape: bool = event is InputEventKey and (event.physical_keycode == KEY_ESCAPE or event.keycode == KEY_ESCAPE)
	if not escape:
		GAME_SETTINGS.rebind(settings_path, action, event)
	_refresh()
	_buttons[action].grab_focus()


func _reset() -> void:
	GAME_SETTINGS.reset_bindings(settings_path)
	_refresh()


func _back() -> void:
	closed.emit()

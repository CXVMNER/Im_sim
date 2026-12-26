extends RefCounted
## Audio channels, key bindings and the key names written on level signs.

## [action, name shown on the Controls page]. Pause stays on Esc so the menu can't be lost.
const ACTIONS := [
	["move_forward", "Move forward"], ["move_backward", "Move back"],
	["move_left", "Move left"], ["move_right", "Move right"],
	["jump", "Jump"], ["sprint", "Sprint"], ["crouch", "Crouch"],
	["attack", "Attack"], ["interact", "Interact / grab"], ["interact_2", "Throw"],
	["weapon_one", "Rapid blaster"], ["weapon_two", "Scatter blaster"], ["weapon_three", "Sword"],
	["weapon_holster", "Holster"], ["weapon_next", "Next weapon"], ["weapon_previous", "Previous weapon"],
]
## Key names typed into level signs, and the action each one stands for
const SIGN_KEYS := {
	"W": "move_forward", "S": "move_backward", "A": "move_left", "D": "move_right",
	"Space": "jump", "C": "crouch", "Ctrl": "crouch", "E": "interact", "F": "interact_2",
	"1": "weapon_one", "2": "weapon_two",
}

static var _watching := false


## Creates the Music and SFX channels and sends every sound player to one of them
static func setup_audio() -> void:
	for bus_name in ["Music", "SFX"]:
		if AudioServer.get_bus_index(bus_name) < 0:
			AudioServer.add_bus()
			var index := AudioServer.bus_count - 1
			AudioServer.set_bus_name(index, bus_name)
			AudioServer.set_bus_send(index, "Master")


## Watches for new nodes, so levels and spawned sounds are handled as they appear
static func watch_tree() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or _watching:
		return
	_watching = true
	tree.node_added.connect(_on_node_added)
	_visit(tree.root)


static func _visit(node: Node) -> void:
	_on_node_added(node)
	for child in node.get_children():
		_visit(child)


static func _on_node_added(node: Node) -> void:
	if node is AudioStreamPlayer or node is AudioStreamPlayer3D or node is AudioStreamPlayer2D:
		var stream: AudioStream = node.stream
		var is_music := stream != null and stream.resource_path.begins_with("res://sounds/music/")
		node.bus = &"Music" if is_music else &"SFX"
	elif node is Label3D and "[" in node.text:
		_update_sign(node)


# ---------------------------------------------------------------- BINDINGS

static func apply_bindings(path: String) -> void:
	InputMap.load_from_project_settings()
	var config := ConfigFile.new()
	if config.load(path) != OK or not config.has_section("bindings"):
		return
	for action in config.get_section_keys("bindings"):
		if not InputMap.has_action(action):
			continue
		InputMap.action_erase_events(action)
		for code in config.get_value("bindings", action):
			InputMap.action_add_event(action, _decode(code))


## Gives the key to this action and takes it away from any other action that had it
static func rebind(path: String, action: String, event: InputEvent) -> void:
	var code := _encode(event)
	var config := ConfigFile.new()
	config.load(path)
	for entry in ACTIONS:
		var other: String = entry[0]
		var codes: Array = InputMap.action_get_events(other).map(_encode)
		if other == action:
			config.set_value("bindings", other, [code])
		elif code in codes:
			codes.erase(code)
			config.set_value("bindings", other, codes)
	config.save(path)
	apply_bindings(path)
	refresh_signs()


static func reset_bindings(path: String) -> void:
	var config := ConfigFile.new()
	config.load(path)
	if config.has_section("bindings"):
		config.erase_section("bindings")
	config.save(path)
	apply_bindings(path)
	refresh_signs()


## Keys are saved as "K<physical keycode>", mouse buttons as "M<button>"
static func _encode(event: InputEvent) -> String:
	if event is InputEventMouseButton:
		return "M%d" % event.button_index
	var key := event as InputEventKey
	return "K%d" % (key.physical_keycode if key.physical_keycode != KEY_NONE else key.keycode)


static func _decode(code: String) -> InputEvent:
	var number := code.substr(1).to_int()
	if code.begins_with("M"):
		var mouse := InputEventMouseButton.new()
		mouse.button_index = number as MouseButton
		return mouse
	var key := InputEventKey.new()
	key.physical_keycode = number as Key
	return key


static func event_name(event: InputEvent) -> String:
	if event is InputEventMouseButton:
		var names := {MOUSE_BUTTON_LEFT: "LMB", MOUSE_BUTTON_RIGHT: "RMB", MOUSE_BUTTON_MIDDLE: "MMB",
				MOUSE_BUTTON_WHEEL_UP: "Wheel up", MOUSE_BUTTON_WHEEL_DOWN: "Wheel down"}
		return names.get(event.button_index, "Mouse %d" % event.button_index)
	if event is InputEventKey:
		var code: Key = event.physical_keycode if event.physical_keycode != KEY_NONE else event.keycode
		return OS.get_keycode_string(code)
	return "?"


static func binding_text(action: String) -> String:
	var names := InputMap.action_get_events(action).filter(
			func(e): return e is InputEventKey or e is InputEventMouseButton).map(event_name)
	return "Unbound" if names.is_empty() else " / ".join(names)


# ---------------------------------------------------------------- SIGNS

static func refresh_signs() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	for label in tree.root.find_children("*", "Label3D", true, false):
		if label.has_meta("sign_text") or "[" in label.text:
			_update_sign(label)


## Rewrites "[E]" and friends, but only for actions the player has moved
static func _update_sign(label: Label3D) -> void:
	if not label.has_meta("sign_text"):
		label.set_meta("sign_text", label.text)
	var text: String = label.get_meta("sign_text")
	text = text.replace("[C] or [Ctrl]", "[C/Ctrl]")
	var regex := RegEx.create_from_string("\\[([^\\]]+)\\]")
	var out := ""
	var from := 0
	for found in regex.search_all(text):
		var key := found.get_string(1)
		var action: String = SIGN_KEYS.get("C" if key == "C/Ctrl" else key, "")
		var shown := "[C] or [Ctrl]" if key == "C/Ctrl" else found.get_string()
		if action != "" and _is_changed(action):
			shown = "[%s]" % binding_text(action)
		out += text.substr(from, found.get_start() - from) + shown
		from = found.get_end()
	label.text = out + text.substr(from)


static func _is_changed(action: String) -> bool:
	var setting: Dictionary = ProjectSettings.get_setting("input/" + action, {})
	var original: Array = setting.get("events", []).filter(
			func(e): return e is InputEventKey or e is InputEventMouseButton).map(_encode)
	return InputMap.action_get_events(action).map(_encode) != original

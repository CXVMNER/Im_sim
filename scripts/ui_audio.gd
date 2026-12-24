extends RefCounted

const SELECT_SOUND: AudioStream = preload("res://sounds/Select.wav")

static func play_select() -> AudioStreamPlayer:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		push_error("UIAudio.play_select() requires a SceneTree.")
		return null
	var player := AudioStreamPlayer.new()
	player.stream = SELECT_SOUND
	player.process_mode = Node.PROCESS_MODE_ALWAYS
	tree.root.add_child(player)
	player.finished.connect(player.queue_free)
	player.play()
	return player

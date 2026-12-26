extends StaticBody3D
## A wall terminal that shuts down the listed robots for a short time.

@export var targets: Array[NodePath] = []
@export var duration := 20.0

var _time_left := 0.0

@onready var _label: Label3D = $Label3D
@onready var _screen: MeshInstance3D = $Screen

func _ready() -> void:
	$InteractableComponent.interacted.connect(activate)
	_refresh()

func activate() -> void:
	if _time_left > 0.0:
		return
	_time_left = duration
	for path in targets:
		var enemy := get_node_or_null(path)
		if enemy and enemy.has_method("disable"):
			enemy.disable(duration)
	_refresh()

func _physics_process(delta: float) -> void:
	if _time_left > 0.0:
		_time_left = maxf(_time_left - delta, 0.0)
		_refresh()

func _refresh() -> void:
	var active := _time_left > 0.0
	_label.text = "VAULT SECURITY\nOFFLINE %ds" % ceili(_time_left) if active else "VAULT SECURITY\nONLINE"
	_label.modulate = Color(0.4, 1.0, 0.5) if active else Color(1.0, 0.45, 0.35)
	(_screen.material_override as StandardMaterial3D).albedo_color = _label.modulate

func get_interaction_prompt(player: Player) -> String:
	if _time_left > 0.0:
		return "Vault security offline"
	var key := "E"
	if player and player.has_method("action_hint"):
		key = player.action_hint("interact", "E")
	return "Press [%s] to shut down vault security" % key

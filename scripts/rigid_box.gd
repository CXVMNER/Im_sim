extends RigidBody3D

class_name RigidBox

@export var groundDampSpeed: float = 1.0
## A hit faster than this (m/s) is loud enough for robots to come and look
@export var noise_min_speed := 4.0
@export var noise_radius := 12.0

var _last_speed := 0.0

func _ready() -> void:
	contact_monitor = true
	body_entered.connect(_on_body_entered)

func _physics_process(_delta: float) -> void:
	_last_speed = linear_velocity.length()

func _on_body_entered(_body: Node) -> void:
	if _last_speed < noise_min_speed:
		return
	for enemy in get_tree().get_nodes_in_group("enemies"):
		if enemy.global_position.distance_to(global_position) <= noise_radius and enemy.has_method("hear_noise"):
			enemy.hear_noise(global_position)

#func _physics_process(delta):
#	if get_colliding_bodies().size() > 0:
#		linear_velocity = lerp(linear_velocity, Vector3.ZERO, groundDampSpeed * delta)

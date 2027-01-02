class_name Carapace
extends CharacterBody3D
## A shelled beast. Nearly blind, sharp-eared. It charges at noise in a straight line and
## knocks itself senseless on walls. Its model, shape and voice are nodes in carapace.tscn.

enum Mode { SLEEP, LISTEN, CHARGE, RECOVER, STUNNED, DEAD }

@export_group("Toughness")
@export var health := 60.0
@export var stunned_damage_mult := 3.0
@export_group("Charge")
@export var charge_speed := 9.0
@export var charge_damage := 30
@export var charge_max_distance := 30.0
@export var windup_time := 1.5   # listens this long before it goes
@export var stun_time := 3.0
@export var recover_time := 1.5
@export var calm_time := 4.0     # quiet this long and it dozes off again
@export_group("Stairs")
@export var use_stair_stepping := true
@export var max_step_height := 0.3
@export var smooth_step_visuals := true
@export_group("Hearing footsteps")
@export var wake_crouched := 1.5
@export var wake_walking := 3.0
@export var wake_running := 8.0
@export var track_range := 12.0  # once awake, how far it follows someone moving upright

const RADIUS := 0.9 # matches the capsule in the scene
const CLIPS := ["sleep", "listen", "charge", "recover", "stunned", "death"]
const BLEND := 0.3
const LIDS := ["lid_l", "lid_r", "lid_low_l", "lid_low_r"] # upper pair, lower pair
const LID_OPEN := 1.15      # radians each lid rolls away from the middle of the eye
const BLINK_TIME := 0.18
const STEP_SMOOTH_LIMIT := 0.5

var mode: Mode = Mode.SLEEP
var is_dead := false
# The HUD reads these the same way it reads a robot's
var state: int = Enemy.State.IDLE
var awareness := 0.0
var _sees_player := false

var _target := Vector3.ZERO
var _will_charge := false
var _timer := 0.0
var _charge_dir := Vector3.ZERO
var _charged := 0.0
var _hit_player := false
var _blocked_message_ms := -5000

var _animation: AnimationPlayer
var _skeleton: Skeleton3D
var _shut := 1.0            # 0 wide open, 1 closed
var _blink := 0.0           # seconds left of the current blink
var _next_blink := 2.0
var _throat_material: StandardMaterial3D
var _snapped_to_stairs_last_frame := false
var _last_frame_was_on_floor := -INF
var _model_rest_y := 0.0
var _model_smoothing := false
var _model_saved_y := 0.0
var _stepped_this_frame := false
# One player per sound, each set up in carapace.tscn
@onready var _sounds := {
	"growl": $GrowlAudioStreamPlayer3D,
	"roar": $RoarAudioStreamPlayer3D,
	"slam": $SlamAudioStreamPlayer3D,
	"clank": $ClankAudioStreamPlayer3D,
}
@onready var _model: Node3D = $Model


func _ready() -> void:
	add_to_group("enemies")
	_prepare_model()
	_model_rest_y = _model.position.y
	_set_mode(Mode.SLEEP)


# ---------------------------------------------------------------- SENSES

## Called for gunshots, sword swings, thrown boxes and robots raising the alarm
func hear_noise(pos: Vector3) -> void:
	if mode in [Mode.DEAD, Mode.CHARGE, Mode.STUNNED]:
		return
	_target = pos
	_will_charge = true
	_timer = 0.0 if mode != Mode.LISTEN else minf(_timer, windup_time * 0.5)
	if mode != Mode.LISTEN:
		_set_mode(Mode.LISTEN)


func _listen_for_footsteps() -> void:
	var player: Player = PlayerManager.player
	if player == null or player.is_dead:
		return
	var offset: Vector3 = player.global_position - global_position
	if absf(offset.y) > 2.5:
		return
	var distance := Vector2(offset.x, offset.z).length()
	var speed := Vector2(player.velocity.x, player.velocity.z).length()
	var moving := speed > 0.5
	var running := speed > 4.5 # walking is 3.5, sprinting 6
	var crouched: bool = player.is_crouching
	if mode == Mode.SLEEP:
		var reach := wake_crouched
		if moving and not crouched:
			reach = wake_running if running else wake_walking
		if distance <= reach:
			_target = player.global_position
			_will_charge = false
			_set_mode(Mode.LISTEN)
	elif mode == Mode.LISTEN and moving and not crouched and distance <= track_range and _timer > 0.6:
		_target = player.global_position # a moment's grace to freeze, then it has you
		_will_charge = true


# ---------------------------------------------------------------- BEHAVIOUR

func _physics_process(delta: float) -> void:
	if mode == Mode.DEAD:
		return
	_timer += delta
	velocity.y = 0.0 if is_on_floor() else velocity.y - 20.0 * delta
	velocity.x = 0.0
	velocity.z = 0.0
	match mode:
		Mode.SLEEP:
			_listen_for_footsteps()
		Mode.LISTEN:
			_listen_for_footsteps()
			_turn_to(_target, 4.0 * delta)
			awareness = clampf(_timer / windup_time, 0.0, 1.0)
			if _will_charge and _timer >= windup_time:
				_start_charge()
			elif not _will_charge and _timer >= calm_time:
				_set_mode(Mode.SLEEP)
		Mode.CHARGE:
			velocity.x = _charge_dir.x * charge_speed
			velocity.z = _charge_dir.z * charge_speed
		Mode.RECOVER:
			if _timer >= recover_time:
				_will_charge = false
				_set_mode(Mode.LISTEN)
		Mode.STUNNED:
			if _timer >= stun_time:
				_will_charge = false
				_set_mode(Mode.LISTEN)
	var before := global_position
	_stepped_this_frame = false
	_move_with_stairs()
	if mode == Mode.CHARGE:
		_check_charge(before, delta)


func _move_with_stairs() -> void:
	if not use_stair_stepping:
		move_and_slide()
		return
	var delta := get_physics_process_delta_time()
	if is_on_floor():
		_last_frame_was_on_floor = Engine.get_physics_frames()
	if not _snap_up_stairs_check(delta):
		move_and_slide()
		_snap_down_to_stairs_check()
	_smooth_step_visuals(delta)


## A rounded base meets a staircase part-way up its curve, not at the feet. This is how far up,
## for the steepest slope we can walk on
func _base_curve_height() -> float:
	return RADIUS * (1.0 - cos(floor_max_angle))


func _is_surface_too_steep(normal: Vector3) -> bool:
	return normal.angle_to(Vector3.UP) > floor_max_angle


func _ray_down(from: Vector3, length: float) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(
			from, from + Vector3.DOWN * length, collision_mask, [get_rid()])
	return get_world_3d().direct_space_state.intersect_ray(query)


func _snap_down_to_stairs_check() -> void:
	var did_snap := false
	var floor_hit := _ray_down(global_position, 1.0)
	var floor_below: bool = not floor_hit.is_empty() and not _is_surface_too_steep(floor_hit["normal"])
	var was_on_floor_last_frame := Engine.get_physics_frames() == _last_frame_was_on_floor
	if not is_on_floor() and velocity.y <= 0.0 and (was_on_floor_last_frame or _snapped_to_stairs_last_frame) and floor_below:
		var body_test_result := KinematicCollision3D.new()
		if test_move(global_transform, Vector3(0.0, -max_step_height, 0.0), body_test_result):
			_save_model_pos_for_smoothing()
			global_position.y += body_test_result.get_travel().y
			apply_floor_snap()
			did_snap = true
			_stepped_this_frame = true
	_snapped_to_stairs_last_frame = did_snap


func _snap_up_stairs_check(delta: float) -> bool:
	if not is_on_floor() and not _snapped_to_stairs_last_frame:
		return false
	var horizontal := Vector3(velocity.x, 0.0, velocity.z)
	if velocity.y > 0.0 or horizontal.length_squared() < 0.0001:
		return false
	# Clamp the probe distance. Full-frame motion at charge_speed (~9) is too long
	# for a reliable step test with a wide capsule; a short look-ahead finds the
	# near edge of a 0.25-unit stair before the body collides with the riser.
	var dir := horizontal.normalized()
	var probe_dist := minf(horizontal.length() * delta, 0.45)
	var expected_move_motion := dir * probe_dist
	var step_pos_with_clearance := global_transform.translated(
			expected_move_motion + Vector3(0.0, max_step_height * 2.0, 0.0))
	var down_check_result := KinematicCollision3D.new()
	if not test_move(step_pos_with_clearance, Vector3(0.0, -max_step_height * 2.0, 0.0), down_check_result):
		return false
	var collider := down_check_result.get_collider()
	# Only refuse dynamic bodies (player, other enemies, crates). Any static /
	# CSG / level geometry is allowed so CSGStairMaker3D and similar work.
	if collider == null or collider is CharacterBody3D or collider is RigidBody3D:
		return false
	var step_height := ((step_pos_with_clearance.origin + down_check_result.get_travel()) - global_position).y
	if step_height > max_step_height or step_height <= 0.01 \
			or (down_check_result.get_position() - global_position).y > max_step_height + _base_curve_height():
		return false
	# Look a little further ahead so the wide capsule (r=0.9) still finds walkable
	# ground past the riser.
	var ahead_origin := down_check_result.get_position() \
			+ Vector3(0.0, max_step_height, 0.0) + dir * 0.25
	var ahead_hit := _ray_down(ahead_origin, max_step_height + 0.05)
	if ahead_hit.is_empty() or _is_surface_too_steep(ahead_hit["normal"]):
		return false
	_save_model_pos_for_smoothing()
	global_position = step_pos_with_clearance.origin + down_check_result.get_travel()
	apply_floor_snap()
	_snapped_to_stairs_last_frame = true
	_stepped_this_frame = true
	return true


func _save_model_pos_for_smoothing() -> void:
	if not smooth_step_visuals or _model_smoothing:
		return
	_model_smoothing = true
	_model_saved_y = _model.global_position.y


func _smooth_step_visuals(delta: float) -> void:
	if not _model_smoothing:
		return
	_model.global_position.y = _model_saved_y
	var offset := clampf(_model.position.y - _model_rest_y, -STEP_SMOOTH_LIMIT, STEP_SMOOTH_LIMIT)
	var speed := maxf(Vector2(velocity.x, velocity.z).length(), charge_speed * 0.5)
	offset = move_toward(offset, 0.0, speed * delta)
	_model.position.y = _model_rest_y + offset
	_model_saved_y = _model.global_position.y
	if is_zero_approx(offset):
		_model_smoothing = false


func _start_charge() -> void:
	var to := _target - global_position
	to.y = 0.0
	if to.length() < 0.1:
		to = -global_basis.z
	_charge_dir = to.normalized()
	rotation.y = atan2(-_charge_dir.x, -_charge_dir.z)
	_charged = 0.0
	_hit_player = false
	_set_mode(Mode.CHARGE)


func _check_charge(before: Vector3, delta: float) -> void:
	_charged += Vector2(global_position.x - before.x, global_position.z - before.z).length()
	# robots in the way are flattened
	for other in get_tree().get_nodes_in_group("enemies"):
		if other != self and _within_reach(other.global_position, 0.6):
			other.takeDamage(1000.0, self, other.global_position)
	var player: Player = PlayerManager.player
	if player and not _hit_player and not player.is_dead and _within_reach(player.global_position, 0.5) \
			and (player.global_position - global_position).dot(_charge_dir) > 0.0:
		_hit_player = true
		player.takeDamage(charge_damage, self, global_position)
		player.velocity = _charge_dir * 10.0 + Vector3.UP * 4.0
		_set_mode(Mode.RECOVER)
		return
	# a step moves us without move_and_slide, so the collision list would be last frame's
	for i in (0 if _stepped_this_frame else get_slide_collision_count()):
		var hit := get_slide_collision(i)
		var collider := hit.get_collider()
		if collider is RigidBody3D:
			collider.apply_central_impulse(_charge_dir * 25.0)
		elif not (collider is CharacterBody3D) and _is_surface_too_steep(hit.get_normal()) \
				and hit.get_normal().dot(-_charge_dir) > 0.6:
			_play("slam")
			_set_mode(Mode.STUNNED)
			return
	if _charged >= charge_max_distance or _timer > charge_max_distance / charge_speed + 1.0:
		_set_mode(Mode.RECOVER)


func _within_reach(point: Vector3, extra: float) -> bool:
	var offset := point - global_position
	return absf(offset.y) < 2.0 and Vector2(offset.x, offset.z).length() < RADIUS + extra


func _turn_to(point: Vector3, weight: float) -> void:
	var to := point - global_position
	if Vector2(to.x, to.z).length() > 0.1:
		rotation.y = lerp_angle(rotation.y, atan2(-to.x, -to.z), weight)


func _set_mode(new_mode: Mode) -> void:
	var woke := mode == Mode.SLEEP and new_mode == Mode.LISTEN
	mode = new_mode
	_timer = 0.0
	awareness = 0.0
	state = Enemy.State.IDLE
	if mode == Mode.CHARGE:
		state = Enemy.State.CHASE
	elif mode in [Mode.LISTEN, Mode.RECOVER, Mode.STUNNED]:
		state = Enemy.State.INVESTIGATE
	_throat_material.emission_enabled = mode == Mode.STUNNED
	if woke:
		_play("growl")
	elif mode == Mode.CHARGE:
		_play("roar")
	# the Mode names match the clips in the model
	_animation.play(Mode.keys()[mode].to_lower(), BLEND)


# ---------------------------------------------------------------- DAMAGE

func takeDamage(dmg: float, source: Node = null, _hit_pos: Vector3 = Vector3.ZERO) -> void:
	if is_dead:
		return
	if source is Node3D:
		var to: Vector3 = source.global_position - global_position
		to.y = 0.0
		if (-global_basis.z).angle_to(to) > PI / 2.0: # behind it: shell
			_play("clank")
			_tell_player("The shell blocks the hit")
			hear_noise(source.global_position)
			return
	health -= dmg * (stunned_damage_mult if mode == Mode.STUNNED else 1.0)
	if health <= 0.0:
		_die()
	elif source is Node3D and mode != Mode.STUNNED:
		hear_noise(source.global_position)


func _tell_player(text: String) -> void:
	var now := Time.get_ticks_msec()
	var player: Player = PlayerManager.player
	if now - _blocked_message_ms > 2500 and player and player.hud:
		_blocked_message_ms = now
		player.hud.notify(text)


func _die() -> void:
	is_dead = true
	mode = Mode.DEAD
	state = Enemy.State.IDLE
	remove_from_group("enemies")
	$Shape.set_deferred("disabled", true)
	_play("growl")
	_animation.play("death", BLEND)
	var sink := create_tween()
	sink.tween_interval(3.0)
	sink.tween_property(self, "position:y", position.y - 2.5, 1.2)
	sink.tween_callback(queue_free)


func _play(sound: String) -> void:
	_sounds[sound].play()


# ---------------------------------------------------------------- BODY

func _process(delta: float) -> void:
	# how shut the eyes are depends on what it's doing
	var wanted: float = {Mode.SLEEP: 1.0, Mode.DEAD: 1.0, Mode.STUNNED: 0.5, Mode.CHARGE: 0.2}.get(mode, 0.0)
	_shut = move_toward(_shut, wanted, delta * 4.0)
	_next_blink -= delta
	if _next_blink <= 0.0:
		_blink = BLINK_TIME
		_next_blink = randf_range(2.0, 5.0)
	var blink := 0.0
	if _blink > 0.0:
		_blink -= delta
		blink = sin(PI * clampf(1.0 - _blink / BLINK_TIME, 0.0, 1.0)) # down and up again
	var closed := maxf(_shut, blink)
	var angle := LID_OPEN * (1.0 - closed)
	for lid in LIDS:
		var way := -1.0 if "low" in lid else 1.0 # the lower lids drop, the upper ones lift
		_skeleton.set_bone_pose_rotation(_skeleton.find_bone(lid), Quaternion(Vector3.RIGHT, angle * way))


func _prepare_model() -> void:
	_skeleton = _model.find_children("*", "Skeleton3D", true, false)[0]
	_animation = _model.find_children("*", "AnimationPlayer", true, false)[0]
	# the eyelids are driven from _process, so the clips mustn't also set them
	for clip in CLIPS:
		var anim := _animation.get_animation(clip)
		for track in range(anim.get_track_count() - 1, -1, -1):
			if str(anim.track_get_path(track)).get_slice(":", 1) in LIDS:
				anim.remove_track(track)
	for clip in CLIPS:
		if clip != "death":
			_animation.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	# the throat gets its own copy of its material, so it can light up when stunned
	var mesh: MeshInstance3D = _model.find_children("*", "MeshInstance3D", true, false)[0]
	for i in mesh.mesh.get_surface_count():
		var material := mesh.mesh.surface_get_material(i) as StandardMaterial3D
		if material and material.resource_name == "throat":
			_throat_material = material.duplicate()
			_throat_material.emission = Color(1.0, 0.25, 0.2)
			_throat_material.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
			mesh.set_surface_override_material(i, _throat_material)

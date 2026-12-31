extends CharacterBody3D

@export_group("Movement")
@export var walk_speed: float = 3.0
@export var run_speed: float = 6.0
@export var acceleration: float = 25.0
@export var deceleration: float = 30.0
@export var air_acceleration: float = 10.0
@export var turn_speed: float = 12.0

@export_group("Jump & Gravity")
@export var jump_velocity: float = 4.5
@export var gravity_multiplier: float = 1.0
@export var coyote_time: float = 0.12
@export var jump_buffer_time: float = 0.12
@export var fall_reset_y: float = -20.0

# Node references
@onready var model_pivot: Node3D = $ModelPivot
@onready var collision_shape: CollisionShape3D = $CollisionShape3D
@onready var camera_arm: SpringArm3D = get_node_or_null("CameraArm")
@onready var animation_player: AnimationPlayer = get_node_or_null("AnimationPlayer")
@onready var animation_tree: AnimationTree = get_node_or_null("AnimationTree")

# Physics & animation state
var gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity", 9.8)
var current_speed: float = 0.0
var is_sprinting: bool = false
var _last_safe_position: Vector3 = Vector3.ZERO
var _coyote_timer: float = 0.0
var _jump_buffer_timer: float = 0.0
var _state_playback: AnimationNodeStateMachinePlayback = null

func _ready() -> void:
	# Konfigurasi floor snapping aman untuk lantai datar & tanjakan landai
	floor_snap_length = 0.3
	floor_constant_speed = true
	floor_stop_on_slope = true
	floor_max_angle = deg_to_rad(50.0)
	_last_safe_position = global_position

	# Sembunyikan mesh visualizer collider MMD (482 rigid body kapsul)
	_hide_rigid_body_meshes(model_pivot)

	# Aktifkan AnimationTree & ambil StateMachine playback handle
	if animation_tree:
		animation_tree.active = true
		_state_playback = animation_tree.get(&"parameters/playback") as AnimationNodeStateMachinePlayback

func _hide_rigid_body_meshes(node: Node) -> void:
	for child in node.get_children():
		if child is MeshInstance3D:
			# Hanya pertahankan mesh tubuh utama Sigrika (Sigrika_mesh)
			if not ("sigrika" in child.name.to_lower()):
				child.visible = false
		_hide_rigid_body_meshes(child)

func _physics_process(delta: float) -> void:
	var on_floor := is_on_floor()

	# 1. Coyote time & gravitasi Jolt Physics
	if on_floor:
		_coyote_timer = coyote_time
		if velocity.y < 0.0:
			velocity.y = -0.1
	else:
		_coyote_timer = maxf(_coyote_timer - delta, 0.0)
		velocity.y -= gravity * gravity_multiplier * delta

	# 2. Jump buffer & eksekusi lompat (mendukung coyote time & pre-landing buffer)
	if Input.is_action_just_pressed("jump"):
		_jump_buffer_timer = jump_buffer_time
	else:
		_jump_buffer_timer = maxf(_jump_buffer_timer - delta, 0.0)

	var jumped_this_frame := false
	if _jump_buffer_timer > 0.0 and _coyote_timer > 0.0:
		velocity.y = jump_velocity
		_coyote_timer = 0.0
		_jump_buffer_timer = 0.0
		jumped_this_frame = true

	# 3. Input arah gerak & sprint
	var input_dir := Input.get_vector("move_left", "move_right", "move_forward", "move_backward")
	is_sprinting = Input.is_action_pressed("sprint")
	var target_speed := run_speed if is_sprinting else walk_speed

	# 4. Proyeksi arah gerak relatif terhadap orientasi kamera (Third-Person)
	var direction := Vector3.ZERO
	var cam := get_viewport().get_camera_3d()
	if cam:
		var cam_basis := cam.global_transform.basis
		var forward := -cam_basis.z
		forward.y = 0.0
		forward = forward.normalized()
		var right := cam_basis.x
		right.y = 0.0
		right = right.normalized()
		direction = (forward * -input_dir.y + right * input_dir.x).normalized()
	else:
		direction = Vector3(input_dir.x, 0.0, input_dir.y).normalized()

	# 5. Akselerasi / deselerasi horizontal halus (ground vs air)
	if direction.length_squared() > 0.001:
		var accel := acceleration if on_floor else air_acceleration
		velocity.x = move_toward(velocity.x, direction.x * target_speed, accel * delta)
		velocity.z = move_toward(velocity.z, direction.z * target_speed, accel * delta)

		# Rotasi visual mesh (+Z forward) menghadap arah gerak secara halus
		var target_angle := atan2(direction.x, direction.z)
		model_pivot.rotation.y = lerp_angle(model_pivot.rotation.y, target_angle, turn_speed * delta)
	else:
		var decel := deceleration if on_floor else air_acceleration * 0.25
		velocity.x = move_toward(velocity.x, 0.0, decel * delta)
		velocity.z = move_toward(velocity.z, 0.0, decel * delta)

	# 6. Eksekusi gerakan karakter
	move_and_slide()

	# Kecepatan horizontal aktual (m/s) untuk BlendSpace1D
	current_speed = Vector2(velocity.x, velocity.z).length()

	# 7. Sinkronisasi AnimationTree (BlendSpace1D + StateMachine Locomotion <-> Jump)
	_update_animation_tree(jumped_this_frame)

	# 8. Simpan posisi aman saat menapak & safety net anti jatuh ke void
	if is_on_floor():
		_last_safe_position = global_position
	elif global_position.y < fall_reset_y:
		velocity = Vector3.ZERO
		global_position = _last_safe_position + Vector3(0.0, 0.25, 0.0)

func _update_animation_tree(jumped_this_frame: bool) -> void:
	if animation_tree == null or _state_playback == null:
		return

	# BlendSpace1D (idle=0.0, walk=walk_speed, run=run_speed)
	animation_tree.set(&"parameters/Locomotion/blend_position", current_speed)

	var grounded := is_on_floor() and not jumped_this_frame
	if not grounded and (jumped_this_frame or _coyote_timer <= 0.0 or velocity.y > 0.1):
		if _state_playback.get_current_node() != &"Jump":
			_state_playback.travel(&"Jump")
	elif grounded:
		if _state_playback.get_current_node() != &"Locomotion":
			_state_playback.travel(&"Locomotion")

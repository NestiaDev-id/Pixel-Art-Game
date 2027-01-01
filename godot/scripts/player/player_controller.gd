extends CharacterBody3D

const FootIKModifierScript = preload("res://scripts/player/foot_ik_modifier.gd")
const SigrikaV2SpringBonesScript = preload("res://scripts/player/sigrika_v2_spring_bones.gd")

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

@export_group("Stair Traversal")
@export var enable_stair_stepping: bool = true
@export var max_step_height: float = 0.35
@export var step_down_max_distance: float = 0.35
@export var stair_smooth_speed: float = 16.0

@export_group("Foot IK")
@export var enable_foot_ik: bool = true
@export var foot_ray_up_offset: float = 0.45
@export var foot_ray_down_distance: float = 0.65
@export var max_pelvis_drop: float = 0.35
@export var foot_height_offset: float = 0.117
@export var ik_blend_speed: float = 14.0
@export var align_foot_to_normal: bool = true
@export var max_foot_tilt_deg: float = 25.0

@export_group("Secondary Physics")
@export var enable_spring_bones: bool = true
@export_range(0.2, 2.5, 0.05) var hair_stiffness_scale: float = 1.0
@export_range(0.2, 2.5, 0.05) var skirt_stiffness_scale: float = 1.0
@export_range(0.0, 2.0, 0.05) var spring_gravity_scale: float = 1.0

@export_group("Animation")
@export var use_mixamo_fallback: bool = false

# Node references
@onready var model_pivot: Node3D = $ModelPivot
@onready var collision_shape: CollisionShape3D = $CollisionShape3D
@onready var camera_arm: SpringArm3D = get_node_or_null("CameraArm")
@onready var animation_player: AnimationPlayer = get_node_or_null("AnimationPlayer")
@onready var animation_tree: AnimationTree = get_node_or_null("AnimationTree")
@onready var skeleton: Skeleton3D = get_node_or_null("ModelPivot/SigrikaV2/R2T1XigelikaMd10011_LOD1_Skeleton/GeneralSkeleton")

# Physics & animation state
var gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity", 9.8)
var current_speed: float = 0.0
var is_sprinting: bool = false
var _last_safe_position: Vector3 = Vector3.ZERO
var _coyote_timer: float = 0.0
var _jump_buffer_timer: float = 0.0
var _state_playback: AnimationNodeStateMachinePlayback = null
var _was_on_floor_last_frame: bool = false
var _snapped_to_stairs_last_frame: bool = false
var _stair_smooth_y: float = 0.0
var _camera_base_y: float = 1.45
var _model_base_y: float = 0.0
var _foot_ik: SkeletonModifier3D = null
var _spring_bones: SpringBoneSimulator3D = null
var _last_spring_config: Array = []
var _face_mat: ShaderMaterial = null
var _head_bone_idx: int = -1
var _exclude_rids: Array[RID] = []

func _ready() -> void:
	# Konfigurasi floor snapping aman untuk lantai datar & tanjakan landai
	floor_snap_length = 0.3
	floor_constant_speed = true
	floor_stop_on_slope = true
	floor_max_angle = deg_to_rad(50.0)
	_last_safe_position = global_position
	_model_base_y = model_pivot.position.y
	if camera_arm:
		_camera_base_y = camera_arm.position.y

	if skeleton == null and model_pivot != null:
		skeleton = model_pivot.find_child("GeneralSkeleton", true, false) as Skeleton3D

	# Aktifkan AnimationTree & ambil StateMachine playback handle
	if animation_tree:
		_apply_animation_set()
		animation_tree.active = true
		_state_playback = animation_tree.get(&"parameters/playback") as AnimationNodeStateMachinePlayback

	_exclude_rids = [get_rid()]
	# Modifier order under GeneralSkeleton: FootIKModifier3D -> SpringBoneSimulator3D
	_setup_foot_ik()
	_setup_spring_bones()
	_setup_face_sdf_tracking()


func _apply_animation_set() -> void:
	if not use_mixamo_fallback or animation_tree == null:
		return
	var sm := animation_tree.tree_root as AnimationNodeStateMachine
	if sm == null:
		return
	sm = sm.duplicate(true) as AnimationNodeStateMachine
	var loco := sm.get_node(&"Locomotion") as AnimationNodeBlendSpace1D
	if loco:
		for i in range(loco.get_blend_point_count()):
			var node := loco.get_blend_point_node(i) as AnimationNodeAnimation
			if node == null:
				continue
			if i == 0:
				node.animation = &"Mixamo_Idle"
			elif i == 1:
				node.animation = &"Mixamo_Walk"
			elif i == 2:
				node.animation = &"Mixamo_Run"
	var jump_node := sm.get_node(&"Jump") as AnimationNodeAnimation
	if jump_node:
		jump_node.animation = &"Mixamo_Jump"
		jump_node.use_custom_timeline = true
		jump_node.start_offset = 0.68
		jump_node.timeline_length = 1.05
		jump_node.stretch_time_scale = false
	animation_tree.tree_root = sm


func _setup_spring_bones() -> void:
	if skeleton == null:
		return
	_spring_bones = SigrikaV2SpringBonesScript.attach_to_skeleton(skeleton)
	_sync_spring_bone_settings()


func _sync_spring_bone_settings() -> void:
	if _spring_bones == null:
		return
	var cfg := [enable_spring_bones, hair_stiffness_scale, skirt_stiffness_scale, spring_gravity_scale]
	if cfg == _last_spring_config:
		return
	_last_spring_config = cfg
	SigrikaV2SpringBonesScript.apply_tuning(
		_spring_bones,
		enable_spring_bones,
		hair_stiffness_scale,
		skirt_stiffness_scale,
		spring_gravity_scale
	)


func _setup_face_sdf_tracking() -> void:
	if skeleton == null:
		return
	_head_bone_idx = skeleton.find_bone("Head")
	var mesh_node := model_pivot.find_child("R2T1XigelikaMd10011_LOD1", true, false) as MeshInstance3D
	if mesh_node == null:
		return
	for s in range(mesh_node.get_surface_override_material_count()):
		var mat := mesh_node.get_active_material(s) as ShaderMaterial
		if mat != null and mat.shader != null and mat.shader.resource_path.ends_with("sigrika_v2_face_sdf.gdshader"):
			_face_mat = mat
			break


func _sync_face_sdf_basis() -> void:
	if _face_mat == null or skeleton == null or _head_bone_idx < 0:
		return
	var head_global := skeleton.global_transform * skeleton.get_bone_global_pose(_head_bone_idx)
	var fwd := head_global.basis.z
	var right := -head_global.basis.x
	if fwd.length_squared() > 1e-6:
		_face_mat.set_shader_parameter(&"head_forward", fwd.normalized())
	if right.length_squared() > 1e-6:
		_face_mat.set_shader_parameter(&"head_right", right.normalized())


func _setup_foot_ik() -> void:
	if skeleton == null:
		return
	_foot_ik = skeleton.get_node_or_null("FootIKModifier3D") as SkeletonModifier3D
	if _foot_ik == null:
		_foot_ik = FootIKModifierScript.new()
		_foot_ik.name = "FootIKModifier3D"
		skeleton.add_child(_foot_ik)
	_sync_foot_ik_settings()


func _sync_foot_ik_settings() -> void:
	if _foot_ik == null:
		return
	_foot_ik.enable_foot_ik = enable_foot_ik
	_foot_ik.foot_ray_up_offset = foot_ray_up_offset
	_foot_ik.foot_ray_down_distance = foot_ray_down_distance
	_foot_ik.max_pelvis_drop = max_pelvis_drop
	_foot_ik.foot_height_offset = foot_height_offset
	_foot_ik.ik_blend_speed = ik_blend_speed
	_foot_ik.align_foot_to_normal = align_foot_to_normal
	_foot_ik.max_foot_tilt_deg = max_foot_tilt_deg

func _process(delta: float) -> void:
	_decay_stair_smooth_offset(delta)
	_sync_face_sdf_basis()

func _physics_process(delta: float) -> void:
	var grounded_before_move := is_on_floor() or _snapped_to_stairs_last_frame
	if is_on_floor():
		_was_on_floor_last_frame = true

	# 1. Coyote time & gravitasi Jolt Physics
	if grounded_before_move:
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
		_snapped_to_stairs_last_frame = false
		_was_on_floor_last_frame = false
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
		forward = forward.normalized() if forward.length_squared() > 1e-6 else Vector3.FORWARD
		var right := cam_basis.x
		right.y = 0.0
		right = right.normalized() if right.length_squared() > 1e-6 else Vector3.RIGHT
		direction = (forward * -input_dir.y + right * input_dir.x)
		if direction.length_squared() > 1e-6:
			direction = direction.normalized()
	else:
		direction = Vector3(input_dir.x, 0.0, input_dir.y)
		if direction.length_squared() > 1e-6:
			direction = direction.normalized()

	# 5. Akselerasi / deselerasi horizontal halus (ground vs air)
	if direction.length_squared() > 0.001:
		var accel := acceleration if grounded_before_move else air_acceleration
		velocity.x = move_toward(velocity.x, direction.x * target_speed, accel * delta)
		velocity.z = move_toward(velocity.z, direction.z * target_speed, accel * delta)

		# Rotasi visual mesh (+Z forward) menghadap arah gerak secara halus
		var target_angle := atan2(direction.x, direction.z)
		model_pivot.rotation.y = lerp_angle(model_pivot.rotation.y, target_angle, turn_speed * delta)
	else:
		var decel := deceleration if grounded_before_move else air_acceleration * 0.25
		velocity.x = move_toward(velocity.x, 0.0, decel * delta)
		velocity.z = move_toward(velocity.z, 0.0, decel * delta)

	# 6. Eksekusi gerakan karakter + step-up / step-down tangga
	var stepped_up := false
	if not jumped_this_frame:
		stepped_up = _snap_up_stairs_check(delta)
	if not stepped_up:
		move_and_slide()
		if not jumped_this_frame:
			_snap_down_to_stairs_check()
		else:
			_snapped_to_stairs_last_frame = false

	_was_on_floor_last_frame = is_on_floor() or _snapped_to_stairs_last_frame

	# Kecepatan horizontal aktual (m/s) untuk BlendSpace1D
	current_speed = Vector2(velocity.x, velocity.z).length()

	# 7. Sinkronisasi AnimationTree (BlendSpace1D + StateMachine Locomotion <-> Jump)
	_update_animation_tree(jumped_this_frame)

	# 8. Simpan posisi aman saat menapak & safety net anti jatuh ke void
	var grounded_now := (is_on_floor() or _snapped_to_stairs_last_frame) and not jumped_this_frame
	if is_on_floor() or _snapped_to_stairs_last_frame:
		_last_safe_position = global_position
	elif global_position.y < fall_reset_y:
		velocity = Vector3.ZERO
		_stair_smooth_y = 0.0
		_apply_stair_smooth_offset()
		_snapped_to_stairs_last_frame = false
		grounded_now = false
		if _foot_ik:
			_foot_ik.reset_state()
		if _spring_bones:
			_spring_bones.reset()
		global_position = _last_safe_position + Vector3(0.0, 0.25, 0.0)

	# 9. Probe raycast kaki untuk Foot IK & pelvis grounding
	if _foot_ik:
		_sync_foot_ik_settings()
		_foot_ik.update_ground_probes(grounded_now, collision_mask, _exclude_rids)
	if _spring_bones:
		_sync_spring_bone_settings()

func _run_body_test_motion(from: Transform3D, motion: Vector3, result: PhysicsTestMotionResult3D = null) -> bool:
	if result == null:
		result = PhysicsTestMotionResult3D.new()
	var params := PhysicsTestMotionParameters3D.new()
	params.from = from
	params.motion = motion
	params.margin = 0.001
	params.max_collisions = 4
	return PhysicsServer3D.body_test_motion(get_rid(), params, result)

func _is_surface_too_steep(normal: Vector3) -> bool:
	if normal.length_squared() < 1e-6:
		return true
	return normal.normalized().angle_to(Vector3.UP) > floor_max_angle

func _snap_up_stairs_check(delta: float) -> bool:
	if not enable_stair_stepping:
		return false
	if not is_on_floor() and not _snapped_to_stairs_last_frame:
		return false
	if velocity.y > 0.0:
		return false

	var horiz_motion := Vector3(velocity.x, 0.0, velocity.z) * delta
	if horiz_motion.length_squared() < 1e-6:
		return false

	# Hanya jalankan probe tangga jika gerak horizontal benar-benar terhambat dinding/riser
	var horiz_res := PhysicsTestMotionResult3D.new()
	if not _run_body_test_motion(global_transform, horiz_motion, horiz_res):
		return false
	if horiz_res.get_collision_count() == 0:
		return false
	if not _is_surface_too_steep(horiz_res.get_collision_normal(0)):
		return false

	# 1. Uji ruang vertikal ke atas (ceiling clearance)
	var up_res := PhysicsTestMotionResult3D.new()
	_run_body_test_motion(global_transform, Vector3(0.0, max_step_height, 0.0), up_res)
	var clearance_up: float = up_res.get_travel().y
	if clearance_up < 0.05:
		return false

	# 2. Uji maju di atas anak tangga
	var lifted_xform := global_transform.translated(Vector3(0.0, clearance_up, 0.0))
	var probe_motion := horiz_motion
	var min_probe_dist := 0.04
	if probe_motion.length() < min_probe_dist:
		probe_motion = probe_motion.normalized() * min_probe_dist

	var fwd_res := PhysicsTestMotionResult3D.new()
	_run_body_test_motion(lifted_xform, probe_motion, fwd_res)
	var fwd_travel := fwd_res.get_travel()
	var base_horiz_dist := Vector2(horiz_res.get_travel().x, horiz_res.get_travel().z).length()
	var lifted_horiz_dist := Vector2(fwd_travel.x, fwd_travel.z).length()
	if lifted_horiz_dist <= base_horiz_dist + 0.002:
		return false

	# Batasi jarak maju agar tidak melompat lebih jauh dari kecepatan frame aktual
	var actual_horiz := fwd_travel
	if actual_horiz.length() > horiz_motion.length() and actual_horiz.length_squared() > 1e-8:
		actual_horiz = actual_horiz.normalized() * horiz_motion.length()
	var forward_xform := lifted_xform.translated(Vector3(actual_horiz.x, 0.0, actual_horiz.z))

	# 3. Uji turun ke permukaan pijakan (tread) dan verifikasi normal + tinggi anak tangga sejati
	var down_res := PhysicsTestMotionResult3D.new()
	if not _run_body_test_motion(forward_xform, Vector3(0.0, -(clearance_up + 0.05), 0.0), down_res):
		return false
	if down_res.get_collision_count() == 0:
		return false

	var landing_pos := forward_xform.origin + down_res.get_travel()
	var step_rise := landing_pos.y - global_position.y
	if step_rise <= 0.005 or step_rise > max_step_height + 0.01:
		return false

	# Verifikasi permukaan tread dengan ray vertikal tipis (menghindari false-steep dari sudut kapsul 0.35m di tepi anak tangga)
	var tread_normal := down_res.get_collision_normal(0)
	var horiz_dir := Vector3(horiz_motion.x, 0.0, horiz_motion.z).normalized()
	var contact_pt := down_res.get_collision_point(0)
	var world_3d := get_world_3d()
	var space_state := world_3d.direct_space_state if world_3d else null
	if space_state:
		var ray_origin := Vector3(contact_pt.x, global_position.y + max_step_height + 0.05, contact_pt.z) + horiz_dir * 0.025
		var ray_end := Vector3(ray_origin.x, global_position.y - 0.05, ray_origin.z)
		var ray_query := PhysicsRayQueryParameters3D.create(ray_origin, ray_end, collision_mask, _exclude_rids)
		var ray_hit := space_state.intersect_ray(ray_query)
		if ray_hit.is_empty():
			return false
		var true_riser_height: float = ray_hit.position.y - global_position.y
		if true_riser_height <= 0.005 or true_riser_height > max_step_height + 0.01:
			return false
		tread_normal = ray_hit.normal
	if _is_surface_too_steep(tread_normal):
		return false

	var old_y := global_position.y
	global_position = landing_pos
	velocity.y = 0.0
	apply_floor_snap()
	_snapped_to_stairs_last_frame = true
	_accumulate_stair_smooth_offset(old_y - global_position.y)
	return true

func _snap_down_to_stairs_check() -> void:
	var did_snap := false
	if enable_stair_stepping and not is_on_floor() and velocity.y <= 0.0 and (_was_on_floor_last_frame or _snapped_to_stairs_last_frame):
		var down_res := PhysicsTestMotionResult3D.new()
		if _run_body_test_motion(global_transform, Vector3(0.0, -step_down_max_distance, 0.0), down_res) and down_res.get_collision_count() > 0:
			var walkable := not _is_surface_too_steep(down_res.get_collision_normal(0))
			if not walkable:
				# Verifikasi normal tread sejati di bawah kapsul (menghindari false-steep dari tepi anak tangga)
				var world_3d := get_world_3d()
				var space_state := world_3d.direct_space_state if world_3d else null
				if space_state:
					var ray_from := global_position + Vector3(0.0, 0.15, 0.0)
					var ray_to := global_position + Vector3(0.0, -(step_down_max_distance + 0.10), 0.0)
					var ray_query := PhysicsRayQueryParameters3D.create(ray_from, ray_to, collision_mask, _exclude_rids)
					var ray_hit := space_state.intersect_ray(ray_query)
					if not ray_hit.is_empty() and not _is_surface_too_steep(ray_hit.normal):
						walkable = true
			if walkable:
				var old_y := global_position.y
				global_position.y += down_res.get_travel().y
				apply_floor_snap()
				did_snap = true
				var dy := old_y - global_position.y
				if absf(dy) > 0.01:
					_accumulate_stair_smooth_offset(dy)
	_snapped_to_stairs_last_frame = did_snap

func _accumulate_stair_smooth_offset(delta_y: float) -> void:
	var max_offset := max_step_height * 1.5
	_stair_smooth_y = clampf(_stair_smooth_y + delta_y, -max_offset, max_offset)
	_apply_stair_smooth_offset()

func _decay_stair_smooth_offset(delta: float) -> void:
	if absf(_stair_smooth_y) < 0.001:
		if _stair_smooth_y != 0.0:
			_stair_smooth_y = 0.0
			_apply_stair_smooth_offset()
		return
	_stair_smooth_y = lerpf(_stair_smooth_y, 0.0, 1.0 - exp(-stair_smooth_speed * delta))
	_apply_stair_smooth_offset()

func _apply_stair_smooth_offset() -> void:
	if camera_arm:
		camera_arm.position.y = _camera_base_y + _stair_smooth_y
	if model_pivot:
		model_pivot.position.y = _model_base_y + _stair_smooth_y

func _update_animation_tree(jumped_this_frame: bool) -> void:
	if animation_tree == null or _state_playback == null:
		return

	# BlendSpace1D (idle=0.0, walk=walk_speed, run=run_speed)
	animation_tree.set(&"parameters/Locomotion/blend_position", current_speed)

	var grounded := (is_on_floor() or _snapped_to_stairs_last_frame) and not jumped_this_frame
	if not grounded and (jumped_this_frame or _coyote_timer <= 0.0 or velocity.y > 0.1):
		if _state_playback.get_current_node() != &"Jump":
			_state_playback.travel(&"Jump")
	elif grounded:
		if _state_playback.get_current_node() != &"Locomotion":
			_state_playback.travel(&"Locomotion")

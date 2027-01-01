class_name FootIKModifier3D
extends SkeletonModifier3D

@export var enable_foot_ik: bool = true
@export var foot_ray_up_offset: float = 0.45
@export var foot_ray_down_distance: float = 0.65
@export var max_pelvis_drop: float = 0.35
@export var foot_height_offset: float = 0.117
@export var ik_blend_speed: float = 14.0
@export var align_foot_to_normal: bool = true
@export var max_foot_tilt_deg: float = 25.0

var _hips_idx: int = -1
var _hips_parent_idx: int = -1
var _left_upper_idx: int = -1
var _left_lower_idx: int = -1
var _left_foot_idx: int = -1
var _right_upper_idx: int = -1
var _right_lower_idx: int = -1
var _right_foot_idx: int = -1
var _bones_ready: bool = false

# Cached pre-IK animated foot positions (skeleton local space) for physics probes
var _anim_foot_local_l: Vector3 = Vector3(0.058, 0.118, -0.080)
var _anim_foot_local_r: Vector3 = Vector3(-0.058, 0.118, -0.080)
var _has_anim_cache: bool = false

# Latest physics probe results (world space)
var _left_hit: bool = false
var _left_hit_pos: Vector3 = Vector3.ZERO
var _left_hit_normal: Vector3 = Vector3.UP
var _right_hit: bool = false
var _right_hit_pos: Vector3 = Vector3.ZERO
var _right_hit_normal: Vector3 = Vector3.UP
var _is_grounded: bool = false

# Smoothed runtime state
var _current_pelvis_offset: float = 0.0
var _left_weight: float = 0.0
var _right_weight: float = 0.0
var _left_target_y_smooth: float = 0.0
var _right_target_y_smooth: float = 0.0
var _left_normal_smooth: Vector3 = Vector3.UP
var _right_normal_smooth: Vector3 = Vector3.UP
var _left_smooth_init: bool = false
var _right_smooth_init: bool = false


func _ready() -> void:
	_cache_bones()


func _skeleton_changed(_old_skeleton: Skeleton3D, _new_skeleton: Skeleton3D) -> void:
	_cache_bones()


func _cache_bones() -> void:
	_bones_ready = false
	var skel := get_skeleton()
	if skel == null:
		return
	_hips_idx = skel.find_bone("Hips")
	_left_upper_idx = skel.find_bone("LeftUpperLeg")
	_left_lower_idx = skel.find_bone("LeftLowerLeg")
	_left_foot_idx = skel.find_bone("LeftFoot")
	_right_upper_idx = skel.find_bone("RightUpperLeg")
	_right_lower_idx = skel.find_bone("RightLowerLeg")
	_right_foot_idx = skel.find_bone("RightFoot")
	if _hips_idx < 0 or _left_upper_idx < 0 or _left_lower_idx < 0 or _left_foot_idx < 0:
		return
	if _right_upper_idx < 0 or _right_lower_idx < 0 or _right_foot_idx < 0:
		return
	_hips_parent_idx = skel.get_bone_parent(_hips_idx)
	_anim_foot_local_l = skel.get_bone_global_rest(_left_foot_idx).origin
	_anim_foot_local_r = skel.get_bone_global_rest(_right_foot_idx).origin
	_bones_ready = true


func reset_state() -> void:
	_current_pelvis_offset = 0.0
	_left_weight = 0.0
	_right_weight = 0.0
	_left_hit = false
	_right_hit = false
	_left_smooth_init = false
	_right_smooth_init = false
	_left_normal_smooth = Vector3.UP
	_right_normal_smooth = Vector3.UP


func update_ground_probes(grounded: bool, collision_mask: int, exclude_rids: Array[RID]) -> void:
	_is_grounded = grounded
	if not enable_foot_ik or not _bones_ready or not grounded:
		_left_hit = false
		_right_hit = false
		return

	var skel := get_skeleton()
	if skel == null or not skel.is_inside_tree():
		_left_hit = false
		_right_hit = false
		return

	var world_3d := skel.get_world_3d()
	if world_3d == null:
		_left_hit = false
		_right_hit = false
		return
	var space_state := world_3d.direct_space_state
	if space_state == null:
		_left_hit = false
		_right_hit = false
		return

	var skel_xform := skel.global_transform
	var base_y := skel_xform.origin.y

	var foot_local_l := _anim_foot_local_l if _has_anim_cache else skel.get_bone_global_pose(_left_foot_idx).origin
	var foot_local_r := _anim_foot_local_r if _has_anim_cache else skel.get_bone_global_pose(_right_foot_idx).origin

	var world_l := skel_xform * foot_local_l
	var world_r := skel_xform * foot_local_r

	var hit_l := _cast_foot_ray(space_state, world_l.x, base_y, world_l.z, collision_mask, exclude_rids)
	if not hit_l.is_empty():
		_left_hit = true
		_left_hit_pos = hit_l.position
		_left_hit_normal = hit_l.normal
	else:
		_left_hit = false

	var hit_r := _cast_foot_ray(space_state, world_r.x, base_y, world_r.z, collision_mask, exclude_rids)
	if not hit_r.is_empty():
		_right_hit = true
		_right_hit_pos = hit_r.position
		_right_hit_normal = hit_r.normal
	else:
		_right_hit = false


func _cast_foot_ray(
	space_state: PhysicsDirectSpaceState3D,
	world_x: float,
	base_y: float,
	world_z: float,
	collision_mask: int,
	exclude_rids: Array[RID]
) -> Dictionary:
	var ray_from := Vector3(world_x, base_y + foot_ray_up_offset, world_z)
	var ray_to := Vector3(world_x, base_y - foot_ray_down_distance, world_z)
	var query := PhysicsRayQueryParameters3D.create(ray_from, ray_to, collision_mask, exclude_rids)
	return space_state.intersect_ray(query)


func _process_modification_with_delta(delta: float) -> void:
	if not _bones_ready:
		_cache_bones()
		if not _bones_ready:
			return

	var skel := get_skeleton()
	if skel == null:
		return

	# Snapshot pure pre-IK animated foot poses (skeleton local space) before any edits
	var anim_pose_l := skel.get_bone_global_pose(_left_foot_idx)
	var anim_pose_r := skel.get_bone_global_pose(_right_foot_idx)
	_anim_foot_local_l = anim_pose_l.origin
	_anim_foot_local_r = anim_pose_r.origin
	_has_anim_cache = true

	var dt := maxf(delta, 0.0001)
	var blend_alpha := 1.0 - exp(-ik_blend_speed * dt)
	var base_y := skel.global_transform.origin.y

	var active_now := enable_foot_ik and _is_grounded
	var want_l := 1.0 if (active_now and _left_hit) else 0.0
	var want_r := 1.0 if (active_now and _right_hit) else 0.0

	_left_weight = lerpf(_left_weight, want_l, blend_alpha)
	_right_weight = lerpf(_right_weight, want_r, blend_alpha)
	if _left_weight < 0.001:
		_left_weight = 0.0
		_left_smooth_init = false
	if _right_weight < 0.001:
		_right_weight = 0.0
		_right_smooth_init = false

	# 1. Compute pelvis drop from the lower grounded foot hit (clamped to max_pelvis_drop)
	var target_pelvis_offset := 0.0
	if active_now:
		var lowest_delta := 0.0
		if _left_hit:
			var dl := _left_hit_pos.y - base_y
			if dl >= -max_pelvis_drop - 0.15 and dl <= foot_ray_up_offset:
				lowest_delta = minf(lowest_delta, dl)
		if _right_hit:
			var dr := _right_hit_pos.y - base_y
			if dr >= -max_pelvis_drop - 0.15 and dr <= foot_ray_up_offset:
				lowest_delta = minf(lowest_delta, dr)
		target_pelvis_offset = clampf(lowest_delta, -max_pelvis_drop, 0.0)

	_current_pelvis_offset = lerpf(_current_pelvis_offset, target_pelvis_offset, blend_alpha)
	if absf(_current_pelvis_offset) < 0.0005 and target_pelvis_offset == 0.0:
		_current_pelvis_offset = 0.0

	if _left_weight <= 0.0 and _right_weight <= 0.0 and _current_pelvis_offset == 0.0:
		return

	# Apply smoothed vertical pelvis offset to Hips
	if absf(_current_pelvis_offset) > 0.0001:
		var hips_offset := Vector3(0.0, _current_pelvis_offset, 0.0)
		if _hips_parent_idx >= 0:
			var parent_basis := skel.get_bone_global_pose(_hips_parent_idx).basis
			hips_offset = parent_basis.inverse() * hips_offset
		skel.set_bone_pose_position(_hips_idx, skel.get_bone_pose_position(_hips_idx) + hips_offset)

	# Forward knee pole direction in skeleton space (+Z along Sigrika's Hips forward)
	var hips_global := skel.get_bone_global_pose(_hips_idx)
	var pole_hint := hips_global.basis.z
	if pole_hint.length_squared() < 1e-6:
		pole_hint = Vector3(0.0, 0.0, 1.0)
	else:
		pole_hint = pole_hint.normalized()

	var skel_inv := skel.global_transform.affine_inverse()
	var skel_basis_inv := skel.global_transform.basis.inverse()

	# 2. Solve left leg 2-bone IK + ankle alignment
	if _left_weight > 0.001:
		var anim_lift_l := maxf(anim_pose_l.origin.y - foot_height_offset, 0.0)
		var raw_target_y_l := _left_hit_pos.y + foot_height_offset + anim_lift_l
		if not _left_smooth_init:
			_left_target_y_smooth = raw_target_y_l
			_left_normal_smooth = _left_hit_normal
			_left_smooth_init = true
		else:
			_left_target_y_smooth = lerpf(_left_target_y_smooth, raw_target_y_l, blend_alpha)
			_left_normal_smooth = _left_normal_smooth.lerp(_left_hit_normal, blend_alpha).normalized()

		var cur_world_l := skel.global_transform * anim_pose_l.origin
		var target_world_l := Vector3(cur_world_l.x, _left_target_y_smooth, cur_world_l.z)
		var target_skel_l := skel_inv * target_world_l
		var normal_skel_l := (skel_basis_inv * _left_normal_smooth).normalized()
		var stance_l := clampf(1.0 - anim_lift_l / 0.12, 0.0, 1.0)
		_solve_leg_two_bone_ik(
			skel,
			_left_upper_idx,
			_left_lower_idx,
			_left_foot_idx,
			target_skel_l,
			pole_hint,
			anim_pose_l.basis,
			normal_skel_l,
			_left_weight,
			stance_l
		)

	# 3. Solve right leg 2-bone IK + ankle alignment
	if _right_weight > 0.001:
		var anim_lift_r := maxf(anim_pose_r.origin.y - foot_height_offset, 0.0)
		var raw_target_y_r := _right_hit_pos.y + foot_height_offset + anim_lift_r
		if not _right_smooth_init:
			_right_target_y_smooth = raw_target_y_r
			_right_normal_smooth = _right_hit_normal
			_right_smooth_init = true
		else:
			_right_target_y_smooth = lerpf(_right_target_y_smooth, raw_target_y_r, blend_alpha)
			_right_normal_smooth = _right_normal_smooth.lerp(_right_hit_normal, blend_alpha).normalized()

		var cur_world_r := skel.global_transform * anim_pose_r.origin
		var target_world_r := Vector3(cur_world_r.x, _right_target_y_smooth, cur_world_r.z)
		var target_skel_r := skel_inv * target_world_r
		var normal_skel_r := (skel_basis_inv * _right_normal_smooth).normalized()
		var stance_r := clampf(1.0 - anim_lift_r / 0.12, 0.0, 1.0)
		_solve_leg_two_bone_ik(
			skel,
			_right_upper_idx,
			_right_lower_idx,
			_right_foot_idx,
			target_skel_r,
			pole_hint,
			anim_pose_r.basis,
			normal_skel_r,
			_right_weight,
			stance_r
		)


func _solve_leg_two_bone_ik(
	skel: Skeleton3D,
	upper_idx: int,
	lower_idx: int,
	foot_idx: int,
	target_pos: Vector3,
	pole_hint: Vector3,
	anim_foot_global_basis: Basis,
	surface_normal_skel: Vector3,
	weight: float,
	stance_factor: float
) -> void:
	var g_upper := skel.get_bone_global_pose(upper_idx)
	var g_lower := skel.get_bone_global_pose(lower_idx)
	var g_foot := skel.get_bone_global_pose(foot_idx)

	var a := g_upper.origin
	var b := g_lower.origin
	var c := g_foot.origin

	var l1 := a.distance_to(b)
	var l2 := b.distance_to(c)
	if l1 < 1e-4 or l2 < 1e-4:
		return

	var to_target := target_pos - a
	var raw_dist := to_target.length()
	if raw_dist < 1e-4:
		return

	var min_dist := absf(l1 - l2) + 0.015
	var max_dist := (l1 + l2) * 0.998
	var dist := clampf(raw_dist, min_dist, max_dist)
	var u := to_target / raw_dist
	var clamped_target := a + u * dist

	# Orthonormal forward pole perpendicular to hip->target axis (ensures natural +Z knee bend)
	var pole_perp := pole_hint - u * pole_hint.dot(u)
	if pole_perp.length_squared() < 1e-6:
		var fallback := Vector3(0.0, 0.0, 1.0)
		pole_perp = fallback - u * fallback.dot(u)
		if pole_perp.length_squared() < 1e-6:
			pole_perp = Vector3(1.0, 0.0, 0.0)
	var pole_dir := pole_perp.normalized()

	# Law of cosines for exact knee position
	var cos_angle := clampf((l1 * l1 + dist * dist - l2 * l2) / (2.0 * l1 * dist), -1.0, 1.0)
	var sin_angle := sqrt(maxf(0.0, 1.0 - cos_angle * cos_angle))
	var desired_knee := a + u * (l1 * cos_angle) + pole_dir * (l1 * sin_angle)

	# 1. Rotate UpperLeg (thigh) to point toward desired_knee
	var cur_thigh_dir := (b - a).normalized()
	var new_thigh_dir := (desired_knee - a).normalized()
	var q_thigh_delta := Quaternion(cur_thigh_dir, new_thigh_dir)
	var new_upper_global_basis := (Basis(q_thigh_delta) * g_upper.basis).orthonormalized()

	var upper_parent_idx := skel.get_bone_parent(upper_idx)
	var upper_parent_basis := skel.get_bone_global_pose(upper_parent_idx).basis if upper_parent_idx >= 0 else Basis.IDENTITY
	var target_upper_local := (upper_parent_basis.inverse() * new_upper_global_basis).get_rotation_quaternion().normalized()
	var anim_upper_local := skel.get_bone_pose_rotation(upper_idx)
	skel.set_bone_pose_rotation(upper_idx, anim_upper_local.slerp(target_upper_local, weight))

	# 2. Re-read LowerLeg & Foot after UpperLeg update, then rotate LowerLeg (shin) to reach clamped_target
	var g_lower_after := skel.get_bone_global_pose(lower_idx)
	var g_foot_after := skel.get_bone_global_pose(foot_idx)
	var cur_shin_vec := g_foot_after.origin - g_lower_after.origin
	var new_shin_vec := clamped_target - g_lower_after.origin
	if cur_shin_vec.length_squared() > 1e-8 and new_shin_vec.length_squared() > 1e-8:
		var q_shin_delta := Quaternion(cur_shin_vec.normalized(), new_shin_vec.normalized())
		var new_lower_global_basis := (Basis(q_shin_delta) * g_lower_after.basis).orthonormalized()
		var upper_global_now := skel.get_bone_global_pose(upper_idx).basis
		var target_lower_local := (upper_global_now.inverse() * new_lower_global_basis).get_rotation_quaternion().normalized()
		var anim_lower_local := skel.get_bone_pose_rotation(lower_idx)
		skel.set_bone_pose_rotation(lower_idx, anim_lower_local.slerp(target_lower_local, weight))

	# 3. Stabilize foot orientation and gently align to surface normal (clamped to avoid stair-edge snap)
	var desired_foot_global_basis := anim_foot_global_basis
	if align_foot_to_normal and stance_factor > 0.01 and surface_normal_skel.length_squared() > 1e-6:
		var clamped_normal := surface_normal_skel.normalized()
		var tilt_angle := Vector3.UP.angle_to(clamped_normal)
		var max_tilt_rad := deg_to_rad(max_foot_tilt_deg)
		if tilt_angle > 0.001:
			var axis := Vector3.UP.cross(clamped_normal)
			if axis.length_squared() > 1e-8:
				var applied_tilt := minf(tilt_angle, max_tilt_rad) * stance_factor
				var tilt_q := Quaternion(axis.normalized(), applied_tilt)
				desired_foot_global_basis = (Basis(tilt_q) * anim_foot_global_basis).orthonormalized()

	var lower_global_now := skel.get_bone_global_pose(lower_idx).basis
	var target_foot_local := (lower_global_now.inverse() * desired_foot_global_basis).get_rotation_quaternion().normalized()
	var current_foot_local := skel.get_bone_pose_rotation(foot_idx)
	skel.set_bone_pose_rotation(foot_idx, current_foot_local.slerp(target_foot_local, weight))

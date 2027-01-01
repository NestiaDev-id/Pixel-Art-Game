class_name SigrikaV2SpringBones
extends RefCounted

# Configures Godot 4.8's native SpringBoneSimulator3D + snug body colliders
# for Sigrika_v2 (GeneralSkeleton: Bone_Hair*, Bone_Piao*, Bone_Skirt*).
# Placed strictly AFTER FootIKModifier3D so secondary physics reacts to stair pelvis drop.

# Hair (11 chains: 4 twin braids, 2 front/side locks, 5 front bangs & ahoge)
const HAIR_BRAID_CHAINS: Array[Array] = [
	["Bone_Hair002_L", "Bone_Hair007_L"],
	["Bone_Hair002_R", "Bone_Hair007_R"],
	["Bone_Hair012_L", "Bone_Hair017_L"],
	["Bone_Hair012_R", "Bone_Hair017_R"],
]

const SIDE_HAIR_CHAINS: Array[Array] = [
	["Bone_Hair021_L", "Bone_Hair024_L"],
	["Bone_Hair021_R", "Bone_Hair024_R"],
]

const FRONT_BANG_CHAINS: Array[Array] = [
	["Bone_Hair089_R", "Bone_Hair041_R"],
	["Bone_Hair031_L", "Bone_Hair033_L"],
	["Bone_Hair031_R", "Bone_Hair033_R"],
	["Bone_Hair051_R", "Bone_Hair053_R"],
	["Bone_Hair061_R", "Bone_Hair063_R"],
]

# Piao / Veil & Ribbons (8 chains: 5 headpiece veil, 2 back scarf tails, 1 front chest ribbon)
# Excluded intentionally: ankle tassel Bone_Piao078/075/076_R, thigh charms Bone_Piao163..165_L,
# forearm ring Bone_Piao120_R, ear/hairpin/collar/bag single-bone accents.
const VEIL_CHAINS: Array[Array] = [
	["Bone_Piao001_M", "Bone_Piao002_M"],
	["Bone_Piao056_L", "Bone_Piao058_L"],
	["Bone_Piao056_R", "Bone_Piao058_R"],
	["Bone_Piao061_L", "Bone_Piao059_L"],
	["Bone_Piao061_R", "Bone_Piao059_R"],
]

const BACK_SCARF_CHAINS: Array[Array] = [
	["Bone_Piao038_L", "Bone_Piao042_L"],
	["Bone_Piao038_R", "Bone_Piao042_R"],
]

const FRONT_RIBBON_CHAINS: Array[Array] = [
	["Bone_Piao012_R", "Bone_Piao015_R"],
]

# Skirt (6 structured panels anchored at bodice 001/011/031, simulated from hip/waist 002/012/032)
const SKIRT_CHAINS: Array[Array] = [
	["Bone_Skirt002_L", "Bone_Skirt004_L"],
	["Bone_Skirt002_R", "Bone_Skirt004_R"],
	["Bone_Skirt012_L", "Bone_Skirt014_L"],
	["Bone_Skirt012_R", "Bone_Skirt014_R"],
	["Bone_Skirt032_L", "Bone_Skirt035_L"],
	["Bone_Skirt032_R", "Bone_Skirt035_R"],
]


static func attach_to_skeleton(skeleton: Skeleton3D) -> SpringBoneSimulator3D:
	if skeleton == null:
		return null

	var existing := skeleton.get_node_or_null("SpringBoneSimulator3D") as SpringBoneSimulator3D
	if existing != null:
		return existing

	var sim := SpringBoneSimulator3D.new()
	sim.name = "SpringBoneSimulator3D"
	sim.active = true
	sim.influence = 1.0
	skeleton.add_child(sim)

	# 1. Snug body colliders (anti-clipping without puffing hair/skirt outward)
	var col_head := _add_sphere_collider(sim, "HeadCollider", "Head", Vector3(0.0, 0.08, 0.005), 0.072)
	var col_chest := _add_capsule_collider(sim, "UpperChestCollider", "UpperChest", Vector3(0.0, 0.065, -0.015), 0.076, 0.22)
	var col_hips := _add_sphere_collider(sim, "HipsCollider", "Hips", Vector3(0.0, -0.015, 0.005), 0.080)
	var col_thigh_l := _add_capsule_collider(sim, "LeftThighCollider", "LeftUpperLeg", Vector3(0.0, 0.19, 0.0), 0.064, 0.38)
	var col_thigh_r := _add_capsule_collider(sim, "RightThighCollider", "RightUpperLeg", Vector3(0.0, 0.19, 0.0), 0.064, 0.38)

	var head_only: Array[NodePath] = [sim.get_path_to(col_head)]
	var upper_body: Array[NodePath] = [sim.get_path_to(col_head), sim.get_path_to(col_chest)]
	var full_torso: Array[NodePath] = [sim.get_path_to(col_head), sim.get_path_to(col_chest), sim.get_path_to(col_hips)]
	var lower_body: Array[NodePath] = [sim.get_path_to(col_hips), sim.get_path_to(col_thigh_l), sim.get_path_to(col_thigh_r)]

	# Root-to-tip stiffness curves for natural ~25-45 deg downward anime arc during 6.0 m/s sprint
	var hair_curve := _make_stiffness_curve(1.0, 0.65, 0.35)
	var scarf_curve := _make_stiffness_curve(1.0, 0.60, 0.30)
	var skirt_curve := _make_stiffness_curve(1.0, 0.72, 0.45)

	# 2. Collect all valid contiguous chains
	var specs: Array[Dictionary] = []
	for pair in HAIR_BRAID_CHAINS:
		_append_spec(specs, skeleton, pair[0], pair[1], 3.80, 0.24, 2.00, 0.020, full_torso, "hair", hair_curve)
	for pair in SIDE_HAIR_CHAINS:
		_append_spec(specs, skeleton, pair[0], pair[1], 4.00, 0.24, 1.80, 0.016, upper_body, "hair", hair_curve)
	for pair in FRONT_BANG_CHAINS:
		_append_spec(specs, skeleton, pair[0], pair[1], 4.50, 0.28, 0.80, 0.012, head_only, "hair", skirt_curve)
	for pair in VEIL_CHAINS:
		_append_spec(specs, skeleton, pair[0], pair[1], 3.60, 0.24, 1.80, 0.016, upper_body, "piao", hair_curve)
	for pair in BACK_SCARF_CHAINS:
		_append_spec(specs, skeleton, pair[0], pair[1], 3.80, 0.24, 2.20, 0.018, full_torso, "piao", scarf_curve)
	for pair in FRONT_RIBBON_CHAINS:
		_append_spec(specs, skeleton, pair[0], pair[1], 4.20, 0.26, 1.80, 0.012, upper_body, "piao", hair_curve)
	for pair in SKIRT_CHAINS:
		_append_spec(specs, skeleton, pair[0], pair[1], 4.80, 0.26, 2.40, 0.018, lower_body, "skirt", skirt_curve)

	# 3. Populate SpringBoneSimulator3D settings
	sim.setting_count = specs.size()
	sim.set_meta(&"chain_specs", specs)

	for i in range(specs.size()):
		var spec: Dictionary = specs[i]
		sim.set_root_bone_name(i, spec["root"])
		sim.set_end_bone_name(i, spec["end"])
		sim.set_extend_end_bone(i, false)
		sim.set_center_from(i, SpringBoneSimulator3D.CENTER_FROM_WORLD_ORIGIN)
		sim.set_stiffness(i, spec["stiffness"])
		sim.set_stiffness_damping_curve(i, spec["curve"])
		sim.set_drag(i, spec["drag"])
		sim.set_gravity(i, spec["gravity"])
		sim.set_gravity_direction(i, Vector3.DOWN)
		sim.set_radius(i, spec["radius"])
		sim.set_enable_all_child_collisions(i, false)
		var cols: Array[NodePath] = spec["colliders"]
		sim.set_collision_count(i, cols.size())
		for c_idx in range(cols.size()):
			sim.set_collision_path(i, c_idx, cols[c_idx])

	sim.reset()
	return sim


static func apply_tuning(
	sim: SpringBoneSimulator3D,
	enabled: bool,
	hair_stiffness_scale: float,
	skirt_stiffness_scale: float,
	gravity_scale: float
) -> void:
	if sim == null:
		return
	sim.active = enabled
	if not sim.has_meta(&"chain_specs"):
		return
	var specs: Array = sim.get_meta(&"chain_specs")
	var count := mini(specs.size(), sim.setting_count)
	for i in range(count):
		var spec: Dictionary = specs[i]
		var s_scale := skirt_stiffness_scale if spec["group"] == "skirt" else hair_stiffness_scale
		sim.set_stiffness(i, float(spec["stiffness"]) * maxf(s_scale, 0.1))
		sim.set_gravity(i, float(spec["gravity"]) * maxf(gravity_scale, 0.0))


static func _make_stiffness_curve(root_val: float, mid_val: float, tip_val: float) -> Curve:
	var curve := Curve.new()
	curve.add_point(Vector2(0.0, root_val))
	curve.add_point(Vector2(0.5, mid_val))
	curve.add_point(Vector2(1.0, tip_val))
	return curve


static func _add_sphere_collider(
	parent: SpringBoneSimulator3D,
	node_name: String,
	bone_name: String,
	offset: Vector3,
	radius: float
) -> SpringBoneCollisionSphere3D:
	var col := SpringBoneCollisionSphere3D.new()
	col.name = node_name
	col.bone_name = bone_name
	col.position_offset = offset
	col.radius = radius
	col.inside = false
	parent.add_child(col)
	return col


static func _add_capsule_collider(
	parent: SpringBoneSimulator3D,
	node_name: String,
	bone_name: String,
	offset: Vector3,
	radius: float,
	height: float
) -> SpringBoneCollisionCapsule3D:
	var col := SpringBoneCollisionCapsule3D.new()
	col.name = node_name
	col.bone_name = bone_name
	col.position_offset = offset
	col.radius = radius
	col.height = height
	col.inside = false
	parent.add_child(col)
	return col


static func _append_spec(
	out: Array[Dictionary],
	skeleton: Skeleton3D,
	root_name: String,
	end_name: String,
	stiffness: float,
	drag: float,
	gravity: float,
	radius: float,
	colliders: Array[NodePath],
	group: String,
	curve: Curve
) -> void:
	if skeleton.find_bone(root_name) < 0 or skeleton.find_bone(end_name) < 0:
		return
	out.append({
		"root": root_name,
		"end": end_name,
		"stiffness": stiffness,
		"drag": drag,
		"gravity": gravity,
		"radius": radius,
		"colliders": colliders,
		"group": group,
		"curve": curve,
	})

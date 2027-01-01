extends Node3D

const ANIM_LIB_PATH := "res://assets/actors/Sigrika_v2/animations/sigrika_v2_animations.res"

const NATIVE_HOTKEYS: Array[StringName] = [
	&"Stand01",
	&"Walk_F",
	&"Run_F",
	&"Jump_F",
	&"Sit01",
	&"Talk01",
	&"Byebye01",
	&"Clap01",
	&"Shy",
]

const MIXAMO_CLIPS: Array[StringName] = [
	&"Mixamo_Idle",
	&"Mixamo_Walk",
	&"Mixamo_Run",
	&"Mixamo_Jump",
]

@onready var model_root: Node3D = $SigrikaV2
@onready var sun_light: DirectionalLight3D = $DirectionalLight3D
@onready var camera_pivot: Node3D = $CameraPivot
@onready var camera: Camera3D = $CameraPivot/Camera3D
@onready var status_label: Label = $CanvasLayer/PanelContainer/StatusLabel

var _anim_player: AnimationPlayer = null
var _skeleton: Skeleton3D = null
var _mesh: MeshInstance3D = null
var _face_mat: ShaderMaterial = null
var _head_bone_idx: int = -1

var _current_clip: StringName = &"Stand01"
var _mixamo_index: int = 0
var _face_test_active: bool = false
var _face_test_time: float = 0.0

var _orbit_yaw: float = 0.0
var _orbit_pitch: float = -0.14
var _orbit_dist: float = 2.4
var _pivot_y: float = 1.05
var _sun_yaw_deg: float = 35.0
var _sun_pitch_deg: float = -35.0
var _dragging_orbit: bool = false
var _dragging_pan: bool = false

var _bs_indices: Dictionary = {}


func _ready() -> void:
	_skeleton = model_root.find_child("GeneralSkeleton", true, false) as Skeleton3D
	_mesh = model_root.find_child("R2T1XigelikaMd10011_LOD1", true, false) as MeshInstance3D
	_anim_player = model_root.find_child("AnimationPlayer", true, false) as AnimationPlayer

	if _skeleton:
		_head_bone_idx = _skeleton.find_bone("Head")
	if _mesh:
		_face_mat = _mesh.get_active_material(2) as ShaderMaterial
		for bs_name in ["E_Close", "E_Smile_L", "E_Smile_R", "M_Smile_L", "M_Smile_R", "Pupil_L", "Pupil_R", "Aa"]:
			var idx := _mesh.find_blend_shape_by_name(bs_name)
			if idx >= 0:
				_bs_indices[bs_name] = idx

	if _anim_player:
		var lib := load(ANIM_LIB_PATH) as AnimationLibrary
		if lib:
			if _anim_player.has_animation_library(&""):
				_anim_player.remove_animation_library(&"")
			_anim_player.add_animation_library(&"", lib)
		_play_clip(&"Stand01")

	_apply_camera()
	_apply_sun()
	_update_hud()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_dragging_orbit = mb.pressed
		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			_dragging_pan = mb.pressed
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_orbit_dist = clampf(_orbit_dist - 0.18, 0.50, 4.8)
			_apply_camera()
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_orbit_dist = clampf(_orbit_dist + 0.18, 0.50, 4.8)
			_apply_camera()
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _dragging_orbit:
			_orbit_yaw -= mm.relative.x * 0.008
			_orbit_pitch = clampf(_orbit_pitch - mm.relative.y * 0.008, -1.2, 0.9)
			_apply_camera()
		elif _dragging_pan:
			_pivot_y = clampf(_pivot_y + mm.relative.y * 0.004, 0.35, 1.65)
			_apply_camera()
	elif event is InputEventKey and event.pressed and not event.echo:
		var k := (event as InputEventKey).keycode
		if k >= KEY_1 and k <= KEY_9:
			var idx := k - KEY_1
			if idx < NATIVE_HOTKEYS.size():
				_play_clip(NATIVE_HOTKEYS[idx])
		elif k == KEY_0:
			_play_clip(&"Stand1_Action01")
		elif k == KEY_L:
			_play_clip(&"Land_Roll")
		elif k == KEY_M:
			_play_clip(MIXAMO_CLIPS[_mixamo_index])
			_mixamo_index = (_mixamo_index + 1) % MIXAMO_CLIPS.size()
		elif k == KEY_F:
			_face_test_active = not _face_test_active
			_face_test_time = 0.0
			if not _face_test_active:
				_clear_face_test_shapes()
			_update_hud()
		elif k == KEY_C:
			# Quick close-up on face for SDF & BlendShape inspection
			_orbit_yaw = 0.0
			_orbit_pitch = -0.05
			_orbit_dist = 0.68
			_pivot_y = 1.48
			_apply_camera()
		elif k == KEY_R:
			_orbit_yaw = 0.0
			_orbit_pitch = -0.14
			_orbit_dist = 2.4
			_pivot_y = 1.05
			_apply_camera()


func _process(delta: float) -> void:
	var sun_changed := false
	if Input.is_key_pressed(KEY_LEFT):
		_sun_yaw_deg -= 75.0 * delta
		sun_changed = true
	if Input.is_key_pressed(KEY_RIGHT):
		_sun_yaw_deg += 75.0 * delta
		sun_changed = true
	if Input.is_key_pressed(KEY_UP):
		_sun_pitch_deg = clampf(_sun_pitch_deg - 45.0 * delta, -80.0, -5.0)
		sun_changed = true
	if Input.is_key_pressed(KEY_DOWN):
		_sun_pitch_deg = clampf(_sun_pitch_deg + 45.0 * delta, -80.0, -5.0)
		sun_changed = true
	if sun_changed:
		_sun_yaw_deg = wrapf(_sun_yaw_deg, -180.0, 180.0)
		_apply_sun()
		_update_hud()

	_sync_face_sdf_basis()

	if _face_test_active and _mesh:
		_face_test_time += delta
		_drive_face_blendshape_test(_face_test_time)


func _play_clip(clip_name: StringName) -> void:
	if _anim_player == null or not _anim_player.has_animation(clip_name):
		return
	_current_clip = clip_name
	_anim_player.play(clip_name, 0.15)
	_update_hud()


func _sync_face_sdf_basis() -> void:
	if _face_mat == null or _skeleton == null or _head_bone_idx < 0:
		return
	var head_global := _skeleton.global_transform * _skeleton.get_bone_global_pose(_head_bone_idx)
	var fwd := head_global.basis.z
	var right := -head_global.basis.x
	if fwd.length_squared() > 1e-6:
		_face_mat.set_shader_parameter(&"head_forward", fwd.normalized())
	if right.length_squared() > 1e-6:
		_face_mat.set_shader_parameter(&"head_right", right.normalized())


func _drive_face_blendshape_test(t: float) -> void:
	# Periodic blink (every 2.4s), gentle smile, L/R pupil sweep, and Aa lip-sync vowel
	var blink_phase := fmod(t, 2.4)
	var blink := 0.0
	if blink_phase > 2.15:
		blink = sin((blink_phase - 2.15) / 0.25 * PI)
	var smile := 0.5 + 0.5 * sin(t * 1.4)
	var gaze := sin(t * 1.8)
	var vowel := maxf(0.0, sin(t * 4.5)) * 0.65

	_set_bs("E_Close", clampf(blink, 0.0, 1.0))
	_set_bs("E_Smile_L", smile * 0.55)
	_set_bs("E_Smile_R", smile * 0.55)
	_set_bs("M_Smile_L", smile * 0.75)
	_set_bs("M_Smile_R", smile * 0.75)
	_set_bs("Pupil_L", maxf(gaze, 0.0) * 0.85)
	_set_bs("Pupil_R", maxf(-gaze, 0.0) * 0.85)
	_set_bs("Aa", vowel)


func _clear_face_test_shapes() -> void:
	for k in _bs_indices.keys():
		_set_bs(k, 0.0)


func _set_bs(bs_name: String, val: float) -> void:
	if _mesh and _bs_indices.has(bs_name):
		_mesh.set_blend_shape_value(_bs_indices[bs_name], val)


func _apply_camera() -> void:
	camera_pivot.position = Vector3(0.0, _pivot_y, 0.0)
	camera_pivot.rotation = Vector3(_orbit_pitch, _orbit_yaw, 0.0)
	camera.position = Vector3(0.0, 0.0, _orbit_dist)


func _apply_sun() -> void:
	sun_light.rotation_degrees = Vector3(_sun_pitch_deg, _sun_yaw_deg, 0.0)


func _update_hud() -> void:
	if status_label == null:
		return
	var src_tag := "MIXAMO" if String(_current_clip).begins_with("Mixamo_") else "NATIVE"
	var bs_tag := "ON (Blink+Smile+Pupil+Aa)" if _face_test_active else "OFF"
	status_label.text = (
		"Sigrika_v2 Preview (1.66m | 147 BlendShapes | 53 Humanoid Bones)\n"
		+ "Clip: %s [%s] | Sun Yaw: %.0f deg | Face Test [F]: %s\n"
		+ "[1] Stand01  [2] Walk_F  [3] Run_F  [4] Jump_F  [5] Sit01\n"
		+ "[6] Talk01   [7] Byebye  [8] Clap01 [9] Shy     [0] StandAction  [L] Land\n"
		+ "[M] Cycle Mixamo (Idle/Walk/Run/Jump) | [F] Face Test | [C] Face Zoom | [R] Reset\n"
		+ "Mouse L-Drag: Orbit | R-Drag: Height | Wheel: Zoom | Arrows: Rotate Sun (SDF)"
	) % [_current_clip, src_tag, _sun_yaw_deg, bs_tag]

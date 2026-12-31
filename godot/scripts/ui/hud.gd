extends CanvasLayer

@export var player_path: NodePath

@onready var location_label: Label = $Control/LocationLabel
@onready var fps_label: Label = $Control/FPSLabel
@onready var coords_panel: PanelContainer = $Control/DevCoordsPanel
@onready var coords_label: Label = $Control/DevCoordsPanel/CoordsLabel
@onready var minimap: Control = $Control/DevMinimap

var _player: Node3D
var _show_dev_hud: bool = true

func _ready() -> void:
	_resolve_player()
	_apply_dev_visibility()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F3:
		_show_dev_hud = not _show_dev_hud
		_apply_dev_visibility()

func _process(_delta: float) -> void:
	fps_label.text = "FPS: %d" % Engine.get_frames_per_second()

	if not is_instance_valid(_player):
		_resolve_player()
	if not is_instance_valid(_player):
		return

	var pos: Vector3 = _player.global_position
	var cam := get_viewport().get_camera_3d()
	var heading_vec := -_player.global_transform.basis.z
	if cam:
		heading_vec = -cam.global_transform.basis.z
	heading_vec.y = 0.0
	if heading_vec.length_squared() < 0.0001:
		heading_vec = Vector3.FORWARD
	heading_vec = heading_vec.normalized()

	# Heading angle: 0° = North (-Z), 90° = East (+X), 180° = South (+Z), 270° = West (-X)
	var yaw_deg := wrapf(rad_to_deg(atan2(heading_vec.x, -heading_vec.z)), 0.0, 360.0)
	var cardinal := _degrees_to_cardinal(yaw_deg)

	var speed := 0.0
	if _player is CharacterBody3D:
		var vel := (_player as CharacterBody3D).velocity
		speed = Vector2(vel.x, vel.z).length()

	var zone := _detect_zone(pos)
	location_label.text = "📍 %s" % zone

	if _show_dev_hud:
		coords_label.text = "X: %6.1f   Y: %5.1f   Z: %6.1f\n%s (%.0f°)  |  %.1f m/s  [F3]" % [
			pos.x, pos.y, pos.z, cardinal, yaw_deg, speed
		]
		if minimap and minimap.has_method("update_state"):
			minimap.update_state(pos, yaw_deg)

func _resolve_player() -> void:
	if not player_path.is_empty():
		_player = get_node_or_null(player_path)
	if not is_instance_valid(_player):
		_player = get_tree().current_scene.find_child("Player", true, false) if get_tree().current_scene else null

func _apply_dev_visibility() -> void:
	if coords_panel:
		coords_panel.visible = _show_dev_hud
	if minimap:
		minimap.visible = _show_dev_hud

func _degrees_to_cardinal(deg: float) -> String:
	const DIRS := ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
	var idx := int(round(deg / 45.0)) % 8
	return DIRS[idx]

func _detect_zone(pos: Vector3) -> String:
	# Campus bounds from Untitled_school.glb audit
	if pos.x >= 28.0 and pos.x <= 85.0 and pos.z >= -117.0 and pos.z <= 0.0:
		return "Lapangan Rumput"
	if pos.x >= 21.0 and pos.x <= 92.5 and pos.z >= -124.5 and pos.z <= 7.2:
		return "Lintasan Lari"
	if pos.x >= 14.5 and pos.x <= 60.0 and pos.z >= 10.5 and pos.z <= 39.5:
		return "Lapangan Basket"
	if pos.x >= -62.5 and pos.x <= 7.0 and pos.z >= -120.0 and pos.z <= 44.0:
		return "Gedung Utama (%s)" % _floor_name(pos.y)
	if pos.x >= -62.5 and pos.x <= 73.0 and pos.z >= 44.0 and pos.z <= 106.0:
		return "Gedung Selatan (%s)" % _floor_name(pos.y)
	return "Area Sekolah"

func _floor_name(y: float) -> String:
	if y < 2.2:
		return "L1"
	if y < 6.2:
		return "L2"
	if y < 10.2:
		return "L3"
	if y < 14.2:
		return "L4"
	return "L5+"

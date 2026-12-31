extends Control

## Lightweight 2D dev minimap/radar (zero extra SubViewport or Camera3D overhead).
## Shows world-anchored campus footprint from Untitled_school.glb + player point & facing.

@export var radar_radius: float = 68.0
@export var pixels_per_meter: float = 0.72
@export var grid_step_meters: float = 25.0

const LANDMARKS := [
	# Rect2(min_x, min_z, size_x, size_z), fill_color, border_color
	[Rect2(21.0, -124.4, 71.5, 131.5), Color(0.62, 0.29, 0.24, 0.55), Color(0.85, 0.50, 0.44, 0.75)], # Track
	[Rect2(28.2, -117.0, 56.9, 116.9), Color(0.32, 0.62, 0.28, 0.68), Color(0.55, 0.85, 0.48, 0.8)],  # Grass field
	[Rect2(14.7, 11.0, 45.0, 28.2),    Color(0.55, 0.36, 0.26, 0.55), Color(0.85, 0.75, 0.60, 0.7)],  # Basketball courts
	[Rect2(-62.1, -119.5, 68.8, 163.5), Color(0.86, 0.81, 0.72, 0.68), Color(1.0, 0.96, 0.88, 0.85)], # Main building
	[Rect2(-61.8, 43.9, 134.7, 61.8),  Color(0.80, 0.76, 0.68, 0.62), Color(1.0, 0.96, 0.88, 0.8)],   # South wing
]

var _player_pos: Vector3 = Vector3.ZERO
var _yaw_deg: float = 0.0

func update_state(player_pos: Vector3, yaw_deg: float) -> void:
	_player_pos = player_pos
	_yaw_deg = yaw_deg
	queue_redraw()

func _draw() -> void:
	var center := size * 0.5
	var r := minf(radar_radius, minf(size.x, size.y) * 0.5 - 4.0)
	if r <= 8.0:
		return

	# Outer translucent radar disc
	draw_circle(center, r, Color(0.06, 0.08, 0.11, 0.72))

	# Subtle world-anchored grid clipped inside the circle
	var range_m := r / pixels_per_meter
	var start_x := floorf((_player_pos.x - range_m) / grid_step_meters) * grid_step_meters
	var end_x := _player_pos.x + range_m
	var gx := start_x
	while gx <= end_x:
		var dx := (gx - _player_pos.x) * pixels_per_meter
		if absf(dx) < r:
			var half_h := sqrt(maxf(r * r - dx * dx, 0.0))
			draw_line(
				center + Vector2(dx, -half_h),
				center + Vector2(dx, half_h),
				Color(1.0, 1.0, 1.0, 0.09),
				1.0
			)
		gx += grid_step_meters

	var start_z := floorf((_player_pos.z - range_m) / grid_step_meters) * grid_step_meters
	var end_z := _player_pos.z + range_m
	var gz := start_z
	while gz <= end_z:
		var dz := (gz - _player_pos.z) * pixels_per_meter
		if absf(dz) < r:
			var half_w := sqrt(maxf(r * r - dz * dz, 0.0))
			draw_line(
				center + Vector2(-half_w, dz),
				center + Vector2(half_w, dz),
				Color(1.0, 1.0, 1.0, 0.09),
				1.0
			)
		gz += grid_step_meters

	# Draw campus landmark footprints clamped cleanly inside radar radius
	for entry in LANDMARKS:
		var world_rect: Rect2 = entry[0]
		var fill_col: Color = entry[1]
		var border_col: Color = entry[2]
		_draw_clipped_world_rect(center, r, world_rect, fill_col, border_col)

	# World origin marker (0, 0)
	var origin_local := Vector2(-_player_pos.x, -_player_pos.z) * pixels_per_meter
	if origin_local.length() < r - 3.0:
		var op := center + origin_local
		draw_line(op + Vector2(-3.5, 0), op + Vector2(3.5, 0), Color(1.0, 0.85, 0.35, 0.9), 1.5)
		draw_line(op + Vector2(0, -3.5), op + Vector2(0, 3.5), Color(1.0, 0.85, 0.35, 0.9), 1.5)

	# Camera FOV cone matching facing yaw (0° = North = -Y on screen)
	var fwd_rad := deg_to_rad(_yaw_deg - 90.0)
	var cone_half := deg_to_rad(28.0)
	var cone_len := r * 0.42
	var cone_pts := PackedVector2Array([center])
	for i in range(7):
		var a := lerpf(fwd_rad - cone_half, fwd_rad + cone_half, float(i) / 6.0)
		cone_pts.append(center + Vector2(cos(a), sin(a)) * cone_len)
	draw_colored_polygon(cone_pts, Color(1.0, 0.93, 0.65, 0.22))

	# Player position dot + directional arrow (Wuthering Waves style)
	var fwd := Vector2(cos(fwd_rad), sin(fwd_rad))
	var right := Vector2(-fwd.y, fwd.x)
	var arrow := PackedVector2Array([
		center + fwd * 8.5,
		center - fwd * 4.5 + right * 4.8,
		center - fwd * 2.2,
		center - fwd * 4.5 - right * 4.8,
	])
	draw_colored_polygon(arrow, Color(1.0, 0.95, 0.78, 1.0))
	draw_polyline(PackedVector2Array([arrow[0], arrow[1], arrow[2], arrow[3], arrow[0]]), Color(0.12, 0.14, 0.18, 0.95), 1.2)
	draw_circle(center, 2.2, Color(0.32, 0.78, 1.0, 1.0))

	# Crisp outer rim ring + North marker
	draw_arc(center, r, 0.0, TAU, 48, Color(0.88, 0.85, 0.78, 0.65), 1.5, true)
	draw_string(ThemeDB.fallback_font, center + Vector2(-4.5, -r + 13.0), "N", HORIZONTAL_ALIGNMENT_CENTER, -1, 11, Color(1.0, 0.82, 0.42, 0.95))

func _draw_clipped_world_rect(center: Vector2, r: float, world_rect: Rect2, fill_col: Color, border_col: Color) -> void:
	var min_x := (world_rect.position.x - _player_pos.x) * pixels_per_meter
	var max_x := (world_rect.end.x - _player_pos.x) * pixels_per_meter
	var min_y := (world_rect.position.y - _player_pos.z) * pixels_per_meter
	var max_y := (world_rect.end.y - _player_pos.z) * pixels_per_meter

	# Fast reject if rect is entirely outside bounding circle
	var closest_x := clampf(0.0, min_x, max_x)
	var closest_y := clampf(0.0, min_y, max_y)
	if closest_x * closest_x + closest_y * closest_y >= r * r:
		return

	# Clip polygon to circle with 16-point radial clamp (simple, zero shader/clip node needed)
	var corners := PackedVector2Array([
		Vector2(min_x, min_y),
		Vector2(max_x, min_y),
		Vector2(max_x, max_y),
		Vector2(min_x, max_y),
	])
	var poly := PackedVector2Array()
	for i in range(4):
		var a := corners[i]
		var b := corners[(i + 1) % 4]
		for s in range(6):
			var p := a.lerp(b, float(s) / 6.0)
			if p.length() > r:
				p = p.normalized() * r
			poly.append(center + p)
	draw_colored_polygon(poly, fill_col)
	poly.append(poly[0])
	draw_polyline(poly, border_col, 1.0, true)

extends Node3D
const Crab = preload("res://robot/triwheel_crab.gd")
const Course = preload("res://robot/triwheel_crab_course.gd")
const Backend = preload("res://core/backend_probe.gd")
const ExchangeProgress = preload("res://progression/triwheel_exchange_progress.gd")
var exchange_progress:=ExchangeProgress.new()
var robot: Node3D
var camera: Camera3D
var telemetry: Label
var support_overlay: MeshInstance3D
var support_mesh: ImmediateMesh
var support_overlay_enabled := false
var narrow_course := false
var course_nodes: Array[Node3D] = []
# View-only inspection: the stock chase framing is the reset/default.
const STOCK_OFFSET := Vector3(5, 5.8, 7)
const ORBIT_SENSITIVITY := 0.006
const MIN_ELEVATION := deg_to_rad(12.0)
const MAX_ELEVATION := deg_to_rad(78.0)
var view_yaw := 0.0
var view_elevation := atan2(STOCK_OFFSET.y, Vector2(STOCK_OFFSET.x, STOCK_OFFSET.z).length())
var view_zoom := 1.0
var view_dragging := false

func _ready() -> void:
	var backend := Backend.inspect()
	print("RUSTROLL_BACKEND ", JSON.stringify(backend))
	var overlay := CanvasLayer.new()
	add_child(overlay)
	telemetry = Label.new()
	telemetry.position = Vector2(24, 20)
	telemetry.add_theme_font_size_override("font_size", 20)
	overlay.add_child(telemetry)
	if not backend.verified_rapier:
		telemetry.text = "Experimental Triwheel Crab requires verified Rapier3D."
		return
	var world := WorldEnvironment.new()
	world.environment = Environment.new()
	world.environment.background_mode = Environment.BG_COLOR
	world.environment.background_color = Color(0.06, 0.075, 0.09)
	world.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	world.environment.ambient_light_color = Color(0.54, 0.57, 0.65)
	world.environment.ambient_light_energy = 0.5
	add_child(world)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-55, -30, 0)
	light.light_color = Color(1, 0.87, 0.68)
	light.shadow_enabled = true
	add_child(light)
	_block(Vector3(0, -0.25, 0), Vector3(32, 0.5, 32))
	_set_course_mode(false)
	# Non-colliding reference marks make translation and yaw apparent.
	for i in range(-14, 15, 2):
		_mark(Vector3(i, 0.003, 0), Vector3(0.025, 0.005, 30))
		_mark(Vector3(0, 0.003, i), Vector3(30, 0.005, 0.025))
	_spawn_crab(true)
	camera = Camera3D.new()
	add_child(camera)
	camera.current = true
	support_overlay = MeshInstance3D.new()
	support_mesh = ImmediateMesh.new()
	support_overlay.mesh = support_mesh
	var support_mat := StandardMaterial3D.new()
	support_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	support_mat.vertex_color_use_as_albedo = true
	support_overlay.material_override = support_mat
	add_child(support_overlay)
	camera.fov = 58
	_camera_follow(1.0)
func _set_course_mode(narrow: bool) -> void:
	for track in course_nodes:
		remove_child(track)
		track.queue_free()
	course_nodes.clear()
	narrow_course = narrow
	if narrow_course:
		course_nodes.append(Course.build_narrow_passage(self))
		course_nodes.append(Course.build_stance_exchange(self))
	else:
		course_nodes.append(Course.build(self, true, true))
		course_nodes.append(Course.build_clearance(self, true))

func _spawn_crab(articulated: bool) -> void:
	var relieved := false
	var assisted := false
	var curved := false
	var geared := false
	if is_instance_valid(robot):
		relieved = robot.low_scrub
		assisted = robot.heading_assist
		curved = robot.curve_drive
		geared = robot.stance_gearing
		remove_child(robot)
		robot.queue_free()
	robot = Crab.new()
	robot.variable_stance = articulated
	robot.low_scrub = relieved
	robot.heading_assist = assisted
	robot.curve_drive = curved
	robot.stance_gearing = geared
	add_child(robot)
	exchange_progress.bind(robot,narrow_course)

func _physics_process(_delta:float)->void:
	if narrow_course and is_instance_valid(robot):exchange_progress.sample(robot,Engine.get_physics_frames())

func exchange_snapshot()->Dictionary:
	return exchange_progress.snapshot()
func _mark(pos: Vector3, size: Vector3) -> void:
	var mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mesh.mesh = box
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.42, 0.35, 0.24)
	mesh.material_override = material
	mesh.position = pos
	add_child(mesh)
func _block(pos: Vector3, size: Vector3) -> void:
	var body := StaticBody3D.new()
	body.position = pos
	add_child(body)
	var box := BoxShape3D.new()
	box.size = size
	var coll := CollisionShape3D.new()
	coll.shape = box
	body.add_child(coll)
	var mesh := MeshInstance3D.new()
	var visual := BoxMesh.new()
	visual.size = size
	mesh.mesh = visual
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.20, 0.23, 0.24)
	mesh.material_override = mat
	body.add_child(mesh)
func _view_offset() -> Vector3:
	if is_zero_approx(view_yaw) and is_equal_approx(view_zoom, 1.0) and is_equal_approx(view_elevation, atan2(STOCK_OFFSET.y, Vector2(STOCK_OFFSET.x, STOCK_OFFSET.z).length())):
		return STOCK_OFFSET
	var azimuth := atan2(STOCK_OFFSET.x, STOCK_OFFSET.z) + view_yaw
	var distance := STOCK_OFFSET.length() * view_zoom
	var horizontal := cos(view_elevation) * distance
	return Vector3(sin(azimuth) * horizontal, sin(view_elevation) * distance, cos(azimuth) * horizontal)

func _reset_view() -> void:
	view_yaw = 0.0
	view_elevation = atan2(STOCK_OFFSET.y, Vector2(STOCK_OFFSET.x, STOCK_OFFSET.z).length())
	view_zoom = 1.0
	view_dragging = false

func _unhandled_input(event: InputEvent) -> void:
	if not is_instance_valid(camera):
		return
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_RIGHT:
			view_dragging = event.pressed
			get_viewport().set_input_as_handled()
		elif event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			var amount := -1.0 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0
			view_zoom = clampf(view_zoom * pow(1.15, amount), 0.55, 1.9)
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and view_dragging:
		view_yaw = wrapf(view_yaw - event.relative.x * ORBIT_SENSITIVITY, -PI, PI)
		view_elevation = clampf(view_elevation + event.relative.y * ORBIT_SENSITIVITY, MIN_ELEVATION, MAX_ELEVATION)
		get_viewport().set_input_as_handled()

func _camera_follow(delta: float) -> void:
	var focus: Vector3 = robot.core.global_position
	camera.global_position = camera.global_position.lerp(focus + _view_offset(), 1.0 - exp(-8.0 * delta))
	camera.look_at(focus + Vector3.UP * 0.15)
func _support_line(a: Vector3, b: Vector3, color: Color) -> void:
	support_mesh.surface_set_color(color)
	support_mesh.surface_add_vertex(to_local(a))
	support_mesh.surface_set_color(color)
	support_mesh.surface_add_vertex(to_local(b))

func _draw_support(s: Dictionary) -> void:
	support_mesh.clear_surfaces()
	if not support_overlay_enabled or s.support_points.is_empty():
		return
	var color := Color(0.35, 0.95, 0.44) if s.support_margin_valid and s.support_margin >= Crab.HOP_MIN_MARGIN else Color(1.0, 0.49, 0.17)
	var points: PackedVector3Array = s.support_points
	var lift := Vector3.UP * 0.045
	support_mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	var height_sum := 0.0
	for point in points:
		var p := point + lift
		_support_line(p - Vector3.RIGHT * 0.1, p + Vector3.RIGHT * 0.1, color)
		_support_line(p - Vector3.BACK * 0.1, p + Vector3.BACK * 0.1, color)
		height_sum += point.y
	if s.support_margin_valid:
		for i in 3:
			_support_line(points[i] + lift, points[(i + 1) % 3] + lift, color)
		var centre: Vector3 = s.support_projection
		var projected := Vector3(centre.x, height_sum / 3.0 + lift.y, centre.z)
		_support_line(centre, projected, color)
		_support_line(projected - Vector3.RIGHT * 0.15, projected + Vector3.RIGHT * 0.15, color)
		_support_line(projected - Vector3.BACK * 0.15, projected + Vector3.BACK * 0.15, color)
	support_mesh.surface_end()

func _process(delta: float) -> void:
	if not is_instance_valid(robot): return
	_camera_follow(delta)
	var s: Dictionary = robot.get_motion_snapshot()
	var c: Array = s.wheel_contacts
	_draw_support(s)
	var support: Vector3i = s.support_contacts
	var margin := ("%.2f m" % s.support_margin) if s.support_margin_valid else "not triangulated"
	telemetry.text = "RUSTROLL | EXPERIMENTAL TRIWHEEL CRAB | RAPIER VERIFIED\nWASD six-direction translation, Q/E spin, 1 equal drive, 2 opposing pair\nHold C to coast zero-rate discs, release to brake; R resets lab\nPhysical grade toward -Z / W; T toggles idle-disc low-grip experiment [%s]\nV swaps articulated/fixed chassis (fresh spawn) [%s]; Z widen/lower, X narrow/raise\n7/8/9 recall wide/mid/narrow; fine adjust with Z/X\nH heading assist [%s]; J curved drive [%s] (articulated only)\nTrack 1 S: low clearance (7). Track 2 S: narrow slot (9), change bay (7)\nTrack 2: low beam, crest, descent. Hold/release Space for stance spring-hop [%s]\nStance target %.2f actual angles %s deg\n%.2f m/s  |  upright %.3f  |  contacts %d / %d / %d\nSupport %d / %d / %d | stance margin %s (static proxy); G view support [%s]\nDemand %s rad/s   actual %s rad/s" % [
		"ON" if robot.low_scrub else "OFF", "ARTICULATED" if robot.variable_stance else "FIXED", "ON" if robot.heading_assist else "OFF", "ACTIVE" if s.curve_active else ("ON" if robot.curve_drive else "OFF"), s.hop_status, s.stance_target, str((s.stance_angles * (180.0 / PI)).snapped(Vector3.ONE)), s.velocity.length(), s.upright, c[0], c[1], c[2], support.x, support.y, support.z, margin, "ON" if support_overlay_enabled else "OFF", str(s.requested.snapped(Vector3.ONE * 0.1)), str(s.rates.snapped(Vector3.ONE * 0.1))]
	telemetry.text += "\nK stance gearing [%s] | planar demand x%.2f" % [("ON" if robot.variable_stance else "FIXED / INACTIVE") if robot.stance_gearing else "OFF",s.gear_scale]
	telemetry.text += "\nRMB drag camera | wheel zoom | F reset view (WASD remains body-relative)"
	telemetry.text += "\nN switches track (fresh spawn): %s" % ("STANCE EXCHANGE" if narrow_course else "GRADE / LOW BEAM")
	if narrow_course:telemetry.text+="\n"+exchange_progress.hint()
func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and not event.echo and event.physical_keycode == KEY_SPACE and is_instance_valid(robot):
		if event.pressed:
			robot.begin_hop_charge()
		else:
			robot.release_hop_charge()
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_R:
			get_tree().reload_current_scene()
		elif event.physical_keycode == KEY_F and is_instance_valid(camera):
			_reset_view()
		elif event.physical_keycode == KEY_T and is_instance_valid(robot):
			robot.low_scrub = not robot.low_scrub
		elif event.physical_keycode == KEY_H and is_instance_valid(robot):
			robot.heading_assist = not robot.heading_assist
		elif event.physical_keycode == KEY_K and is_instance_valid(robot):
			robot.stance_gearing = not robot.stance_gearing
		elif event.physical_keycode == KEY_J and is_instance_valid(robot):
			robot.curve_drive = not robot.curve_drive
		elif event.physical_keycode in [KEY_7, KEY_8, KEY_9] and is_instance_valid(robot):
			# Fast stance *selection*, not fast stance motion: reuse the same
			# finite, rate-limited native arms and charge/release guards.
			robot.set_stance(float(event.physical_keycode - KEY_7) * 0.5)
		elif event.physical_keycode == KEY_G:
			support_overlay_enabled = not support_overlay_enabled
		elif event.physical_keycode == KEY_N and is_instance_valid(robot):
			var articulated: bool = robot.variable_stance
			_set_course_mode(not narrow_course)
			_spawn_crab(articulated)
		elif event.physical_keycode == KEY_V and is_instance_valid(robot):
			_spawn_crab(not robot.variable_stance)

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		view_dragging = false
		if is_instance_valid(robot):
			robot.cancel_hop_charge()

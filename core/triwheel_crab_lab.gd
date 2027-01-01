extends Node3D
const Crab = preload("res://robot/triwheel_crab.gd")
const Course = preload("res://robot/triwheel_crab_course.gd")
const Backend = preload("res://core/backend_probe.gd")
var robot: Node3D
var camera: Camera3D
var telemetry: Label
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
	Course.build(self, true, true)
	Course.build_clearance(self, true)
	# Non-colliding reference marks make translation and yaw apparent.
	for i in range(-14, 15, 2):
		_mark(Vector3(i, 0.003, 0), Vector3(0.025, 0.005, 30))
		_mark(Vector3(0, 0.003, i), Vector3(30, 0.005, 0.025))
	_spawn_crab(true)
	camera = Camera3D.new()
	add_child(camera)
	camera.current = true
	camera.fov = 58
	_camera_follow(1.0)
func _spawn_crab(articulated: bool) -> void:
	var relieved := false
	var assisted := false
	if is_instance_valid(robot):
		relieved = robot.low_scrub
		assisted = robot.heading_assist
		remove_child(robot)
		robot.queue_free()
	robot = Crab.new()
	robot.variable_stance = articulated
	robot.low_scrub = relieved
	robot.heading_assist = assisted
	add_child(robot)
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
func _camera_follow(delta: float) -> void:
	var focus: Vector3 = robot.core.global_position
	camera.global_position = camera.global_position.lerp(focus + Vector3(5, 5.8, 7), 1.0 - exp(-8.0 * delta))
	camera.look_at(focus + Vector3.UP * 0.15)
func _process(delta: float) -> void:
	if not is_instance_valid(robot): return
	_camera_follow(delta)
	var s: Dictionary = robot.get_motion_snapshot()
	var c: Array = s.wheel_contacts
	telemetry.text = "RUSTROLL | EXPERIMENTAL TRIWHEEL CRAB | RAPIER VERIFIED\nWASD six-direction translation, Q/E spin, 1 equal drive, 2 opposing pair\nHold C to coast zero-rate discs, release to brake; R resets lab\nPhysical grade toward -Z / W; T toggles idle-disc low-grip experiment [%s]\nV swaps articulated/fixed chassis (fresh spawn) [%s]; Z widen/lower, X narrow/raise\nH heading assist [%s] (articulated translation only)\nS: low clearance gate; lower with Z. Hold/release Space for stance spring-hop [%s]\nStance target %.2f actual angles %s deg\n%.2f m/s  |  upright %.3f  |  contacts %d / %d / %d\nDemand %s rad/s   actual %s rad/s" % [
		"ON" if robot.low_scrub else "OFF", "ARTICULATED" if robot.variable_stance else "FIXED", "ON" if robot.heading_assist else "OFF", s.hop_status, s.stance_target, str((s.stance_angles * (180.0 / PI)).snapped(Vector3.ONE)), s.velocity.length(), s.upright, c[0], c[1], c[2], str(s.requested.snapped(Vector3.ONE * 0.1)), str(s.rates.snapped(Vector3.ONE * 0.1))]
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
		elif event.physical_keycode == KEY_T and is_instance_valid(robot):
			robot.low_scrub = not robot.low_scrub
		elif event.physical_keycode == KEY_H and is_instance_valid(robot):
			robot.heading_assist = not robot.heading_assist
		elif event.physical_keycode == KEY_V and is_instance_valid(robot):
			_spawn_crab(not robot.variable_stance)

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT and is_instance_valid(robot):
		robot.cancel_hop_charge()

extends Node3D
const RobotScene = preload("res://robot/roll_robot.tscn")
const Backend = preload("res://core/backend_probe.gd")
const CameraScript = preload("res://core/follow_camera.gd")
var robot: Node3D
var telemetry: Label
var backend: Dictionary
var reference_mode := false

func _ready() -> void:
	backend = Backend.inspect()
	print("RUSTROLL_BACKEND ", JSON.stringify(backend))
	reference_mode = "--reference-only" in OS.get_cmdline_user_args()
	var overlay := CanvasLayer.new()
	add_child(overlay)
	telemetry = Label.new()
	telemetry.position = Vector2(24, 20)
	telemetry.add_theme_font_size_override("font_size", 20)
	overlay.add_child(telemetry)
	if not backend.verified_rapier and not reference_mode:
		telemetry.text = "RUSTROLL: Rapier3D not verified.\nActive: %s\nInstall the pinned extension; no game run admitted." % backend.active_server_class
		push_warning("RUSTROLL: missing verified Rapier backend; blocked")
		return
	_build_room()
	robot = RobotScene.instantiate()
	robot.position = Vector3(0, 0.95, 3.5)
	add_child(robot)
	var camera: Camera3D = CameraScript.new()
	add_child(camera)
	camera.current = true
	camera.attach(robot)

func _mat(color: Color, metallic := 0.0) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.metallic = metallic
	material.roughness = 0.8
	return material

func _block(pos: Vector3, size: Vector3, rot: float, material: Material) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = pos
	body.rotation.x = rot
	body.collision_layer = 1
	body.collision_mask = 0
	add_child(body)
	var mesh := BoxMesh.new()
	mesh.size = size
	var visible := MeshInstance3D.new()
	visible.mesh = mesh
	visible.material_override = material
	body.add_child(visible)
	var shape := BoxShape3D.new()
	shape.size = size
	var collision := CollisionShape3D.new()
	collision.shape = shape
	body.add_child(collision)
	return body

func _build_room() -> void:
	var base := _mat(Color(0.23, 0.24, 0.25), 0.3)
	var edge := _mat(Color(0.47, 0.29, 0.12), 0.55)
	var ramp := _mat(Color(0.40, 0.43, 0.42), 0.65)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.06, 0.075, 0.09)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.54, 0.57, 0.65)
	env.environment.ambient_light_energy = 0.43
	add_child(env)
	var main_light := DirectionalLight3D.new()
	main_light.rotation_degrees = Vector3(-48, -32, 0)
	main_light.light_color = Color(1.0, 0.80, 0.55)
	main_light.light_energy = 1.25
	main_light.shadow_enabled = true
	add_child(main_light)
	_block(Vector3(0, -0.35, 0), Vector3(14, 0.7, 14), 0.0, base)
	# Ramp rotates around X so -Z travel climbs. Top at the start meets floor.
	_block(Vector3(0, 0.83, -10.50), Vector3(5.8, 0.26, 7.4), 0.25, ramp)
	_block(Vector3(0, 1.67, -15.9), Vector3(5.8, 0.28, 4.0), 0.0, base)
	_block(Vector3(0, 0.83, -21.3), Vector3(5.8, 0.26, 7.4), -0.25, ramp)
	_block(Vector3(0, -0.35, -26.6), Vector3(10, 0.7, 4.2), 0.0, base)
	# A side practice girder with two transfer heights; falling to the
	# adjacent floor is recoverable, not hidden collision.
	var practice_rail := _block(Vector3(4.1, 0.13, -1.0), Vector3(1.35, 0.26, 7.0), 0.0, edge)
	practice_rail.add_to_group("rustroll_grind_surface")
	practice_rail.set_meta("surface_id", "lab_practice_rail")
	_block(Vector3(4.1, 0.37, -5.0), Vector3(1.35, 0.25, 1.0), 0.0, ramp)
	_block(Vector3(4.1, 0.65, -6.8), Vector3(1.35, 0.28, 2.0), 0.0, edge)
	# Floor edge strips are visible but not track guidance or scoring geometry.
	for side in [-1.0, 1.0]:
		_block(Vector3(side * 6.55, 0.12, 0), Vector3(0.2, 0.24, 13.6), 0.0, edge)
		_block(Vector3(side * 2.8, 1.95, -15.9), Vector3(0.18, 0.25, 4.0), 0.0, edge)

func _process(_delta: float) -> void:
	if not is_instance_valid(robot):
		return
	var s: Dictionary = robot.get_motion_snapshot()
	if s.is_empty():
		return
	telemetry.text = "RUSTROLL | %s\nWASD / arrows drive • Q/E lean • Space hold/release hop • C slide/grind (+ full Q/E exit) • Shift brake • R recover\nH hold overdrive | T precision | G + A/D low-speed pivot | Y hold self-right • I/K air nose up/down • Z/X camera orbit • B recenter • M motion toggle\n%.2f m/s | %s | %s | charge %d%% | lean %.0f° | upright %.2f | axle %.1f rad/s" % [
		("RAPIER VERIFIED" if backend.verified_rapier else "REFERENCE ONLY - NOT RAPIER"),
		s.speed, ("contact" if s.grounded else "air"), ("grind " + s.grind_surface if s.grinding else ("slide" if s.sliding else ("precision" if s.precision else ("overdrive" if s.overdrive else ("service pivot" if s.pivot else "grip"))))), int(s.charge * 100.0),
		rad_to_deg(s.lean), s.upright, s.wheel_rate]

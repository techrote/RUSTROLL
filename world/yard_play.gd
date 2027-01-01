extends Node3D
const Backend = preload("res://core/backend_probe.gd")
const RobotScene = preload("res://robot/roll_robot.tscn")
const YardScene = preload("res://districts/dismantling_yard.tscn")
const CameraScript = preload("res://core/follow_camera.gd")
const Progression = preload("res://progression/yard_progression.gd")
const ProgressHud = preload("res://ui/progression_hud.gd")
var robot: Node3D
var status: Label
var backend: Dictionary
var yard: Node3D
var last_marker := "Maintenance bay"

func _ready() -> void:
	backend = Backend.inspect()
	var reference := "--reference-only" in OS.get_cmdline_user_args()
	var ui := CanvasLayer.new()
	add_child(ui)
	status = Label.new()
	ui.add_child(status)
	status.position = Vector2(22, 18)
	status.add_theme_font_size_override("font_size", 18)
	if not backend.verified_rapier and not reference:
		status.text = "Dismantling Yard blocked: actual Rapier backend not verified."
		return
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_COLOR
	environment.environment.background_color = Color("#2e3538")
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = Color("#a0a8b0")
	environment.environment.ambient_light_energy = 0.50
	add_child(environment)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42, -38, 0)
	sun.light_color = Color("#f4d0a2")
	sun.light_energy = 1.4
	sun.shadow_enabled = true
	add_child(sun)
	yard = YardScene.instantiate()
	add_child(yard)
	robot = RobotScene.instantiate()
	robot.position = yard.START
	add_child(robot)
	yard.bind_player(robot.core)
	var progression := Progression.new()
	add_child(progression)
	progression.bind(yard, robot, "user://rustroll-progression-v1.json" if backend.verified_rapier else "user://rustroll-progression-v1-reference.json")
	yard.bind_shortcut(robot, progression)
	var progress_hud := ProgressHud.new()
	ui.add_child(progress_hud)
	progress_hud.attach(progression)
	progress_hud.position.y = 235
	yard.marker_reached.connect(func(id: String, kind: String, _snapshot: Dictionary):
		last_marker = "%s (%s)" % [id, kind])
	var camera: Camera3D = CameraScript.new()
	add_child(camera)
	camera.current = true
	camera.attach(robot)

func _process(_delta: float) -> void:
	if is_instance_valid(robot):
		var s: Dictionary = robot.get_motion_snapshot()
		status.text = "%s | Dismantling Yard\nWASD drive • Q/E lean • Space charge hop • C slide/grind (+ Q/E exit) • Shift brake • R recover • Hold V skid • I/K air pitch • H overdrive | T precision drive | Y self-right\n%.2f m/s | %s | Last physical marker: %s\nClimb direct or take the rust-red Foundry spur at first landing.\nFinish to bank; return west Sorting Gallery or east Crane. R forfeits.\nCrane Rack east spur: Rustwash chute, hop sill or east spillrail. Rear service: weighbridge / amber inspection gate to Rustwash.\nSpillrail return: broad green pad; or raised east countergrade traverse from inspection.\nScrap court behind inspection: push the side of the amber shuttle; green through-line returns west.\nSkid: %s | %s\n%s\n%s" % ["Rapier verified" if backend.verified_rapier else "REFERENCE ONLY — NOT RAPIER", s.speed, ("grind " + s.grind_surface if s.grinding else ("slide" if s.sliding else ("precision" if s.precision else ("overdrive" if s.overdrive else "grip")))), last_marker, ("not fitted" if not s.mounted_skid else ("blocked" if s.skid_blocked else ("deployed / contact" if s.skid_contact else ("deployed" if s.skid_deployed else "stowed")))), yard.freight_lift.status_text(), yard.crane_bridge.status_text(), yard.sorting_turntable.status_text()]

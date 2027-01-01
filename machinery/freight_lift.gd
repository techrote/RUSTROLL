extends AnimatableBody3D
## Contact-carried freight shuttle; player bodies are never reparented or moved by script.
const Store = preload("res://save/progression_store.gd")
const LOWER := Vector3(14.5, 0, -5)
const UPPER := Vector3(14.5, 3.15, -49)
const WIDTH := 8.0
const LENGTH := 6.0
const SPEED := 5.0
const ACCEL := 1.5
const PRICE := 30
var robot: Node3D
var progression: Node
var trip := 0 # 0 lower dock, 1 ascending, 2 upper dock, -1 returning
var empty_ticks := 0
var return_with_rider := false
var speed := 0.0
var lift_light: StandardMaterial3D
var availability := false

func _ready() -> void:
	position = LOWER
	sync_to_physics = true
	collision_layer = 1
	collision_mask = 0
	var deck_mat := StandardMaterial3D.new()
	deck_mat.albedo_color = Color("#75563d")
	deck_mat.metallic = 0.55
	var rail_mat := StandardMaterial3D.new()
	rail_mat.albedo_color = Color("#b8a077")
	rail_mat.metallic = 0.6
	_box(Vector3(0,-0.25,0), Vector3(WIDTH,0.5,LENGTH), deck_mat)
	# Physical end buffers; western side intentionally remains open for both docks.
	_box(Vector3(0,0.28,LENGTH/2-0.12), Vector3(WIDTH,0.56,0.24), rail_mat)
	_box(Vector3(0,0.28,-LENGTH/2+0.12), Vector3(WIDTH,0.56,0.24), rail_mat)
	_box(Vector3(WIDTH/2-0.12,0.55,0), Vector3(0.24,1.1,LENGTH), rail_mat)
	var grip := PhysicsMaterial.new()
	grip.friction = 1.0
	grip.rough = true
	physics_material_override = grip
	lift_light = StandardMaterial3D.new()
	lift_light.emission_enabled = true
	_box(Vector3(WIDTH/2-0.2,1.2,0), Vector3(0.35,0.3,1.2), lift_light, false)
	availability = true

func _box(at: Vector3, size: Vector3, mat: StandardMaterial3D, solid := true) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	var visual := MeshInstance3D.new()
	visual.mesh = mesh
	visual.material_override = mat
	visual.position = at
	add_child(visual)
	if solid:
		var box := BoxShape3D.new()
		box.size = size
		var col := CollisionShape3D.new()
		col.shape = box
		col.position = at
		add_child(col)

func bind_session(owner_robot: Node3D, session: Node) -> void:
	robot = owner_robot
	progression = session

func _unlocked() -> bool:
	return is_instance_valid(progression) and Store.LIFT_ID in progression.data.unlocks

func _aboard() -> bool:
	if not is_instance_valid(robot) or not robot.is_active_player():
		return false
	var local: Vector3 = to_local(robot.wheel.global_position)
	return absf(local.x) < WIDTH * 0.5 - 0.1 and absf(local.z) < LENGTH * 0.5 - 0.1 and local.y > 0.35 and local.y < 1.35 and self in robot.wheel.get_colliding_bodies()

func _within_platform() -> bool:
	if not is_instance_valid(robot):
		return false
	var local: Vector3 = to_local(robot.wheel.global_position)
	return absf(local.x) < WIDTH * 0.5 + 0.3 and absf(local.z) < LENGTH * 0.5 + 0.3 and local.y > -0.2 and local.y < 2.5

func interact() -> bool:
	if not availability or trip not in [0, 2] or not _aboard() or robot.core.linear_velocity.length() > 0.8 or not is_instance_valid(progression):
		return false
	# A paid shuttle is a reversible shortcut. Explicitly return the
	# stationary rider from the upper dock; never purchase again or synthesize
	# an entry/summit/finish marker. Empty auto-return retains its old path.
	if trip == 2:
		if not _unlocked():
			return false
		return_with_rider = true
		trip = -1
		return true
	if not _unlocked() and not progression.buy_available_shortcut(Store.LIFT_ID, availability):
		return false
	return_with_rider = false
	trip = 1
	return true

func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.physical_keycode == KEY_F and event.pressed and not event.echo:
		interact()

func _physics_process(delta: float) -> void:
	if trip == 1 or trip == -1:
		# AnimatableBody sync_to_physics transfers platform motion through solver contacts.
		var goal := UPPER if trip == 1 else LOWER
		var target_speed := minf(SPEED, sqrt(2.0 * ACCEL * position.distance_to(goal)))
		speed = move_toward(speed, target_speed, ACCEL * delta)
		position = position.move_toward(goal, maxf(0.08, speed) * delta)
		if position.is_equal_approx(goal):
			trip = 2 if trip == 1 else 0
			return_with_rider = false
			empty_ticks = 0
			speed = 0.0
	elif trip == 2:
		# Wait until robot is actually off the platform, not merely bouncing.
		empty_ticks = 0 if _within_platform() else empty_ticks + 1
		if empty_ticks >= 120:
			return_with_rider = false
			trip = -1
	var lamp := Color("#d9ab53") if not _unlocked() else Color("#85db9f")
	if trip == 1 or trip == -1:
		lamp = Color("#e27b45")
	lift_light.albedo_color = lamp
	lift_light.emission = lamp
	lift_light.emission_energy_multiplier = 1.6

func status_text() -> String:
	if trip == 1:
		return "Freight shuttle ascending â€” stay aboard, brake"
	if trip == -1:
		return "Freight shuttle descending - stay aboard, brake" if return_with_rider else "Freight shuttle returning (empty)"
	if trip == 2:
		return "Freight shuttle upper dock - exit west to summit; or brake aboard, F to descend"
	if _unlocked():
		return "Freight shuttle unlocked â€” cross entry, east dock; board, brake, F"
	return "Freight shuttle: earn a descent; cross entry then east dock, board, brake, F (30 points)"

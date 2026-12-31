extends Node3D
## One finite physical spare, a single runtime body and a single custody record.
## G gathers a nearby stopped spare; H releases the same object. Neither action
## involves a fitted robot component or changes the robot's intrinsic handling.
const Store = preload("res://save/salvage_store.gd")
const PICK_REACH := 1.45
const SHAPE_SIZE := Vector3(0.54, 0.34, 0.44)
var robot: Node3D
var body: RigidBody3D
var collider: CollisionShape3D
var data: Dictionary
var path: String
var enabled := false
var notice := ""
var _checkpoint_ticks := 0

func bind(owner_robot: Node3D, save_path: String) -> bool:
	robot = owner_robot
	path = save_path
	var result := Store.read(path)
	if not result.ok:
		notice = result.reason + "; original preserved. Salvage unavailable."
		return false
	data = result.data
	_make_tray()
	body = RigidBody3D.new()
	body.name = Store.ID
	body.add_to_group("rustroll_salvage")
	body.set_meta("part_id", Store.ID)
	body.mass = 1.8
	body.collision_layer = 8
	body.collision_mask = 1 | 2 | 4
	body.continuous_cd = true
	collider = CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = SHAPE_SIZE
	collider.shape = shape
	body.add_child(collider)
	_box(body, SHAPE_SIZE, Vector3.ZERO, Color("#b47736"))
	_box(body, Vector3(0.48,0.22,0.46), Vector3.ZERO, Color("#363b3d"))
	_box(body, Vector3(0.16,0.35,0.46), Vector3.ZERO, Color("#d4ac57"))
	add_child(body)
	enabled = true
	if data.state == "carried":
		_stow()
	else:
		body.global_transform = Store.pose(data)
		body.linear_velocity = Store.vector(data.velocity)
		body.angular_velocity = Store.vector(data.spin)
		# Restore the same identity. An off-world save is sent to the visible
		# tray on the next physics tick, never silently converted to inventory.
	robot.recovery_started.connect(checkpoint)
	return true

func _box(parent: Node3D, size: Vector3, offset: Vector3, color: Color) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.metallic = 0.45
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = mat
	instance.position = offset
	parent.add_child(instance)

func _make_tray() -> void:
	# The opening apron already supports the loose body; these actual low
	# steel rims keep the offworld recovery point readable, outside the run.
	var tray := Node3D.new()
	tray.name = "RecoveryTray"
	add_child(tray)
	tray.global_position = Store.TRAY - Vector3(0, 0.45, 0)
	_box(tray, Vector3(1.25,0.025,1.20), Vector3(0,0.015,0), Color("#c99a32"))
	for side in [-1.0,1.0]:
		var rim := StaticBody3D.new()
		rim.position = Vector3(side*0.64,0.095,0)
		rim.collision_layer = 1
		rim.collision_mask = 0
		tray.add_child(rim)
		var col := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = Vector3(0.12,0.19,1.25)
		col.shape = shape
		rim.add_child(col)
		_box(rim, shape.size, Vector3.ZERO, Color("#5b654b"))

func _write(next: Dictionary) -> bool:
	var err := Store.write(path, next)
	if err != OK:
		notice = "Custody write failed (%d); item not transacted." % err
		return false
	data = next
	notice = ""
	return true

func _stow() -> void:
	body.freeze = true
	body.collision_layer = 0
	body.collision_mask = 0
	body.visible = false
	body.linear_velocity = Vector3.ZERO
	body.angular_velocity = Vector3.ZERO

func _unstow(pose: Transform3D, velocity: Vector3, spin: Vector3) -> void:
	body.global_transform = pose
	body.visible = true
	body.collision_layer = 8
	body.collision_mask = 1 | 2 | 4
	body.freeze = false
	body.linear_velocity = velocity
	body.angular_velocity = spin
	body.sleeping = false

func _near() -> bool:
	if not enabled or data.state == "carried" or not robot.is_active_player() or robot.core.global_position.distance_to(body.global_position) > PICK_REACH:
		return false
	if robot.core.linear_velocity.length() > 2.0 or body.linear_velocity.length() > 1.5:
		return false
	var ray := PhysicsRayQueryParameters3D.create(robot.core.global_position, body.global_position, 1)
	return get_world_3d().direct_space_state.intersect_ray(ray).is_empty()

## Explicit normal game interaction; the same live body is stowed, never replaced.
func collect() -> bool:
	if not _near():
		return false
	var next := Store.record("carried", body.global_transform, data.condition)
	if not _write(next):
		return false
	_stow()
	return true

func release_spare() -> bool:
	if not enabled or data.state != "carried" or not robot.is_active_player():
		return false
	var forward: Vector3 = robot.heading
	var origin: Vector3 = robot.core.global_position + forward * 1.30 + Vector3.UP * 0.30
	var pose := Transform3D(Basis.IDENTITY, origin)
	var check := PhysicsShapeQueryParameters3D.new()
	check.shape = collider.shape
	check.transform = pose
	check.collision_mask = 1 | 2 | 4
	check.margin = 0.03
	if not get_world_3d().direct_space_state.intersect_shape(check, 1).is_empty():
		notice = "Release blocked; choose clear space."
		return false
	var velocity: Vector3 = robot.core.linear_velocity
	var next := Store.record("loose", pose, data.condition, velocity)
	if not _write(next):
		return false
	_unstow(pose, velocity, Vector3.ZERO)
	return true

func checkpoint() -> void:
	if not enabled or not is_instance_valid(body) or data.state == "carried":
		return
	var next := Store.record(data.state, body.global_transform, data.condition, body.linear_velocity, body.angular_velocity)
	# Avoid creating a save each physics tick, but flush real changes on recovery.
	if next != data:
		_write(next)

func _physics_process(_delta: float) -> void:
	if not enabled or data.state == "carried":
		return
	if body.global_position.y < -12.0 or absf(body.global_position.x) > 80.0 or absf(body.global_position.z) > 200.0:
		var pose := Transform3D(Basis.IDENTITY, Store.TRAY)
		if _write(Store.record("tray", pose, data.condition)):
			_unstow(pose, Vector3.ZERO, Vector3.ZERO)
			notice = "Offworld spare returned to marked recovery tray."
		return
	_checkpoint_ticks += 1
	if _checkpoint_ticks >= 60:
		_checkpoint_ticks = 0
		checkpoint()

func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_G and collect():
			get_viewport().set_input_as_handled()
		elif event.physical_keycode == KEY_H and release_spare():
			get_viewport().set_input_as_handled()

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		checkpoint()

func display_text() -> String:
	if not enabled:
		return notice
	if data.state == "carried":
		return "Spare roller • carried · H release · condition %.0f%%%s" % [data.condition*100.0, ("\n"+notice) if not notice.is_empty() else ""]
	var distance: float = body.global_position.distance_to(robot.core.global_position)
	return "Spare roller • %s · %.1f m · condition %.0f%%%s%s" % [data.state, distance, data.condition*100.0, (" · G collect" if robot.core.linear_velocity.length() <= 2.0 and body.linear_velocity.length() <= 1.5 else " · slow down to collect") if distance <= PICK_REACH else "", ("\n"+notice) if not notice.is_empty() else ""]

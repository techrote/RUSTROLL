extends AnimatableBody3D
## Earned in-world swing gantry. Only its own rigid collidable deck moves.
const CENTRE := Vector3(25, 0.35, -78)
const LENGTH := 10.4
const WIDTH := 6.6
const APPROACH := Vector3(25, 0.35, -87.5)
var robot: Node3D
var progression: Node
var phase := 0 # parked, rotating, aligned
var lamp: StandardMaterial3D

func _ready() -> void:
	sync_to_physics = true
	collision_layer = 1
	collision_mask = 0
	var deck := StandardMaterial3D.new()
	deck.albedo_color = Color("#758073")
	deck.metallic = 0.65
	var trim := StandardMaterial3D.new()
	trim.albedo_color = Color("#825735")
	trim.metallic = 0.65
	_box(Vector3(0,-0.23,0), Vector3(WIDTH,0.46,LENGTH), deck)
	for s in [-1.0,1.0]:
		_box(Vector3(s*(WIDTH*0.5-0.13),0.27,0),Vector3(0.26,0.54,LENGTH-1.4),trim)
		for z in [-3.8,-1.9,0.0,1.9,3.8]:
			_box(Vector3(s*(WIDTH*0.5-0.32),0.01,z),Vector3(0.18,0.02,1.1),trim,false)
	lamp = StandardMaterial3D.new()
	lamp.emission_enabled = true
	_box(Vector3(-WIDTH*0.5+0.13,0.65,0),Vector3(0.28,0.22,1.2),lamp,false)

func _box(at: Vector3, size: Vector3, mat: StandardMaterial3D, solid := true) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	var visual := MeshInstance3D.new()
	visual.mesh = mesh
	visual.material_override = mat
	visual.position = at
	add_child(visual)
	if solid:
		var shape := BoxShape3D.new()
		shape.size = size
		var col := CollisionShape3D.new()
		col.shape = shape
		col.position = at
		add_child(col)

func bind_session(owner_robot: Node3D, session: Node) -> void:
	robot = owner_robot
	progression = session

func earned() -> bool:
	if not is_instance_valid(progression):
		return false
	for count in progression.data.completed.values():
		if int(count)>0:
			return true
	return false

func interact() -> bool:
	if phase != 0 or not earned() or not is_instance_valid(robot) or not robot.is_active_player():
		return false
	# Request only from the actual lower yard approach; never carry a player
	# through the swing. No moving deck when the wheel is aboard.
	var p: Vector3 = robot.wheel.global_position
	if absf(p.x-APPROACH.x)>2.8 or p.z<-90.0 or p.z>-85.2 or absf(p.y-APPROACH.y)>1.6 or not robot.grounded or robot.core.linear_velocity.length()>0.8 or self in robot.wheel.get_colliding_bodies():
		return false
	phase = 1
	return true

func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.physical_keycode == KEY_F and event.pressed and not event.echo:
		interact()

func _physics_process(delta: float) -> void:
	if phase == 1:
		rotation.y = move_toward(rotation.y, 0.0, delta * 0.35)
		if is_equal_approx(rotation.y,0.0):
			phase = 2
	var c := Color("#d9ab53") if not earned() else Color("#a7d287")
	if phase == 1:
		c = Color("#ed7f40")
	lamp.albedo_color = c
	lamp.emission = c
	lamp.emission_energy_multiplier = 1.4

func status_text() -> String:
	if phase == 2:
		return "Crane Graveyard gantry aligned — cross slowly, then return north"
	if phase == 1:
		return "Crane Graveyard gantry swinging into place — wait"
	if earned():
		return "Crane Graveyard available — leave finish east, stop at gantry, F"
	return "Crane Graveyard locked until your first real descent is banked"

extends StaticBody3D
## Virtual sorting table with native rotational contact velocity on a disk.
## Collision never changes pose; rotating tread is the visual witness of
## the same angular field, not a scripted rider transform.
const RADIUS := 5.8
const HEIGHT := .44
const RATE := .42
var progression: Node
var tread: Node3D
var indicator: StandardMaterial3D
var powered := false
var reverse_selected := false

func _mat(color: Color, metal: float, glow := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.metallic = metal
	m.roughness = .84
	if glow > 0:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = glow
	return m

func _box(parent: Node3D, pos: Vector3, size: Vector3, mat: Material) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var visual := MeshInstance3D.new()
	visual.mesh = mesh
	visual.position = pos
	visual.material_override = mat
	parent.add_child(visual)
	return visual

func _ready() -> void:
	collision_layer = 1
	collision_mask = 0
	var grip := PhysicsMaterial.new()
	grip.friction = .95
	grip.rough = true
	physics_material_override = grip
	var collision := CollisionShape3D.new()
	var cylinder := CylinderShape3D.new()
	cylinder.radius = RADIUS
	cylinder.height = HEIGHT
	collision.shape = cylinder
	add_child(collision)
	var disk := CylinderMesh.new()
	disk.top_radius = RADIUS
	disk.bottom_radius = RADIUS
	disk.height = HEIGHT
	disk.radial_segments = 64
	var visual := MeshInstance3D.new()
	visual.mesh = disk
	visual.material_override = _mat(Color("#605f51"),.65)
	add_child(visual)
	tread = Node3D.new()
	tread.name = "RotatingTread"
	add_child(tread)
	var copper := _mat(Color("#ad7850"),.66)
	var chalk := _mat(Color("#ddd0a2"),.2)
	for i in 12:
		var arm := Node3D.new()
		arm.rotation.y = TAU * float(i)/12.0
		tread.add_child(arm)
		_box(arm,Vector3(0,HEIGHT*.5+.015,3.3),Vector3(.16,.025,4.25),copper)
		_box(arm,Vector3(.40,HEIGHT*.5+.017,4.8),Vector3(.76,.028,.14),chalk).rotation.y = .62
		_box(arm,Vector3(-.40,HEIGHT*.5+.017,4.8),Vector3(.76,.028,.14),chalk).rotation.y = -.62
	# Fixed lamp at the centre: the hub remains visually readable but flat.
	indicator = _mat(Color("#bf843e"),.2,1.0)
	_box(self,Vector3(0,HEIGHT*.5+.02,0),Vector3(.76,.035,.76),indicator)

func bind_session(session: Node) -> void:
	progression = session

## Reversal is a local control on either docking road, not a player
## velocity override. The same stock may be reclaimed at its workshop;
## doing so withdraws reverse access. Every reopened session starts forward.
func reverse_available() -> bool:
	return is_instance_valid(progression) and progression.sorting_reverse_available()

func interact_reverse() -> bool:
	if not powered or not reverse_available():
		return false
	var robot: Node3D = progression.sorting_operator()
	if not is_instance_valid(robot) or not robot.is_active_player() or not robot.grounded or robot.core.linear_velocity.length() > .8:
		return false
	if self in robot.wheel.get_colliding_bodies() or self in robot.core.get_colliding_bodies():
		return false
	var local := to_local(robot.wheel.global_position)
	var approach := absf(local.x) < 2.6 and local.z >= -7.9 and local.z <= -5.9
	var service := local.x >= 6.2 and local.x <= 9.0 and absf(local.z) < 2.7
	if absf(local.y) > 1.6 or not (approach or service):
		return false
	reverse_selected = not reverse_selected
	return true

func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.physical_keycode == KEY_N and event.pressed and not event.echo and interact_reverse():
		get_viewport().set_input_as_handled()

func _physics_process(delta: float) -> void:
	var active: bool = is_instance_valid(progression) and not progression.data.completed.is_empty()
	if not active or not reverse_available():
		reverse_selected = false
	var changed := active != powered
	powered = active
	var rate := (-RATE if reverse_selected else RATE) if powered else 0.0
	var field := Vector3.UP * rate
	if changed or constant_angular_velocity != field:
		constant_angular_velocity = field
		var color := Color("#95bbd1") if reverse_selected else (Color("#9fbf8f") if powered else Color("#bf843e"))
		indicator.albedo_color = color
		indicator.emission = color
	if powered:
		tread.rotate_y(rate * delta)

func status_text() -> String:
	if not powered:
		return "Sorting turntable parked until the first legitimate descent is banked."
	if reverse_available():
		return "Sorting table %s — N at stopped dock switches direction (roller parked)." % ("REVERSE" if reverse_selected else "FORWARD")
	return "Sorting table forward — park the workshop roller to enable reversible transfer."

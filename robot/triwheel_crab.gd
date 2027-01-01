extends Node3D
## Game-only experimental Crab. Three independent canted native wheel bodies.
## All movement forces enter via opposite motor torques across physical hinges.
signal recovered
const FOOTPRINT := 1.0
const RADIUS := 0.34
const WIDTH := 0.15
const CANT := deg_to_rad(23.0)
const WHEEL_HEIGHT := RADIUS * cos(CANT) + WIDTH * 0.5 * sin(CANT)
const MOTOR_LIMIT := 12.0
const MAX_RATE := 18.0
const MOTOR_GAIN := 2.0
const NORMAL_GRIP := 0.62
const RELIEVED_GRIP := 0.08
@export var low_scrub := false
var core: RigidBody3D
var wheels: Array[RigidBody3D] = []
var joints: Array[HingeJoint3D] = []
var radial: Array[Vector3] = []
var axes: Array[Vector3] = []
var requested := Vector3.ZERO
var brake_zero := true
var manual := false
var heading := Vector3.FORWARD
var last_torques := Vector3.ZERO
var last_rates := Vector3.ZERO

func _ready() -> void:
	_build()

func _material(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.68
	return m

func _visual(parent: Node3D, mesh: Mesh, color: Color, pose := Transform3D.IDENTITY) -> void:
	var m := MeshInstance3D.new()
	m.mesh = mesh
	m.material_override = _material(color)
	m.transform = pose
	parent.add_child(m)

func _body(parent: Node3D, body_name: String, center: Vector3, kg: float, friction: float) -> RigidBody3D:
	var b := RigidBody3D.new()
	b.name = body_name
	b.position = center
	b.mass = kg
	b.can_sleep = false
	b.collision_layer = 2
	b.collision_mask = 1
	b.contact_monitor = true
	b.max_contacts_reported = 16
	b.physics_material_override = PhysicsMaterial.new()
	b.physics_material_override.friction = friction
	b.angular_damp = 0.12
	parent.add_child(b)
	return b

func _shape(body: RigidBody3D, shape: Shape3D, basis := Basis.IDENTITY) -> void:
	var c := CollisionShape3D.new()
	c.shape = shape
	c.basis = basis
	body.add_child(c)

func _along_y(axis: Vector3) -> Basis:
	var side := axis.cross(Vector3.FORWARD).normalized()
	return Basis(side, axis, side.cross(axis).normalized())

func _build() -> void:
	core = _body(self, "CrabCore", Vector3(0, WHEEL_HEIGHT + FOOTPRINT * tan(CANT), 0), 8.0, 0.5)
	core.center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	core.center_of_mass = Vector3(0, -0.14, 0)
	var cube := BoxShape3D.new()
	cube.size = Vector3(0.65, 0.40, 0.65)
	_shape(core, cube)
	var shell := BoxMesh.new()
	shell.size = cube.size
	_visual(core, shell, Color(0.52, 0.22, 0.08))
	for i in 3:
		var angle: float = [TAU / 3.0, 2.0 * TAU / 3.0, 0.0][i]
		var r := Vector3(sin(angle), 0, cos(angle))
		var axis := (-r * cos(CANT) + Vector3.UP * sin(CANT)).normalized()
		radial.append(r)
		axes.append(axis)
		var center := r * FOOTPRINT + Vector3.UP * WHEEL_HEIGHT
		var wheel := _body(self, "Disc%d" % (i + 1), center, 1.2, NORMAL_GRIP)
		var disc := CylinderShape3D.new()
		disc.radius = RADIUS
		disc.height = WIDTH
		_shape(wheel, disc, _along_y(axis))
		var tyre := CylinderMesh.new()
		tyre.top_radius = RADIUS
		tyre.bottom_radius = RADIUS
		tyre.height = WIDTH
		tyre.radial_segments = 32
		_visual(wheel, tyre, Color(0.13, 0.15, 0.16), Transform3D(_along_y(axis), Vector3.ZERO))
		# Visible spokes reveal rotation; hub positions lie on the true axis.
		var cap := BoxMesh.new()
		cap.size = Vector3(0.47, 0.025, 0.09)
		_visual(wheel, cap, Color(0.9, 0.56, 0.22), Transform3D(_along_y(axis), axis * (WIDTH * 0.63)))
		var arm := BoxMesh.new()
		arm.size = Vector3(0.13, (center - core.position).length(), 0.16)
		_visual(core, arm, Color(0.37, 0.39, 0.34), Transform3D(_along_y((center - core.position).normalized()), (center - core.position) * 0.5))
		var joint := HingeJoint3D.new()
		joint.name = "Axle%d" % (i + 1)
		joint.position = center
		joint.basis = Basis.looking_at(-axis, Vector3.UP)
		add_child(joint)
		joint.node_a = joint.get_path_to(core)
		joint.node_b = joint.get_path_to(wheel)
		joint.exclude_nodes_from_collision = true
		joints.append(joint)
		wheels.append(wheel)

func mixer(planar: Vector3, yaw_rate: float) -> Vector3:
	var rates := Vector3.ZERO
	for i in 3:
		var tangent := axes[i].cross(Vector3.UP).normalized()
		rates[i] = (planar.dot(tangent) + FOOTPRINT * yaw_rate) / RADIUS
	return rates / maxf(1.0, maxf(absf(rates.x), maxf(absf(rates.y), absf(rates.z))) / MAX_RATE)

# Rigid canted tyres have lateral scrub: the continuous ideal mixer is
# retained for experiments, but the default gameplay drive snaps to a
# demonstrably useful six-direction radial pair instead.
func radial_pair_rates(planar: Vector3) -> Vector3:
	var chosen := Vector3.ZERO
	var best := 0.0
	for r in radial:
		var projection := planar.dot(r)
		if absf(projection) > absf(best):
			chosen = r
			best = projection
	if absf(best) < 0.0001:
		return Vector3.ZERO
	return mixer(chosen * planar.length() * signf(best), 0.0)

func set_motor_rates(rates: Vector3, brake := true) -> void:
	manual = true
	requested = rates.clamp(Vector3.ONE * -MAX_RATE, Vector3.ONE * MAX_RATE)
	brake_zero = brake

func _physics_process(_dt: float) -> void:
	if not is_instance_valid(core):
		return
	if not manual:
		var planar := Vector3(float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A)), 0, float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W))).limit_length() * 3.5
		var yaw := float(Input.is_physical_key_pressed(KEY_E)) - float(Input.is_physical_key_pressed(KEY_Q))
		requested = mixer(Vector3.ZERO, yaw * 2.0) if yaw != 0.0 else radial_pair_rates(planar)
		if Input.is_physical_key_pressed(KEY_1):
			requested = Vector3.ONE * 9.0
		if Input.is_physical_key_pressed(KEY_2):
			requested = Vector3(-9.0, 9.0, 0)
		brake_zero = not Input.is_physical_key_pressed(KEY_C)
	var basis := core.global_basis.orthonormalized()
	heading = -basis.z
	for i in 3:
		var axis := basis * axes[i]
		var wheel := wheels[i]
		# Optional game contact profile. Relieve an idle disc while the other
		# discs propel the chassis, or while the player explicitly coasts.
		# Full stop and disabling the profile restore ordinary grip.
		var relieved := low_scrub and absf(requested[i]) < 0.0001 and (requested.length_squared() > 0.0001 or not brake_zero)
		var friction := RELIEVED_GRIP if relieved else NORMAL_GRIP
		if not is_equal_approx(wheel.physics_material_override.friction, friction):
			wheel.physics_material_override.friction = friction
		var rate: float = (wheel.angular_velocity - core.angular_velocity).dot(axis)
		last_rates[i] = rate
		var torque := clampf((requested[i] - rate) * MOTOR_GAIN, -MOTOR_LIMIT, MOTOR_LIMIT)
		if absf(requested[i]) < 0.0001 and not brake_zero:
			torque = 0.0
		wheel.apply_torque(axis * torque)
		core.apply_torque(-axis * torque)
		last_torques[i] = torque

func get_motion_snapshot() -> Dictionary:
	var contacts: Array[int] = []
	for wheel in wheels:
		contacts.append(wheel.get_contact_count())
	return {"position": core.global_position, "velocity": core.linear_velocity,
		"yaw": core.global_basis.get_euler().y, "upright": core.global_basis.y.dot(Vector3.UP),
		"wheel_contacts": contacts, "rates": last_rates, "torques": last_torques,
		"requested": requested, "brake_zero": brake_zero}

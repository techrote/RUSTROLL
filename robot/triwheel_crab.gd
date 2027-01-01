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
const STANCE_WIDE := deg_to_rad(14.0)
const STANCE_NARROW := deg_to_rad(36.0)
const STANCE_GAIN := 220.0
const STANCE_DAMP := 26.0
const STANCE_I_GAIN := 100.0
const STANCE_TORQUE_LIMIT := 65.0
# Ignore side-wall/ceiling contacts when counting load-bearing game support.
const SUPPORT_MIN_UP := 0.5
const HOP_MIN_MARGIN := 0.04
const HOP_PULSE_SECONDS := 0.55
const HOP_STANCE_RATE := 18.0
const HOP_STANCE_GAIN := 500.0
const HOP_STANCE_DAMP := 8.0
const HOP_STANCE_LIMIT := 160.0
@export var low_scrub := false
@export var variable_stance := false
# Optional game assistance: hold chassis heading against traction asymmetry
# using only bounded changes to the two already-driven wheel demands.
@export var heading_assist := false
# Opt-in game handling: curved travel using the native motor pair plus spin.
# Off preserves exclusive existing radial pair / spin commands.
@export var curve_drive := false
# Fictional travel gearing: wide stance favors speed, narrow stance precision.
# This scales only the optional game drive command, never the physical motor limits.
@export var stance_gearing := false
var gear_scale := 1.0
const HEADING_P := 3.0
const HEADING_D := 0.8
const HEADING_MAX_RATE := 3.0
var drive_planar := Vector3.ZERO
var drive_yaw := 0.0
var drive_active := false
var heading_locked := false
var heading_target := 0.0
var heading_trim := 0.0
var curve_active := false
var hop_charging := false
var hop_previous_stance := 0.0
var hop_pulse_remaining := 0.0
var hop_count := 0
var support_contacts := Vector3i.ZERO
var support_side_contacts := Vector3i.ZERO
var support_points := PackedVector3Array()
var support_projection := Vector3.ZERO
var support_margin := 0.0
var support_margin_valid := false
var stance_target := (CANT - STANCE_WIDE) / (STANCE_NARROW - STANCE_WIDE)
var stance_control := stance_target
var stance_torques := Vector3.ZERO
var stance_integral := Vector3.ZERO
var legs: Array[RigidBody3D] = []
var stance_joints: Array[HingeJoint3D] = []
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
		var leg_direction := (center - core.position).normalized()
		var axle_parent: RigidBody3D = core
		if variable_stance:
			# Real game jointed arm. No collision between its internal links.
			var leg := _body(self, "StanceArm%d" % (i + 1), (center + core.position) * 0.5, 1.0, 0.5)
			leg.collision_layer = 0
			leg.collision_mask = 0
			var arm_shape := BoxShape3D.new()
			arm_shape.size = arm.size
			_shape(leg, arm_shape, _along_y(leg_direction))
			_visual(leg, arm, Color(0.37, 0.39, 0.34), Transform3D(_along_y(leg_direction), Vector3.ZERO))
			var pivot := HingeJoint3D.new()
			pivot.name = "Splay%d" % (i + 1)
			pivot.position = core.position
			pivot.basis = Basis.looking_at(-r.cross(Vector3.UP), Vector3.UP)
			add_child(pivot)
			pivot.node_a = pivot.get_path_to(core)
			pivot.node_b = pivot.get_path_to(leg)
			pivot.exclude_nodes_from_collision = true
			pivot.set_flag(HingeJoint3D.FLAG_USE_LIMIT, true)
			pivot.set_param(HingeJoint3D.PARAM_LIMIT_LOWER, -deg_to_rad(23.0))
			pivot.set_param(HingeJoint3D.PARAM_LIMIT_UPPER, deg_to_rad(23.0))
			legs.append(leg)
			stance_joints.append(pivot)
			axle_parent = leg
		else:
			_visual(core, arm, Color(0.37, 0.39, 0.34), Transform3D(_along_y(leg_direction), (center - core.position) * 0.5))
		var joint := HingeJoint3D.new()
		joint.name = "Axle%d" % (i + 1)
		joint.position = center
		joint.basis = Basis.looking_at(-axis, Vector3.UP)
		add_child(joint)
		joint.node_a = joint.get_path_to(axle_parent)
		joint.node_b = joint.get_path_to(wheel)
		joint.exclude_nodes_from_collision = true
		joints.append(joint)
		wheels.append(wheel)

func set_stance(value: float) -> void:
	if variable_stance and is_finite(value) and not hop_charging and hop_pulse_remaining <= 0.0:
		stance_target = clampf(value, 0.0, 1.0)

# A discrete, opt-in game spring-hop: a supported charge lowers the real
# articulated arms; release briefly changes their existing paired torques.
# There is no direct impulse, position write, gravity edit, or automatic repeat.
func _hop_supported() -> bool:
	if not variable_stance or wheels.size() != 3 or core.global_basis.y.dot(Vector3.UP) < 0.95 or core.linear_velocity.length() > 0.8:
		return false
	# The current physical support snapshot is stricter than contact count:
	# a wall can touch a disc without supporting a load beneath it.
	return support_margin_valid and support_margin >= HOP_MIN_MARGIN

func can_release_hop() -> bool:
	if not hop_charging or not _hop_supported() or stance_control > 0.025:
		return false
	for i in 3:
		if absf(_stance_angle(i) - STANCE_WIDE) > 0.06:
			return false
	return true

func begin_hop_charge() -> bool:
	if hop_charging or hop_pulse_remaining > 0.0 or not _hop_supported():
		return false
	hop_previous_stance = stance_target
	hop_charging = true
	stance_target = 0.0
	return true

func cancel_hop_charge() -> void:
	if hop_charging:
		hop_charging = false
		stance_target = hop_previous_stance

func release_hop_charge() -> bool:
	if not hop_charging:
		return false
	if not can_release_hop():
		cancel_hop_charge()
		return false
	hop_charging = false
	hop_pulse_remaining = HOP_PULSE_SECONDS
	stance_target = 1.0
	hop_count += 1
	return true

func hop_status() -> String:
	if not variable_stance:
		return "FIXED - unavailable"
	if hop_pulse_remaining > 0.0:
		return "RELEASING"
	if hop_charging:
		return "COMPRESSED" if can_release_hop() else "CHARGING"
	return "READY" if _hop_supported() else "NEEDS SUPPORT / STOP"

# Smallest signed horizontal edge clearance of the projected centre of mass
# inside the triangle of supporting wheel contacts. This is a static game feedback
# proxy, not a dynamic slip, pressure or tipping prediction.
func _sample_support() -> void:
	support_contacts = Vector3i.ZERO
	support_side_contacts = Vector3i.ZERO
	support_points = PackedVector3Array()
	support_margin = 0.0
	support_margin_valid = false
	var total_mass := core.mass
	var total_position := (core.global_transform * core.center_of_mass) * core.mass
	for leg in legs:
		total_mass += leg.mass
		total_position += leg.global_position * leg.mass
	for i in 3:
		var wheel := wheels[i]
		total_mass += wheel.mass
		total_position += wheel.global_position * wheel.mass
		var point := Vector3.ZERO
		var state := PhysicsServer3D.body_get_direct_state(wheel.get_rid())
		if state != null:
			for contact in state.get_contact_count():
				# Rapier reports world-space normals and contact positions.
				if state.get_contact_local_normal(contact).dot(Vector3.UP) >= SUPPORT_MIN_UP:
					point += state.get_contact_collider_position(contact)
					support_contacts[i] += 1
				else:
					support_side_contacts[i] += 1
		if support_contacts[i] > 0:
			support_points.append(point / float(support_contacts[i]))
	support_projection = total_position / total_mass
	if support_points.size() != 3:
		return
	var a := Vector2(support_points[0].x, support_points[0].z)
	var b := Vector2(support_points[1].x, support_points[1].z)
	var c := Vector2(support_points[2].x, support_points[2].z)
	var winding := (b - a).cross(c - a)
	if absf(winding) < 0.0001:
		return
	var q := Vector2(support_projection.x, support_projection.z)
	var corners := [a, b, c]
	support_margin = INF
	for i in 3:
		var edge: Vector2 = corners[(i + 1) % 3] - corners[i]
		if edge.length_squared() < 0.0001:
			support_margin = 0.0
			return
		support_margin = minf(support_margin, signf(winding) * edge.cross(q - corners[i]) / edge.length())
	support_margin_valid = is_finite(support_margin)

func _stance_angle(i: int) -> float:
	var offset := core.global_basis.inverse() * (wheels[i].global_position - core.global_position)
	return atan2(-offset.y, offset.dot(radial[i]))

func _update_stance(dt: float) -> void:
	if not variable_stance:
		return
	var pulsing := hop_pulse_remaining > 0.0
	stance_control = move_toward(stance_control, stance_target, dt * (HOP_STANCE_RATE if pulsing else 0.8))
	hop_pulse_remaining = maxf(0.0, hop_pulse_remaining - dt)
	var wanted := lerpf(STANCE_WIDE, STANCE_NARROW, stance_control)
	for i in 3:
		var axis := core.global_basis * radial[i].cross(Vector3.UP)
		var rate := (legs[i].angular_velocity - core.angular_velocity).dot(axis)
		var error := _stance_angle(i) - wanted
		stance_integral[i] = clampf(stance_integral[i] + error * dt * STANCE_I_GAIN, -42.0, 42.0)
		var gain := HOP_STANCE_GAIN if pulsing else STANCE_GAIN
		var damping := HOP_STANCE_DAMP if pulsing else STANCE_DAMP
		var limit := HOP_STANCE_LIMIT if pulsing else STANCE_TORQUE_LIMIT
		var torque := clampf(error * gain + stance_integral[i] - rate * damping, -limit, limit)
		legs[i].apply_torque(axis * torque)
		core.apply_torque(-axis * torque)
		stance_torques[i] = torque

func _core_axis(i: int) -> Vector3:
	if variable_stance:
		return core.global_basis.inverse() * legs[i].global_basis * axes[i]
	return axes[i]

func _footprint(i: int) -> float:
	if variable_stance:
		var offset := core.global_basis.inverse() * (wheels[i].global_position - core.global_position)
		return maxf(0.05, offset.dot(radial[i]))
	return FOOTPRINT

func mixer(planar: Vector3, yaw_rate: float) -> Vector3:
	var rates := Vector3.ZERO
	for i in 3:
		var tangent := _core_axis(i).cross(Vector3.UP).normalized()
		rates[i] = (planar.dot(tangent) + _footprint(i) * yaw_rate) / RADIUS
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

func set_drive_command(planar: Vector3, yaw: float, brake := true) -> void:
	manual = true
	drive_active = true
	drive_planar = planar if planar.is_finite() else Vector3.ZERO
	drive_yaw = yaw if is_finite(yaw) else 0.0
	brake_zero = brake

func _drive_rates(planar: Vector3, yaw: float) -> Vector3:
	gear_scale = 1.0
	if stance_gearing and variable_stance and planar.length_squared() >= 0.0001 and (is_zero_approx(yaw) or curve_drive):
		# Follow the actual moving body pose, rather than snapping to the selected preset.
		var mean := (_stance_angle(0) + _stance_angle(1) + _stance_angle(2)) / 3.0
		var fraction := clampf((mean - STANCE_WIDE) / (STANCE_NARROW - STANCE_WIDE),0.0,1.0)
		gear_scale = lerpf(1.35,0.45,smoothstep(0.0,1.0,fraction))
		planar *= gear_scale
	heading_trim = 0.0
	curve_active = false
	if not is_zero_approx(yaw):
		heading_locked = false
		if curve_drive and variable_stance and planar.length_squared() >= 0.0001:
			# Retain the six-direction radial pair rather than inventing a new
			# continuous steering model. Combine rotation in motor-rate space,
			# then scale the complete demand uniformly to the motor limit.
			var combined := radial_pair_rates(planar) + mixer(Vector3.ZERO, yaw)
			curve_active = true
			return combined / maxf(1.0, maxf(absf(combined.x), maxf(absf(combined.y), absf(combined.z))) / MAX_RATE)
		return mixer(Vector3.ZERO, yaw)
	var base := radial_pair_rates(planar)
	if not heading_assist or not variable_stance or base.length_squared() < 0.0001:
		heading_locked = false
		return base
	var current_yaw := core.global_basis.get_euler().y
	if not heading_locked:
		heading_target = current_yaw
		heading_locked = true
	var err := wrapf(heading_target - current_yaw, -PI, PI)
	heading_trim = clampf(err * HEADING_P - core.angular_velocity.y * HEADING_D, -HEADING_MAX_RATE, HEADING_MAX_RATE)
	var trim := mixer(Vector3.ZERO, heading_trim)
	for i in 3:
		# Preserve idle-disc coast/low-scrub behavior; keep active wheels active.
		if absf(base[i]) > 0.0001:
			base[i] += clampf(trim[i], -absf(base[i]) * 0.65, absf(base[i]) * 0.65)
	return base / maxf(1.0, maxf(absf(base.x), maxf(absf(base.y), absf(base.z))) / MAX_RATE)

func set_motor_rates(rates: Vector3, brake := true) -> void:
	gear_scale = 1.0
	manual = true
	drive_active = false
	heading_locked = false
	heading_trim = 0.0
	curve_active = false
	requested = rates.clamp(Vector3.ONE * -MAX_RATE, Vector3.ONE * MAX_RATE)
	brake_zero = brake

func _physics_process(dt: float) -> void:
	if not is_instance_valid(core):
		return
	_sample_support()
	if not manual:
		var planar := Vector3(float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A)), 0, float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W))).limit_length() * 3.5
		var yaw := float(Input.is_physical_key_pressed(KEY_E)) - float(Input.is_physical_key_pressed(KEY_Q))
		requested = _drive_rates(planar, yaw * 2.0)
		if Input.is_physical_key_pressed(KEY_1):
			gear_scale = 1.0
			heading_locked = false
			heading_trim = 0.0
			curve_active = false
			requested = Vector3.ONE * 9.0
		if Input.is_physical_key_pressed(KEY_2):
			gear_scale = 1.0
			heading_locked = false
			heading_trim = 0.0
			curve_active = false
			requested = Vector3(-9.0, 9.0, 0)
		brake_zero = not Input.is_physical_key_pressed(KEY_C)
		if variable_stance:
			set_stance(stance_target + dt * 0.6 * (float(Input.is_physical_key_pressed(KEY_X)) - float(Input.is_physical_key_pressed(KEY_Z))))
	elif drive_active:
		requested = _drive_rates(drive_planar, drive_yaw)
	_update_stance(dt)
	var basis := core.global_basis.orthonormalized()
	heading = -basis.z
	for i in 3:
		var axle_parent := legs[i] if variable_stance else core
		var axis := axle_parent.global_basis.orthonormalized() * axes[i]
		var wheel := wheels[i]
		# Optional game contact profile. Relieve an idle disc while the other
		# discs propel the chassis, or while the player explicitly coasts.
		# Full stop and disabling the profile restore ordinary grip.
		var relieved := low_scrub and absf(requested[i]) < 0.0001 and (requested.length_squared() > 0.0001 or not brake_zero)
		var friction := RELIEVED_GRIP if relieved else NORMAL_GRIP
		if not is_equal_approx(wheel.physics_material_override.friction, friction):
			wheel.physics_material_override.friction = friction
		var rate: float = (wheel.angular_velocity - axle_parent.angular_velocity).dot(axis)
		last_rates[i] = rate
		var torque := clampf((requested[i] - rate) * MOTOR_GAIN, -MOTOR_LIMIT, MOTOR_LIMIT)
		if absf(requested[i]) < 0.0001 and not brake_zero:
			torque = 0.0
		wheel.apply_torque(axis * torque)
		axle_parent.apply_torque(-axis * torque)
		last_torques[i] = torque

func get_motion_snapshot() -> Dictionary:
	var contacts: Array[int] = []
	for wheel in wheels:
		contacts.append(wheel.get_contact_count())
	var actual_stance := Vector3.ZERO
	var footprint := Vector3.ONE * FOOTPRINT
	for i in 3:
		actual_stance[i] = _stance_angle(i) if variable_stance else CANT
		footprint[i] = _footprint(i)
	return {"hop_status": hop_status(), "hop_count": hop_count, "hop_pulse_remaining": hop_pulse_remaining, "stance_target": stance_target, "stance_control": stance_control, "stance_angles": actual_stance, "footprint": footprint, "stance_torques": stance_torques,
		"position": core.global_position, "velocity": core.linear_velocity,
		"gear_scale": gear_scale, "curve_active": curve_active, "heading_locked": heading_locked, "heading_target": heading_target, "heading_trim": heading_trim, "yaw": core.global_basis.get_euler().y, "upright": core.global_basis.y.dot(Vector3.UP),
		"support_contacts": support_contacts, "side_contacts": support_side_contacts,
		"support_points": support_points, "support_projection": support_projection,
		"support_margin": support_margin, "support_margin_valid": support_margin_valid,
		"wheel_contacts": contacts, "rates": last_rates, "torques": last_torques,
		"requested": requested, "brake_zero": brake_zero}

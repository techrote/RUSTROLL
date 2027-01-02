extends Node3D
## A two-body articulated wheel + chassis test platform. This node is the
## assembly owner; only the actual chassis is a player core / route marker.
## Hinge, drive torque and wheel contact are native physics; no pose driving.
signal recovery_started
signal recovered
signal part_detached(part_id: String, pose: Transform3D, impulse: Vector3)
signal part_fitted(part_id: String, mount_id: String, condition: float)
signal motion_sample(snapshot: Dictionary)

const CoreScript = preload("res://robot/player_core.gd")
const ChargeFeedback = preload("res://robot/roll_charge_feedback.gd")
const RADIUS := 0.72
const MAX_WHEEL_RATE := 17.0
# Optional held precision drive for the fictional one-wheel game. Reuse
# the same native torque pair and normal tyre, at a slower target rate.
const PRECISION_WHEEL_RATE := 4.6
# Optional high-drive arcade setting: stronger bounded motor, longer rate;
# overrun coasts rather than regeneratively dragging.
const OVERDRIVE_WHEEL_RATE := 26.0
const OVERDRIVE_TORQUE := 58.0
const MAX_DRIVE_TORQUE := 40.0
const MAX_STEER_TORQUE := 110.0
# Opt-in low-speed service-yard pivot. Same chassis yaw actuator and axle
# reaction; contact gate and torque caps keep it out of travel and flight.
const PIVOT_MAX_SPEED := 1.2
const PIVOT_HEADING_RATE := 3.6
const PIVOT_YAW_TORQUE := 150.0
const MAX_BALANCE_TORQUE := 190.0
# Target launch speed scales with charge and total fitted assembly mass.
# A finite impulse cap prevents a heavy future mount magnifying energy.
const MAX_HOP_IMPULSE := 145.0
const HOP_FULL_SPEED := 3.65
const HOP_SHORT_SPEED := 0.82
const HOP_NORMAL_BLEND := 0.35
# Held charge may bridge a tiny native seam, not a flight or delayed jump.
const HOP_CONTACT_GRACE := 0.15
# Midair only pitch trim via axle reaction: bounded torque exchange, not
# pose correction; normal pitch balancing resumes on release or contact.
const AIR_PITCH_LIMIT := 0.36
const AIR_PITCH_TORQUE := 65.0
# Separate slow physical recovery for a fallen chassis; R remains the
# explicit reset. This is bounded stylized actuator torque, not teleport.
const RIGHTING_TORQUE_LIMIT := 420.0
const RIGHTING_ENTRY_UP := 0.70
const RIGHTING_MAX_SPEED := 1.65
const ROLL_GRIP := 0.78
const SLIDE_GRIP := 0.085
const SLIDE_ENTRY_SPEED := 1.6
const SLIDE_EXIT_SPEED := 0.9
# Native rail contact assist. The tyre remains the contact surface in this
# mode; the optional rear shoe is independently deployed with V.
const GRIND_GRIP := 0.035
const GRIND_ENTRY_ALIGNMENT := 0.85
const GRIND_EXIT_ALIGNMENT := 0.68
const GRIND_GUIDE_LIMIT := 65.0
const GRIND_EXIT_LEAN := 0.70
const GRIND_EXIT_FORCE := 62.0
var core: RigidBody3D
var wheel: RigidBody3D
var axle: HingeJoint3D
var head: Node3D
var eye: MeshInstance3D
var charge_feedback: Node3D
var heading := Vector3.FORWARD
var grounded := false
var charge := 0.0
var hop_was_held := false
var hop_contact_age := 0.0
var hop_support := false
var brake := false
var sliding := false
var _regrip_active := false
var _regrip_friction := ROLL_GRIP
var slide_coast_active := false
var grinding := false
var grind_surface := ""
var grind_guide_force := 0.0
var grind_exit_force := 0.0
var command_slide := false
var command_overdrive := false
var overdrive_active := false
var precision_active := false
var command_pivot := false
var pivot_active := false
var last_yaw_torque := 0.0
var tyre_material: PhysicsMaterial
var tilt := 0.0
var assistance := 1.0
var recover_pending := false
var spawn_pose := Transform3D(Basis.IDENTITY, Vector3(0, 1.25, 0))
var manual_input := false
var command_throttle := 0.0
var command_steer := 0.0
var command_lean := 0.0
var command_hop := false
var command_brake := false
var previous_tick := -1
var last_drive_torque := 0.0
var last_hop_impulse := 0.0
var last_hop_direction := Vector3.ZERO
var hop_surface := ""
var spring_mesh: Array[MeshInstance3D] = []
var hops := 0
var recoveries := 0
# Low rear shoe remains a real compound collider while deployed. Keep the
# serialized mount socket separate from its temporary deployment position.
const SKID_DEPLOY_OFFSET := Vector3(0, -0.55, 0.86)
const SKID_SWEEP_STEPS := 16
var command_skid := false
var command_air_pitch := 0.0
var last_air_pitch_torque := 0.0
var command_righting := false
var righting_active := false
var righting_armed := false
var righting_contact_read := false
var last_righting_torque := Vector3.ZERO
var skid_deployed := false
var skid_blocked := false
var skid_shape: CollisionShape3D
var mounted_skid: RigidBody3D
var mounted_nodes: Array[Node3D] = []
var mounted_local: Array[Transform3D] = []
const SalvageStore = preload("res://save/salvage_store.gd")

func _ready() -> void:
	preload("res://core/input_defaults.gd").install()
	spawn_pose = global_transform
	_build()

func _mat(color: Color, metallic: float = 0.0, emission: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.metallic = metallic
	m.roughness = 0.8
	if emission > 0:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = emission
	return m

func _mesh(parent: Node3D, mesh: Mesh, pos: Vector3, mat: Material) -> MeshInstance3D:
	var inst := MeshInstance3D.new()
	inst.mesh = mesh
	inst.material_override = mat
	inst.position = pos
	parent.add_child(inst)
	return inst

func _box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var shape := BoxMesh.new()
	shape.size = size
	return _mesh(parent, shape, pos, mat)

func _cylinder(parent: Node3D, r: float, h: float, pos: Vector3, mat: Material) -> MeshInstance3D:
	var shape := CylinderMesh.new()
	shape.top_radius = r
	shape.bottom_radius = r
	shape.height = h
	shape.radial_segments = 32
	return _mesh(parent, shape, pos, mat)

func _build() -> void:
	var iron := _mat(Color(0.27, 0.31, 0.32), 0.7)
	var oxide := _mat(Color(0.57, 0.22, 0.08), 0.4)
	var rubber := _mat(Color(0.075, 0.085, 0.08), 0.1)
	var copper := _mat(Color(0.68, 0.46, 0.21), 0.65)
	core = RigidBody3D.new()
	core.name = "Core"
	core.set_script(CoreScript)
	core.mass = 10.0
	core.center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	core.center_of_mass = Vector3(0, 0.21, 0)
	core.angular_damp = 0.75
	core.linear_damp = 0.03
	core.collision_layer = 2
	core.collision_mask = 1
	core.can_sleep = false
	core.contact_monitor = true
	core.max_contacts_reported = 16
	add_child(core)
	core.add_to_group("rustroll_player_core")
	var core_shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.84, 0.72, 0.67)
	core_shape.shape = box
	core_shape.position = Vector3(0, 0.91, 0)
	core.add_child(core_shape)
	var shell := _box(core, Vector3(0.84, 0.56, 0.66), Vector3(0, 0.91, 0), oxide)
	shell.rotation.z = 0.035
	_box(core, Vector3(0.94, 0.13, 0.72), Vector3(0, 0.64, 0), iron)
	_box(core, Vector3(0.63, 0.12, 0.48), Vector3(0, 1.22, 0), iron)
	charge_feedback = ChargeFeedback.new()
	charge_feedback.name = "ChargeFeedback"
	core.add_child(charge_feedback)
	# Twin offset articulated-looking linkage; these are decorative, not
	# separate simulated spring links. The axle below is the true joint.
	for side in [-1.0, 1.0]:
		_box(core, Vector3(0.11, 0.82, 0.22), Vector3(side * 0.32, 0.34, 0), iron)
		var barrel := _cylinder(core, 0.095, 0.46, Vector3(side * 0.32, 0.46, 0), copper)
		barrel.rotation.x = 0.15
		spring_mesh.append(barrel)
		_box(core, Vector3(0.20, 0.13, 0.26), Vector3(side * 0.32, 0.02, 0), oxide)
	head = Node3D.new()
	head.position = Vector3(0, 1.29, -0.08)
	core.add_child(head)
	_box(head, Vector3(0.15, 0.36, 0.18), Vector3(0, 0.14, 0), copper)
	var hood := _cylinder(head, 0.30, 0.36, Vector3(0, 0.44, -0.06), iron)
	hood.rotation.x = PI / 2
	eye = _cylinder(head, 0.24, 0.04, Vector3(0, 0.44, -0.26), _mat(Color(0.9, 0.76, 0.32), 0.1, 1.8))
	eye.rotation.x = PI / 2
	_box(head, Vector3(0.24, 0.12, 0.08), Vector3(0, 0.65, -0.24), oxide)

	wheel = RigidBody3D.new()
	wheel.name = "Wheel"
	wheel.mass = 24.0
	wheel.angular_damp = 0.06
	wheel.linear_damp = 0.03
	wheel.can_sleep = false
	wheel.continuous_cd = true
	wheel.contact_monitor = true
	wheel.max_contacts_reported = 8
	wheel.collision_layer = 4
	wheel.collision_mask = 1
	tyre_material = PhysicsMaterial.new()
	tyre_material.friction = ROLL_GRIP
	tyre_material.bounce = 0.01
	wheel.physics_material_override = tyre_material
	add_child(wheel)
	var tyre_shape := CylinderShape3D.new()
	tyre_shape.radius = RADIUS
	tyre_shape.height = 0.47
	var tyre_collision := CollisionShape3D.new()
	tyre_collision.shape = tyre_shape
	tyre_collision.rotation.z = PI / 2
	wheel.add_child(tyre_collision)
	var tyre := _cylinder(wheel, RADIUS, 0.47, Vector3.ZERO, rubber)
	tyre.rotation.z = PI / 2
	var rim := _cylinder(wheel, 0.52, 0.51, Vector3.ZERO, iron)
	rim.rotation.z = PI / 2
	var hub := _cylinder(wheel, 0.16, 0.55, Vector3.ZERO, copper)
	hub.rotation.z = PI / 2
	for i in range(12):
		var angle := float(i) * TAU / 12.0
		var rib := _box(wheel, Vector3(0.49, 0.07, 0.14),
			Vector3(0, sin(angle) * 0.68, cos(angle) * 0.68), iron if i % 3 == 0 else rubber)
		rib.rotation.x = -angle
	axle = HingeJoint3D.new()
	axle.name = "Axle"
	axle.rotation.y = PI / 2
	add_child(axle)
	axle.node_a = axle.get_path_to(core)
	axle.node_b = axle.get_path_to(wheel)
	axle.exclude_nodes_from_collision = true
	# Leave built-in motor disabled; torque pair is the bounded motor model.
	axle.set_flag(HingeJoint3D.FLAG_ENABLE_MOTOR, false)
	heading = -global_basis.z

## Native test/play adapter; not a world position or score override.
func set_drive_input(throttle: float, steer: float, lean: float, hop: bool, braking: bool) -> void:
	manual_input = true
	command_throttle = clampf(throttle, -1, 1)
	command_steer = clampf(steer, -1, 1)
	command_lean = clampf(lean, -1, 1)
	command_hop = hop
	command_brake = braking

## Separate optional adapter; existing five-argument drive callers remain valid.
## Sliding is a native tyre contact mode, not a position/velocity correction.
func set_slide_input(held: bool) -> void:
	command_slide = held

func set_overdrive_input(held: bool) -> void:
	command_overdrive = held

func set_pivot_input(held: bool) -> void:
	command_pivot = held

func set_skid_input(held: bool) -> void:
	command_skid = held

func set_air_pitch_input(value: float) -> void:
	command_air_pitch = clampf(value, -1.0, 1.0)

func set_righting_input(held: bool) -> void:
	command_righting = held

func _position_skid(offset: Vector3) -> void:
	var mount := Transform3D(Basis.IDENTITY, offset)
	for i in mounted_nodes.size():
		mounted_nodes[i].transform = mount * mounted_local[i]

func _update_skid(wanted: bool) -> void:
	skid_blocked = false
	if not is_instance_valid(skid_shape) or wanted == skid_deployed:
		return
	# Sweep the same native shape through the translation, no clipping into
	# floors or machinery. Retraction waits if physically obstructed too.
	var mount_from := SKID_DEPLOY_OFFSET if skid_deployed else SalvageStore.SKID_MOUNT_OFFSET
	var mount_to := SKID_DEPLOY_OFFSET if wanted else SalvageStore.SKID_MOUNT_OFFSET
	var idx := mounted_nodes.find(skid_shape)
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = skid_shape.shape
	query.collision_mask = core.collision_mask
	query.exclude = [core.get_rid(), wheel.get_rid(), mounted_skid.get_rid()]
	for i in range(1, SKID_SWEEP_STEPS + 1):
		query.transform = core.global_transform * Transform3D(Basis.IDENTITY, mount_from.lerp(mount_to, float(i) / SKID_SWEEP_STEPS)) * mounted_local[idx]
		if not get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty():
			skid_blocked = true
			return
	_position_skid(mount_to)
	skid_deployed = wanted

func _set_sliding(value: bool, keep_regrip: bool = false) -> void:
	if not keep_regrip:
		_regrip_active = false
		_regrip_friction = ROLL_GRIP
	slide_coast_active = false
	sliding = value
	if not sliding:
		_clear_grind()
	_update_grip()

func _update_grip() -> void:
	if is_instance_valid(tyre_material):
		var friction := GRIND_GRIP if grinding else (SLIDE_GRIP if sliding else (_regrip_friction if _regrip_active else ROLL_GRIP))
		if not is_equal_approx(tyre_material.friction, friction):
			tyre_material.friction = friction

func _clear_grind() -> void:
	grinding = false
	grind_surface = ""
	grind_guide_force = 0.0
	grind_exit_force = 0.0

func _update_grind(ground_hit: Dictionary, lean_command: float) -> void:
	# Both a downward top-face ray AND an actual native wheel contact on
	# the very same rail are required. Nearby rails and side scrapes do not
	# count. Alignment uses measured velocity, not the requested heading.
	var was_grinding := grinding
	var old_surface := grind_surface
	_clear_grind()
	if not sliding or ground_hit.is_empty():
		_update_grip()
		return
	var surface := ground_hit.collider as Node3D
	if not is_instance_valid(surface) or not surface.is_in_group("rustroll_grind_surface") or not surface in wheel.get_colliding_bodies():
		_update_grip()
		return
	var surface_id := str(surface.get_meta("surface_id", ""))
	var along := surface.global_basis.z.normalized()
	var across := surface.global_basis.x.normalized()
	var up := surface.global_basis.y.normalized()
	var normal: Vector3 = ground_hit.normal
	var v := wheel.linear_velocity
	var tangent_velocity := v - up * v.dot(up)
	var continuation := was_grinding and old_surface == surface_id
	var threshold := GRIND_EXIT_ALIGNMENT if continuation else GRIND_ENTRY_ALIGNMENT
	if surface_id.is_empty() or normal.dot(up) < 0.92 or tangent_velocity.length() < 0.9 or absf(tangent_velocity.normalized().dot(along)) < threshold:
		_update_grip()
		return
	grinding = true
	grind_surface = surface_id
	# A capped centering/damping force only while already touching. It has
	# no along-rail or upward component; it cannot carry over a gap.
	var offset := (wheel.global_position - surface.global_position).dot(across)
	var scalar := clampf(-offset * 125.0 - v.dot(across) * 26.0, -GRIND_GUIDE_LIMIT, GRIND_GUIDE_LIMIT) * assistance
	# Deliberate full lean while holding grind overrides auto-centering.
	# Its lateral actuator is bounded and only available on a real rail.
	# In particular reverse riding follows the actual rider's right vector,
	# not the rail authoring orientation. Low lean keeps ordinary guidance.
	var exit_weight := clampf((absf(lean_command) - GRIND_EXIT_LEAN) / (1.0 - GRIND_EXIT_LEAN), 0.0, 1.0)
	var rider_right := core.global_basis.x.normalized().dot(across)
	grind_exit_force = signf(lean_command) * rider_right * exit_weight * GRIND_EXIT_FORCE
	grind_guide_force = scalar * (1.0 - exit_weight)
	wheel.apply_central_force(across * (grind_guide_force + grind_exit_force))
	_update_grip()

func release_drive_input() -> void:
	manual_input = false
	command_throttle = 0.0
	command_steer = 0.0
	command_lean = 0.0
	command_hop = false
	charge = 0.0
	hop_was_held = false
	hop_contact_age = 0.0
	command_brake = false
	command_slide = false
	command_overdrive = false
	overdrive_active = false
	precision_active = false
	command_pivot = false
	pivot_active = false
	last_yaw_torque = 0.0
	command_skid = false
	command_air_pitch = 0.0
	command_righting = false
	righting_active = false
	righting_armed = false
	righting_contact_read = false
	last_righting_torque = Vector3.ZERO

func set_assist_profile(value: float) -> void:
	assistance = clampf(value, 0.0, 1.0)

func is_active_player() -> bool:
	return not recover_pending and is_instance_valid(core)

## Call only for a legitimate spawn / explicit recovery, never during a run.
## Receivers can veto banking when recovery_started fires.
func spawn_at(pose: Transform3D) -> void:
	if recover_pending:
		return
	recover_pending = true
	# Dark during a pending recovery; this is presentation only.
	if is_instance_valid(charge_feedback): charge_feedback.set_charge(0.0)
	_set_sliding(false)
	command_slide = false
	command_overdrive = false
	overdrive_active = false
	precision_active = false
	command_pivot = false
	pivot_active = false
	last_yaw_torque = 0.0
	command_skid = false
	command_air_pitch = 0.0
	last_air_pitch_torque = 0.0
	command_righting = false
	righting_active = false
	righting_armed = false
	righting_contact_read = false
	last_righting_torque = Vector3.ZERO
	if is_instance_valid(skid_shape):
		_position_skid(SalvageStore.SKID_MOUNT_OFFSET)
		skid_deployed = false
		skid_blocked = false
	recovery_started.emit()
	call_deferred("_finish_recovery", pose)

func _finish_recovery(pose: Transform3D) -> void:
	core.global_transform = pose
	wheel.global_transform = pose
	core.linear_velocity = Vector3.ZERO
	core.angular_velocity = Vector3.ZERO
	wheel.linear_velocity = Vector3.ZERO
	wheel.angular_velocity = Vector3.ZERO
	heading = -pose.basis.z
	charge = 0.0
	hop_was_held = false
	hop_contact_age = 0.0
	hop_support = false
	last_hop_impulse = 0.0
	last_hop_direction = Vector3.ZERO
	hop_surface = ""
	recover_pending = false
	recoveries += 1
	recovered.emit()

func _physics_process(delta: float) -> void:
	if recover_pending or not is_instance_valid(core):
		return
	previous_tick = Engine.get_physics_frames()
	var ground_probe := PhysicsRayQueryParameters3D.create(wheel.global_position,
		wheel.global_position + Vector3.DOWN * (RADIUS + 0.12), 1)
	var ground_hit := get_world_3d().direct_space_state.intersect_ray(ground_probe)
	grounded = wheel.get_contact_count() > 0 and wheel.linear_velocity.y < 1.4 and not ground_hit.is_empty() and (ground_hit.normal as Vector3).y > 0.30
	var throttle := command_throttle if manual_input else Input.get_action_strength("roll_forward") - Input.get_action_strength("roll_back")
	var steer := command_steer if manual_input else Input.get_action_strength("roll_right") - Input.get_action_strength("roll_left")
	var lean := command_lean if manual_input else Input.get_action_strength("lean_right") - Input.get_action_strength("lean_left")
	var hop := command_hop if manual_input else Input.is_action_pressed("hop")
	brake = command_brake if manual_input else Input.is_action_pressed("brake")
	if not manual_input and Input.is_action_just_pressed("recover"):
		spawn_at(spawn_pose)
		return
	if wheel.global_position.y < -12.0:
		spawn_at(spawn_pose)
		return
	_update_skid(command_skid if manual_input else Input.is_action_pressed("deploy_skid"))
	var planar_speed := Vector2(core.linear_velocity.x, core.linear_velocity.z).length()
	# The hysteresis prevents contact/grip oscillation at the engagement edge.
	# Brake wins; a held key cannot keep reduced friction through air or a bail.
	var slide_held := command_slide if manual_input else Input.is_action_pressed("slide")
	var slide_speed := SLIDE_EXIT_SPEED if sliding else SLIDE_ENTRY_SPEED
	var support: bool = grounded and ground_hit.collider in wheel.get_colliding_bodies()
	var next_slide := slide_held and grounded and not brake and planar_speed >= slide_speed
	# Fictional one-wheel game: a fast sideways release should regain
	# grip gradually rather than instantaneously catching the chassis.
	# Straight/slow release and actual support loss remain immediate.
	var side_speed := absf(Vector3(core.linear_velocity.x, 0, core.linear_velocity.z).dot(core.global_basis.x.normalized()))
	if next_slide or not support:
		_regrip_active = false
		_regrip_friction = ROLL_GRIP
	elif sliding and planar_speed > 3.5 and side_speed > 2.5:
		_regrip_active = true
		_regrip_friction = tyre_material.friction
	if _regrip_active:
		var relax := 1.0 - clampf(side_speed / 4.0, 0.0, 1.0)
		_regrip_friction = move_toward(_regrip_friction, ROLL_GRIP, delta * lerpf(0.16, 0.95, relax))
		if is_equal_approx(_regrip_friction, ROLL_GRIP):
			_regrip_active = false
	_set_sliding(next_slide, true)
	_update_grind(ground_hit, lean)
	hop_support = support
	var pivot_held := command_pivot if manual_input else Input.is_action_pressed("service_pivot")
	var righting_held := command_righting if manual_input else Input.is_action_pressed("self_right")
	# A deliberate slow turn on the supporting tyre, not a racing yaw boost,
	# an airborne spin, a slide or a recovery override.
	pivot_active = pivot_held and support and not brake and not sliding and not slide_held and not hop and not hop_was_held and not righting_held and absf(throttle) < 0.05 and absf(steer) > 0.05 and planar_speed <= PIVOT_MAX_SPEED and core.global_basis.y.dot(Vector3.UP) > 0.85
	var heading_rate := PIVOT_HEADING_RATE if pivot_active else lerpf(1.9, 0.68, clampf(planar_speed / 10.0, 0, 1))
	heading = heading.rotated(Vector3.UP, -steer * delta * heading_rate)
	heading.y = 0.0
	heading = heading.normalized()
	var axis := core.global_basis.x.normalized()
	var actual_forward := -core.global_basis.z
	actual_forward.y = 0.0
	actual_forward = actual_forward.normalized()
	# Positive W drives toward -Z. Wheel torque is opposed on the chassis.
	var relative_rate := (wheel.angular_velocity - core.angular_velocity).dot(axis)
	# High ratio requires the actual supporting tyre, deliberate forward drive
	# and held H. Brake, slide, reverse and flight retain their normal modes.
	var overdrive_held := command_overdrive if manual_input else Input.is_action_pressed("overdrive")
	# Hold T for deliberate slower contact travel (including reverse). No
	# synthetic speed clamp; tyre slip/grade still determine real movement.
	# Brake, pivot, slide, hop or loss of support disable this optional mode.
	precision_active = not manual_input and Input.is_action_pressed("precision_drive") and absf(throttle) > 0.05 and support and not brake and not sliding and not slide_held and not pivot_active and not hop and not hop_was_held
	overdrive_active = overdrive_held and throttle > 0.05 and not brake and not sliding and support and not precision_active
	var rate_limit := PRECISION_WHEEL_RATE if precision_active else (OVERDRIVE_WHEEL_RATE if overdrive_active else MAX_WHEEL_RATE)
	var target_rate := -throttle * rate_limit
	if brake or pivot_active:
		target_rate = 0.0
	var motor := 0.0
	if brake or pivot_active or absf(throttle) > 0.01:
		var torque_cap := OVERDRIVE_TORQUE if overdrive_active else MAX_DRIVE_TORQUE
		motor = clampf((target_rate - relative_rate) * 6.0, -torque_cap, torque_cap)
	# No regenerative braking against a downhill overrun while this mode is
	# held. The ordinary brake remains authoritative; only the axle torque pair acts.
	if overdrive_active:
		motor = minf(motor, 0.0)
	# A held slide is a coast-through transition, not an automatic speed
	# governor. Keep forward/reverse drive available below target, but do
	# not apply motor torque against an already faster matching spin.
	# Deliberate brake retains its full opposed torque.
	if sliding and support and not brake and absf(throttle) > 0.01:
		slide_coast_active = motor * throttle > 0.0
		motor = minf(motor, 0.0) if throttle > 0.0 else maxf(motor, 0.0)

	last_drive_torque = motor
	wheel.apply_torque(axis * motor)
	core.apply_torque(-axis * motor)
	# Bounded tilt/yaw assistance acts on the chassis only; the hinge transfers
	# lateral constraint to the real wheel. No velocities/positions are assigned.
	tilt = clampf(lean * 0.21 + steer * planar_speed * 0.022, -0.34, 0.34)
	var target_up := Vector3.UP.rotated(heading, tilt).rotated(axis, -throttle * 0.045)
	var tilt_error := core.global_basis.y.cross(target_up)
	var tilt_rate := core.angular_velocity - Vector3.UP * core.angular_velocity.y
	var balance_torque := (tilt_error * 150.0 - tilt_rate * 16.0) * assistance
	last_air_pitch_torque = 0.0
	var pitch_command := command_air_pitch if manual_input else Input.get_action_strength("air_pitch_up") - Input.get_action_strength("air_pitch_down")
	# Require complete native wheel/core separation: a wheel against a wall
	# or a deployed shoe touching a rail must not receive an airborne assist.
	if absf(pitch_command) > 0.01 and not grounded and wheel.get_contact_count() == 0 and core.get_contact_count() == 0:
		var desired_up := target_up.rotated(axis, pitch_command * AIR_PITCH_LIMIT)
		var pitch_error := core.global_basis.y.cross(desired_up).dot(axis)
		last_air_pitch_torque = clampf(pitch_error * 210.0 - core.angular_velocity.dot(axis) * 14.0, -AIR_PITCH_TORQUE, AIR_PITCH_TORQUE)
		balance_torque -= axis * balance_torque.dot(axis)
		core.apply_torque(axis * last_air_pitch_torque)
		wheel.apply_torque(-axis * last_air_pitch_torque)
	last_righting_torque = Vector3.ZERO
	var upright := core.global_basis.y.dot(Vector3.UP)
	righting_contact_read = wheel.get_contact_count() > 0 or core.get_contact_count() > 0
	var eligible := righting_contact_read and planar_speed < RIGHTING_MAX_SPEED and absf(core.linear_velocity.y) < 1.0 and absf(throttle) < 0.15
	if not righting_held:
		righting_armed = false
	elif eligible and upright < RIGHTING_ENTRY_UP:
		righting_armed = true
	# Retain the explicit held recovery intent over brief missing contacts;
	# torque itself remains strictly gated on this tick's native sample.
	righting_active = righting_held and righting_armed and eligible
	if righting_active:
		# Drive the actual assembly through contact. Only the near-inverted
		# singularity needs a small horizontal escape axis; no linear impulse.
		var error := core.global_basis.y.cross(Vector3.UP)
		if upright < -0.8 and error.length() < 0.1:
			error = Vector3(core.global_basis.x.x,0,core.global_basis.x.z).normalized()
		last_righting_torque = (error * 520.0 - tilt_rate * 45.0).limit_length(RIGHTING_TORQUE_LIMIT)
		# Avoid doubling the normal attitude actuator while actively recovering.
		balance_torque = Vector3.ZERO
		core.apply_torque(last_righting_torque)
	core.apply_torque(balance_torque.limit_length(MAX_BALANCE_TORQUE))
	var yaw_error := actual_forward.cross(heading).y
	var yaw_cap := PIVOT_YAW_TORQUE if pivot_active else MAX_STEER_TORQUE
	var yaw_gain := 230.0 if pivot_active else 145.0
	var yaw_damping := 20.0 if pivot_active else 24.0
	var yaw_motor := clampf(yaw_error * yaw_gain - core.angular_velocity.y * yaw_damping, -yaw_cap, yaw_cap)
	last_yaw_torque = yaw_motor * (0.2 if not grounded else 1.0)
	core.apply_torque(Vector3.UP * last_yaw_torque)
	# Charge only against actual supporting wheel contact. A continuously
	# held pre-earned charge can survive a tiny seam without accruing in
	# air. A long loss or release off support cancels; no aerial launch.
	if support:
		hop_contact_age = 0.0
		if hop:
			charge = minf(1.0, charge + delta * 1.5)
	else:
		hop_contact_age += delta
		if not hop or not hop_was_held or hop_contact_age > HOP_CONTACT_GRACE:
			charge = 0.0
	if hop_was_held and not hop:
		if support and charge > 0.02:
			var total_mass := core.mass + wheel.mass
			# Blend measured support normal with vertical to make uphill and
			# downhill rebound readable without steering/teleporting velocity.
			last_hop_direction = Vector3.UP.lerp(ground_hit.normal, HOP_NORMAL_BLEND).normalized()
			var speed_delta := lerpf(HOP_SHORT_SPEED,HOP_FULL_SPEED,charge)
			last_hop_impulse = minf(MAX_HOP_IMPULSE, total_mass * speed_delta)
			core.apply_central_impulse(last_hop_direction * last_hop_impulse * (core.mass / total_mass))
			wheel.apply_central_impulse(last_hop_direction * last_hop_impulse * (wheel.mass / total_mass))
			hop_surface = str(ground_hit.collider.name)
			hops += 1
		charge = 0.0
	hop_was_held = hop
	# Four readable shell cells consume the actual gameplay charge; no input or physics.
	if is_instance_valid(charge_feedback): charge_feedback.set_charge(charge)
	# Visible compression of the two decorative spring barrels. Never resize
	# a collision shape or drive a transform of either physical body.
	for spring in spring_mesh:
		spring.scale.y = 1.0 - 0.35 * charge
		spring.position.y = 0.46 - 0.07 * charge
	head.rotation.y = lerpf(head.rotation.y, -steer * 0.36, 0.09)
	head.rotation.x = lerpf(head.rotation.x, charge * 0.22 - clampf(core.linear_velocity.y * 0.03, -0.2, 0.2), 0.10)
	motion_sample.emit(get_motion_snapshot())

func get_motion_snapshot() -> Dictionary:
	if not is_instance_valid(core):
		return {}
	return {"tick": previous_tick, "position": core.global_position,
		"velocity": core.linear_velocity, "speed": core.linear_velocity.length(),
		"wheel_rate": wheel.angular_velocity.dot(core.global_basis.x),
		"grounded": grounded, "lean": tilt, "upright": core.global_basis.y.dot(Vector3.UP),
		"charge": charge, "hop_support": hop_support, "hop_contact_age": hop_contact_age, "power": last_drive_torque, "brake": brake,
		"overdrive": overdrive_active, "precision": precision_active, "pivot": pivot_active, "yaw_torque": last_yaw_torque, "sliding": sliding, "slide_coast": slide_coast_active, "grinding": grinding, "grind_surface": grind_surface,
		"grind_guide_force": grind_guide_force, "grind_exit_force": grind_exit_force, "tyre_friction": tyre_material.friction,
		"hop_count": hops, "last_hop_impulse": last_hop_impulse,
		"last_hop_direction": last_hop_direction, "hop_surface": hop_surface,
		"air_pitch_torque": last_air_pitch_torque,
		"righting": righting_active, "righting_contact_sample": righting_contact_read, "righting_torque": last_righting_torque.length(),
		"recoveries": recoveries, "active": is_active_player(), "mounted_skid": is_instance_valid(mounted_skid),
		"skid_deployed": skid_deployed, "skid_blocked": skid_blocked,
		"skid_contact": skid_deployed and is_instance_valid(skid_shape) and core.has_shape_contact(skid_shape)}

## Physical compound-body socket. The finite inventory owns custody and the
## spare body; the robot owns its collision shape, mesh and mass while fitted.
func can_fit_part(part_id: String, mount_id: String) -> bool:
	return part_id == SalvageStore.SKID_ID and mount_id == SalvageStore.SKID_MOUNT and not is_instance_valid(mounted_skid) and is_instance_valid(core)

func skid_mount_pose() -> Transform3D:
	return core.global_transform * Transform3D(Basis.IDENTITY, SalvageStore.SKID_MOUNT_OFFSET)

func fit_skid(item: RigidBody3D) -> void:
	assert(can_fit_part(item.get_meta("part_id"), SalvageStore.SKID_MOUNT))
	mounted_skid = item
	var mount := Transform3D(Basis.IDENTITY,SalvageStore.SKID_MOUNT_OFFSET)
	for child in item.get_children():
		if child is Node3D:
			if child is CollisionShape3D:
				skid_shape = child
			mounted_nodes.append(child)
			mounted_local.append(child.transform)
			child.reparent(core,false)
			child.transform = mount * mounted_local.back()
	core.mass += item.mass

func remove_skid(item: RigidBody3D) -> void:
	assert(mounted_skid == item)
	for i in mounted_nodes.size():
		mounted_nodes[i].reparent(item,false)
		mounted_nodes[i].transform = mounted_local[i]
	core.mass -= item.mass
	mounted_nodes.clear()
	mounted_local.clear()
	mounted_skid = null
	skid_shape = null
	skid_deployed = false
	skid_blocked = false

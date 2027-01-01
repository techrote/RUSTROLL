extends Camera3D
## Independent third-person orbit and finite-radius camera obstruction.
## Physics queries run at physics ticks; only the camera moves.
var robot: Node3D
var response := 6.5
var distance := 5.8
var height := 2.8
var focus_height := 0.8
var motion_scale := 1.0
var orbit_rate := 1.7
var orbit_angle := 0.0
var smoothed := false
var obstructed := false
var clearance := 0.0
var probe := SphereShape3D.new()
const PROBE_RADIUS := 0.24
const CONTACT_MARGIN := 0.08

func attach(target: Node3D) -> void:
	if is_instance_valid(robot) and robot.recovered.is_connected(_on_recovered):
		robot.recovered.disconnect(_on_recovered)
	robot = target
	robot.recovered.connect(_on_recovered)
	smoothed = false
	orbit_angle = 0.0
	probe.radius = PROBE_RADIUS

func _on_recovered() -> void:
	smoothed = false
	orbit_angle = 0.0

func set_motion_scale(value: float) -> void:
	motion_scale = clampf(value, 0.0, 1.0)

func _clear_arm(focus: Vector3, proposed: Vector3) -> Vector3:
	var motion := proposed - focus
	if motion.length_squared() < 0.0001:
		return focus
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = probe
	query.transform = Transform3D(Basis.IDENTITY, focus)
	query.motion = motion
	query.collision_mask = 1
	var space := get_world_3d().direct_space_state
	var fractions := space.cast_motion(query)
	var fraction := fractions[0] if not fractions.is_empty() else 1.0
	# A ray also catches a centreline obstruction when the sphere starts
	# overlapped (cast_motion deliberately ignores starting overlaps).
	var ray := space.intersect_ray(PhysicsRayQueryParameters3D.create(focus, proposed, 1))
	if not ray.is_empty():
		fraction = minf(fraction, focus.distance_to(ray.position) / motion.length())
	if fraction < 0.999:
		obstructed = true
		fraction = maxf(0.0, fraction - CONTACT_MARGIN / motion.length())
	return focus + motion * fraction

func _physics_process(delta: float) -> void:
	if not is_instance_valid(robot) or not is_instance_valid(robot.core):
		return
	if Input.is_action_just_pressed("camera_motion_toggle"):
		set_motion_scale(0.0 if motion_scale > 0.0 else 1.0)
	var orbit_input := Input.get_action_strength("camera_right") - Input.get_action_strength("camera_left")
	orbit_angle = wrapf(orbit_angle + orbit_input * orbit_rate * delta, -PI, PI)
	if Input.is_action_pressed("camera_center"):
		orbit_angle = lerp_angle(orbit_angle, 0.0, 1.0 - exp(-9.0 * delta))
	var velocity: Vector3 = robot.core.linear_velocity
	var horizontal := Vector3(velocity.x, 0, velocity.z)
	var heading: Vector3 = robot.heading.rotated(Vector3.UP, orbit_angle)
	var focus: Vector3 = robot.core.global_position + Vector3.UP * focus_height
	var lead := horizontal.limit_length(7) * (0.16 * motion_scale)
	var desired := focus - heading * (distance + horizontal.length() * 0.07 * motion_scale) + Vector3.UP * height
	obstructed = false
	var safe := _clear_arm(focus, desired)
	# Retract immediately if the current arm is blocked, but ease back out.
	# Cast again AFTER smoothing so a turn cannot drag the camera through a
	# corner even when the requested orbit position itself is clear.
	var candidate := safe if not smoothed else global_position.lerp(safe, 1.0 - exp(-response * delta))
	global_position = _clear_arm(focus, candidate)
	smoothed = true
	clearance = global_position.distance_to(focus)
	if (focus + lead).distance_squared_to(global_position) > 0.01:
		look_at(focus + lead, Vector3.UP)
	fov = lerpf(fov, 63.0 + minf(horizontal.length(), 14.0) * 0.65 * motion_scale, 1.0 - exp(-3.0 * delta))

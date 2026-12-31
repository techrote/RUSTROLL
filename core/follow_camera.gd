extends Camera3D
var robot: Node3D
var response := 6.5
var distance := 5.8
var height := 2.8
var focus_height := 0.8
var smoothed := false

func attach(target: Node3D) -> void:
	robot = target
	smoothed = false

func _process(delta: float) -> void:
	if not is_instance_valid(robot) or not is_instance_valid(robot.core):
		return
	var velocity: Vector3 = robot.core.linear_velocity
	var horizontal := Vector3(velocity.x, 0, velocity.z)
	var heading: Vector3 = robot.heading
	var focus: Vector3 = robot.core.global_position + Vector3.UP * focus_height
	var lead := horizontal.limit_length(7) * 0.16
	var desired := focus - heading * (distance + horizontal.length() * 0.07) + Vector3.UP * height
	# Maintain sightline across solid obstacles; ignore actual rotor/chassis.
	var query := PhysicsRayQueryParameters3D.create(focus, desired, 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty():
		desired = (hit.position as Vector3) + (hit.normal as Vector3) * 0.25
	if not smoothed:
		global_position = desired
		smoothed = true
	else:
		global_position = global_position.lerp(desired, 1.0 - exp(-response * delta))
	if (focus + lead).distance_squared_to(global_position) > 0.01:
		look_at(focus + lead, Vector3.UP)
	fov = lerpf(fov, 63.0 + minf(horizontal.length(), 14.0) * 0.65, 1.0 - exp(-3.0 * delta))

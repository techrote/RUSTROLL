extends SceneTree
const Robot = preload("res://robot/roll_robot.tscn")
const Camera = preload("res://core/follow_camera.gd")
const Backend = preload("res://core/backend_probe.gd")
var checks := 0
var failures: Array[String] = []
var robot: Node3D
var cam: Camera3D

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, label: String) -> void:
	checks += 1
	print("CAMERA ", "PASS " if ok else "FAIL ", label)
	if not ok:
		failures.append(label)

func _wait(n: int) -> void:
	for _i in n:
		await physics_frame

func _block(pos: Vector3, size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = pos
	root.add_child(body)
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	col.shape = shape
	body.add_child(col)
	return body

func _probe_clear() -> bool:
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = cam.probe
	q.transform = Transform3D(Basis.IDENTITY, cam.global_position)
	q.collision_mask = 1
	return cam.get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty()

func _run() -> void:
	var backend := Backend.inspect()
	if not backend.verified_rapier and not "--reference-only" in OS.get_cmdline_user_args():
		quit(2)
		return
	_block(Vector3(0,-0.25,0), Vector3(120,0.5,120))
	robot = Robot.instantiate()
	robot.position = Vector3(0,0.92,0)
	root.add_child(robot)
	robot.set_drive_input(0,0,0,false,true)
	cam = Camera.new()
	root.add_child(cam)
	cam.attach(robot)
	await _wait(100)
	var free_arm: float = cam.clearance
	_check(free_arm > 5.8 and not cam.obstructed and _probe_clear(), "clear room uses full camera arm")
	var wall := _block(Vector3(0,3,3), Vector3(10,6,0.4))
	await _wait(3)
	var wall_arm: float = cam.clearance
	_check(cam.obstructed and cam.global_position.z < 2.53 and _probe_clear(), "sudden rear wall retracts without clipping")
	wall.position.x = 100
	await _wait(3)
	var extension: float = cam.clearance
	_check(extension > wall_arm and extension < free_arm - 0.5, "wall removal extends smoothly rather than popping")
	await _wait(80)
	_check(absf(cam.clearance - free_arm) < 0.15 and not cam.obstructed, "room clearance recovers full arm")
	# Narrow edge just outside the central ray but inside the sphere sweep.
	var post := _block(Vector3(0.31,3,3),Vector3(0.18,6,0.2))
	await _wait(3)
	var focus: Vector3 = robot.core.global_position + Vector3.UP * cam.focus_height
	var central := PhysicsRayQueryParameters3D.create(focus, focus - robot.heading * cam.distance + Vector3.UP * cam.height, 1)
	var ray_hit := cam.get_world_3d().direct_space_state.intersect_ray(central)
	_check(ray_hit.is_empty() and cam.obstructed and cam.clearance < free_arm - 1.0 and _probe_clear(), "finite camera radius catches thin post missed by center ray")
	post.position.x = 100
	await _wait(80)
	var start_heading: Vector3 = robot.heading
	var corner_a := _block(Vector3(2.4,3,2.4), Vector3(0.45,6,0.45))
	var corner_b := _block(Vector3(-2.4,3,2.4), Vector3(0.45,6,0.45))
	var corner_ticks := 0
	var all_clear := true
	Input.action_press("camera_right")
	for _i in 46:
		await physics_frame
		corner_ticks += int(cam.obstructed)
		all_clear = all_clear and _probe_clear()
	Input.action_release("camera_right")
	await _wait(36)
	_check(corner_ticks > 0 and all_clear, "orbit sweeps around real corners without clipping any sampled tick")
	corner_a.position.x = 100
	corner_b.position.x = 100
	_check(absf(cam.orbit_angle) > 1.0 and absf(cam.global_position.x) > 3.0 and robot.heading.dot(start_heading) > 0.999, "orbit input moves camera independently of physical heading")
	Input.action_press("camera_center")
	await _wait(60)
	Input.action_release("camera_center")
	_check(absf(cam.orbit_angle) < 0.01 and absf(cam.global_position.x) < 0.17, "recenter returns toward trailing view")
	robot.set_drive_input(1,0,0,false,false)
	await _wait(160)
	var moving_fov: float = cam.fov
	var moving_speed: float = robot.core.linear_velocity.length()
	_check(moving_speed > 2.0 and moving_fov > 64.0, "physical rolling speed widens camera field of view")
	Input.action_press("camera_motion_toggle")
	await _wait(2)
	Input.action_release("camera_motion_toggle")
	await _wait(100)
	_check(cam.motion_scale == 0.0 and absf(cam.fov-63.0) < 0.10, "reduced motion removes dynamic FOV")
	Input.action_press("camera_left")
	await _wait(40)
	Input.action_release("camera_left")
	robot.spawn_at(Transform3D(Basis.IDENTITY,Vector3(0,0.92,10)))
	await _wait(4)
	_check(absf(cam.orbit_angle)<0.001 and cam.clearance < 7.0 and cam.global_position.z>14.5 and _probe_clear(), "recovery snaps to new trailing sightline, not stale orbit")
	print("CAMERA_RESULT ", JSON.stringify({"backend":backend,"checks":checks,"failures":failures,"free_arm":free_arm,"wall_arm":wall_arm,"first_extension":extension,"corner_ticks":corner_ticks,"moving_speed":moving_speed,"moving_fov":moving_fov}))
	quit(0 if failures.is_empty() else 1)

extends SceneTree
const Backend = preload("res://core/backend_probe.gd")
const Robot = preload("res://robot/roll_robot.tscn")
var scene: Node3D
var checks := 0
var failures: Array[String] = []
func _initialize() -> void:
	call_deferred("_run")
func _check(ok: bool, label: String) -> void:
	checks += 1
	print("PIVOT ", "PASS " if ok else "FAIL ", label)
	if not ok:
		failures.append(label)
func _wait(n: int) -> void:
	for i in n:
		await physics_frame
func _fixture() -> Node3D:
	if is_instance_valid(scene):
		scene.free()
		await _wait(3)
	scene = Node3D.new()
	root.add_child(scene)
	var floor_body := StaticBody3D.new()
	floor_body.position = Vector3(0,-.25,0)
	var shape := BoxShape3D.new()
	shape.size = Vector3(60,.5,60)
	var c := CollisionShape3D.new()
	c.shape = shape
	floor_body.add_child(c)
	scene.add_child(floor_body)
	var robot := Robot.instantiate()
	robot.position = Vector3(0,.95,0)
	scene.add_child(robot)
	robot.set_drive_input(0,0,0,false,true)
	await _wait(60)
	return robot
func _yaw(robot: Node3D) -> float:
	var f: Vector3 = -robot.core.global_basis.z
	return atan2(f.x,-f.z)
func _trial(enable: bool, direction: float) -> Dictionary:
	var robot := await _fixture()
	var start: Vector3 = robot.core.global_position
	var start_yaw := _yaw(robot)
	robot.set_pivot_input(enable)
	robot.set_drive_input(0,direction,0,false,false)
	var active := 0
	var support := 0
	var min_up := 1.0
	var peak_torque := 0.0
	var motor_cap := true
	for i in 30:
		await physics_frame
		var s: Dictionary = robot.get_motion_snapshot()
		active += int(s.pivot)
		support += int(s.grounded)
		min_up = minf(min_up,s.upright)
		peak_torque = maxf(peak_torque,absf(s.yaw_torque))
		motor_cap = motor_cap and absf(s.power) <= robot.MAX_DRIVE_TORQUE + .01
	var rotated := absf(wrapf(_yaw(robot)-start_yaw,-PI,PI))
	var moved: Vector3 = robot.core.global_position-start
	var drift := Vector2(moved.x,moved.z).length()
	_check((active >= 27) if enable else active==0, "explicit held mode only %s" % enable)
	_check(support >= 27 and min_up > .85 and robot.recoveries==0, "native supported upright turn")
	_check(motor_cap and peak_torque <= (robot.PIVOT_YAW_TORQUE if enable else robot.MAX_STEER_TORQUE) + .01, "bounded existing motor paths")
	robot.set_pivot_input(false)
	await _wait(2)
	_check(not robot.pivot_active and absf(robot.last_yaw_torque)<=robot.MAX_STEER_TORQUE+.01,"release restores yaw limit")
	return {"active":active,"support":support,"upright":min_up,"yaw":rotated,"signed_yaw":wrapf(_yaw(robot)-start_yaw,-PI,PI),"drift":drift,"peak_yaw_torque":peak_torque}
func _gates() -> void:
	var robot := await _fixture()
	robot.set_pivot_input(true)
	robot.set_drive_input(0,0,0,false,false)
	await _wait(5)
	_check(not robot.pivot_active,"G alone cannot turn")
	robot.set_drive_input(0,1,0,false,true)
	await _wait(3)
	_check(not robot.pivot_active and robot.brake,"brake priority")
	robot.set_drive_input(0,1,0,false,false)
	robot.set_slide_input(true)
	await _wait(3)
	_check(not robot.pivot_active,"slide intent vetoes pivot even at rest")
	robot.set_slide_input(false)
	robot.set_righting_input(true)
	await _wait(3)
	_check(not robot.pivot_active,"self-right intent vetoes pivot")
	robot.set_righting_input(false)
	robot.set_drive_input(1,0,0,false,false)
	await _wait(180)
	var s: Dictionary = robot.get_motion_snapshot()
	_check(s.speed>robot.PIVOT_MAX_SPEED and not robot.pivot_active,"travelling throttle veto")
	robot.set_drive_input(0,1,0,false,false)
	await _wait(2)
	_check(not robot.pivot_active,"coasting above low-speed gate")
	robot.set_drive_input(0,0,0,false,true)
	await _wait(150)
	robot.set_drive_input(0,0,0,true,true)
	await _wait(45)
	robot.set_drive_input(0,1,0,false,false)
	var air_ticks := 0
	var invalid := 0
	for i in 100:
		await physics_frame
		if robot.wheel.get_contact_count()==0 and robot.core.get_contact_count()==0:
			air_ticks+=1
			invalid+=int(robot.pivot_active or absf(robot.last_yaw_torque)>robot.MAX_STEER_TORQUE+.01)
	_check(air_ticks>10 and invalid==0 and robot.hops==1,"actual flight excludes pivot")
	robot.release_drive_input()
	_check(not robot.pivot_active and not robot.command_pivot,"manual input release clears pivot")
func _run() -> void:
	var backend := Backend.inspect()
	if not backend.verified_rapier:
		quit(2)
		return
	var base_r := await _trial(false,1)
	var pivot_r := await _trial(true,1)
	var base_l := await _trial(false,-1)
	var pivot_l := await _trial(true,-1)
	print("PIVOT_METRICS ",JSON.stringify([base_r,pivot_r,base_l,pivot_l]))
	_check(pivot_r.yaw > base_r.yaw*1.15 and pivot_l.yaw > base_l.yaw*1.15,"faster physical turn both ways")
	_check(pivot_r.drift<.45 and pivot_l.drift<.45,"tight supported pivot; no large translation")
	_check(pivot_r.signed_yaw*pivot_l.signed_yaw<0,"opposite physical turn directions")
	_check(InputMap.has_action("service_pivot"),"playable keyboard binding")
	await _gates()
	var keyboard_robot := await _fixture()
	keyboard_robot.release_drive_input()
	Input.action_press("service_pivot")
	Input.action_press("roll_right")
	await _wait(12)
	_check(keyboard_robot.pivot_active and absf(_yaw(keyboard_robot))>.02,"normal input-action path turns physical core")
	Input.action_release("service_pivot")
	Input.action_release("roll_right")
	await _wait(3)
	_check(not keyboard_robot.pivot_active,"input-action release ends pivot")
	print("PIVOT_RESULT ",JSON.stringify({"checks":checks,"failures":failures,"backend":backend}))
	quit(0 if failures.is_empty() else 1)

extends SceneTree
const Backend = preload("res://core/backend_probe.gd")
const Robot = preload("res://robot/roll_robot.tscn")
var scene: Node3D
var checks := 0
var fails: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, label: String) -> void:
	checks += 1
	print("OVERDRIVE ", "PASS " if ok else "FAIL ", label)
	if not ok:
		fails.append(label)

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
	floor_body.position = Vector3(0,-0.25,-50)
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(20,0.5,150)
	col.shape = shape
	floor_body.add_child(col)
	scene.add_child(floor_body)
	var robot := Robot.instantiate()
	robot.position = Vector3(0,.95,0)
	scene.add_child(robot)
	robot.set_drive_input(0,0,0,false,true)
	await _wait(60)
	return robot

func _trial(use_overdrive: bool) -> Dictionary:
	var robot := await _fixture()
	robot.set_overdrive_input(use_overdrive)
	robot.set_drive_input(1,0,0,false,false)
	var start: Vector3 = robot.core.global_position
	var peak := 0.0
	var grounded_ticks := 0
	var active_ticks := 0
	var wrong_torque_ticks := 0
	var peak_torque := 0.0
	var min_up := 1.0
	for i in 360:
		await physics_frame
		var s: Dictionary = robot.get_motion_snapshot()
		grounded_ticks += int(s.grounded)
		active_ticks += int(s.overdrive)
		wrong_torque_ticks += int(s.overdrive and s.power > 0.001)
		peak_torque = maxf(peak_torque,absf(s.power))
		peak = maxf(peak, Vector2(s.velocity.x,s.velocity.z).length())
		min_up = minf(min_up,s.upright)
	var distance: float = start.z - robot.core.global_position.z
	var prebrake: float = robot.core.linear_velocity.length()
	robot.set_drive_input(1,0,0,false,true)
	await _wait(30)
	var postbrake: float = robot.core.linear_velocity.length()
	var braking: Dictionary = robot.get_motion_snapshot()
	_check(not braking.overdrive and braking.brake and postbrake < prebrake, "brake wins with H still held")
	_check(peak_torque <= (robot.OVERDRIVE_TORQUE if use_overdrive else robot.MAX_DRIVE_TORQUE)+.01 and wrong_torque_ticks==0, "bounded motor; no overdrive regenerative drag")
	_check(grounded_ticks>290 and min_up>.89 and robot.recoveries==0, "native support, stable posture, no reset")
	_check((active_ticks>290) if use_overdrive else active_ticks==0, "held mode is exclusive")
	return {"enabled":use_overdrive,"distance":distance,"speed":peak,"support":grounded_ticks,"active":active_ticks,"min_up":min_up,"prebrake":prebrake,"postbrake":postbrake,"torque":peak_torque}

func _gates() -> void:
	var robot := await _fixture()
	robot.set_overdrive_input(true)
	robot.set_drive_input(-1,0,0,false,false)
	await _wait(20)
	_check(not robot.overdrive_active and absf(robot.last_drive_torque)<=robot.MAX_DRIVE_TORQUE+.01,"reverse retains regular ratio")
	robot.set_drive_input(1,0,0,false,false)
	await _wait(150)
	_check(robot.overdrive_active,"forward native contact enables high drive")
	robot.set_overdrive_input(false)
	await _wait(2)
	_check(not robot.overdrive_active and absf(robot.last_drive_torque)<=robot.MAX_DRIVE_TORQUE+.01,"releasing H immediately restores regular ratio")
	robot.set_overdrive_input(true)
	robot.set_slide_input(true)
	await _wait(2)
	_check(robot.sliding and not robot.overdrive_active and absf(robot.last_drive_torque)<=robot.MAX_DRIVE_TORQUE+.01,"actual slide overrides high drive")
	robot.set_slide_input(false)
	robot.set_drive_input(0,0,0,false,true)
	await _wait(150)
	robot.set_drive_input(0,0,0,true,true)
	await _wait(45)
	robot.set_drive_input(1,0,0,false,false)
	var air_ticks := 0
	var invalid := 0
	for i in 100:
		await physics_frame
		if robot.wheel.get_contact_count()==0 and robot.core.get_contact_count()==0:
			air_ticks+=1
			invalid+=int(robot.overdrive_active or absf(robot.last_drive_torque)>robot.MAX_DRIVE_TORQUE+.01)
	_check(air_ticks>10 and invalid==0 and robot.hops==1,"actual flight excludes H and preserves regular motor cap")

func _run() -> void:
	var backend := Backend.inspect()
	if not backend.verified_rapier:
		quit(2)
		return
	var baseline := await _trial(false)
	var boosted := await _trial(true)
	print("OVERDRIVE_METRICS ",JSON.stringify([baseline,boosted]))
	_check(boosted.speed > baseline.speed*1.20 and boosted.distance > baseline.distance*1.12, "physical speed and distance benefit")
	_check(InputMap.has_action("overdrive"),"keyboard action installed")
	await _gates()
	print("OVERDRIVE_RESULT ",JSON.stringify({"checks":checks,"failures":fails,"backend":backend}))
	quit(0 if fails.is_empty() else 1)

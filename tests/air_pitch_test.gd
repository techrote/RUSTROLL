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
	print("AIR_PITCH ", "PASS " if ok else "FAIL ", label)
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
	var col := CollisionShape3D.new()
	var floor_shape := BoxShape3D.new()
	floor_shape.size = Vector3(20,.5,20)
	col.shape = floor_shape
	floor_body.add_child(col)
	scene.add_child(floor_body)
	var robot := Robot.instantiate()
	robot.position = Vector3(0,.95,0)
	scene.add_child(robot)
	robot.set_drive_input(0,0,0,false,true)
	await _wait(100)
	return robot

func _pitch(robot: Node3D) -> float:
	return rad_to_deg(asin(clampf(-robot.core.global_basis.z.y,-1.0,1.0)))

func _trial(command: float) -> Dictionary:
	var robot := await _fixture()
	robot.set_air_pitch_input(command)
	robot.set_drive_input(0,0,0,true,true)
	var ground_peak := 0.0
	for i in 45:
		await physics_frame
		ground_peak=maxf(ground_peak,absf(robot.last_air_pitch_torque))
	_check(robot.grounded and robot.charge>.95 and ground_peak==0.0,"grounded held pitch cannot apply air torque")
	var y0: float=robot.wheel.global_position.y
	robot.set_drive_input(0,0,0,false,false)
	var pitch_min := 0.0
	var pitch_max := 0.0
	var peak_torque := 0.0
	var air_ticks := 0
	var contact_torque_ticks := 0
	var released_air_ticks := 0
	var released_air_torque_ticks := 0
	var apex := y0
	var released := false
	for i in 100:
		await physics_frame
		var t: float=robot.last_air_pitch_torque
		if robot.grounded or robot.wheel.get_contact_count()>0 or robot.core.get_contact_count()>0:
			contact_torque_ticks += int(absf(t)>.001)
		else:
			air_ticks+=1
			if released:
				released_air_ticks+=1
				released_air_torque_ticks+=int(absf(t)>.001)
			pitch_min=minf(pitch_min,_pitch(robot))
			pitch_max=maxf(pitch_max,_pitch(robot))
			peak_torque=maxf(peak_torque,absf(t))
		apex=maxf(apex,robot.wheel.global_position.y)
		if air_ticks>=22 and not released:
			robot.set_air_pitch_input(0.0)
			released=true
	_check(air_ticks>22 and robot.hops==1 and robot.grounded and robot.recoveries==0,"actual hop, airborne ticks and native landing")
	_check(peak_torque<=robot.AIR_PITCH_TORQUE+.001 and contact_torque_ticks==0 and released_air_ticks>5 and released_air_torque_ticks==0 and robot.last_air_pitch_torque==0.0,"bounded torque stops on contact/release")
	_check(robot.core.global_basis.y.dot(Vector3.UP)>.96,"normal balance restored after landing")
	return {"input":command,"min_deg":pitch_min,"max_deg":pitch_max,"torque_nm":peak_torque,"apex_m":apex-y0,"air_ticks":air_ticks,"contact_torque_ticks":contact_torque_ticks,"released_air_ticks":released_air_ticks,"released_air_torque_ticks":released_air_torque_ticks}

func _run() -> void:
	var backend:=Backend.inspect()
	if not backend.verified_rapier and not "--reference-only" in OS.get_cmdline_user_args():
		quit(2)
		return
	var neutral:=await _trial(0.0)
	var up:=await _trial(1.0)
	var down:=await _trial(-1.0)
	print("AIR_PITCH_TRIALS ",JSON.stringify([neutral,up,down]))
	_check(neutral.torque_nm==0.0 and up.torque_nm>5.0 and down.torque_nm>5.0,"only explicit airborne commands exert torque")
	_check(up.max_deg>neutral.max_deg+6.0 and down.min_deg<neutral.min_deg-6.0,"opposed native nose attitude, not a visual pose")
	_check(absf(up.apex_m-neutral.apex_m)<.22 and absf(down.apex_m-neutral.apex_m)<.22,"no fictitious upward boost")
	_check(InputMap.has_action("air_pitch_up") and InputMap.has_action("air_pitch_down"),"real input actions installed")
	print("AIR_PITCH_RESULT ",JSON.stringify({"checks":checks,"failures":failures,"backend":backend,"reference_only":not backend.verified_rapier}))
	quit(0 if failures.is_empty() else 1)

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
	print("RIGHTING ", "PASS " if ok else "FAIL ", label)
	if not ok:
		failures.append(label)
func _wait(n: int) -> void:
	for i in n:
		await physics_frame

func _fixture(angle: float, y: float) -> Node3D:
	if is_instance_valid(scene):
		scene.free()
		await _wait(3)
	scene=Node3D.new()
	root.add_child(scene)
	var floor_body := StaticBody3D.new()
	floor_body.position=Vector3(0,-.3,0)
	var shape := BoxShape3D.new()
	shape.size=Vector3(22,.6,22)
	var col := CollisionShape3D.new()
	col.shape=shape
	floor_body.add_child(col)
	scene.add_child(floor_body)
	var robot := Robot.instantiate()
	robot.position=Vector3(0,y,0)
	robot.rotation.z=angle
	scene.add_child(robot)
	robot.set_assist_profile(0.0)
	robot.set_drive_input(0,0,0,false,true)
	return robot

func _trial(held: bool, angle: float) -> Dictionary:
	var robot:=await _fixture(angle,.9)
	await _wait(120)
	var start_up: float=robot.core.global_basis.y.dot(Vector3.UP)
	var start_pos: Vector3=robot.core.global_position
	var max_up:=start_up
	var peak_torque:=0.0
	var supported_torque_ticks:=0
	var unsupported_torque_ticks:=0
	var denied_command_ticks:=0
	var unsupported_streak:=0
	var unsupported_max:=0
	var upright_ticks:=0
	var max_step:=0.0
	var last_pos:=start_pos
	robot.set_righting_input(held)
	for i in 240:
		await physics_frame
		var up: float=robot.core.global_basis.y.dot(Vector3.UP)
		var torque: float=robot.last_righting_torque.length()
		var contact: bool=robot.core.get_contact_count()>0 or robot.wheel.get_contact_count()>0
		max_up=maxf(max_up,up)
		peak_torque=maxf(peak_torque,torque)
		if torque>.001:
			supported_torque_ticks+=int(contact)
			unsupported_torque_ticks+=int(not contact)
			denied_command_ticks+=int(not robot.righting_contact_read)
		unsupported_streak=unsupported_streak+1 if torque>.001 and not contact else 0
		unsupported_max=maxi(unsupported_max,unsupported_streak)
		if up>.93 and robot.grounded:
			upright_ticks+=1
		var p: Vector3=robot.core.global_position
		max_step=maxf(max_step,p.distance_to(last_pos))
		last_pos=p
	var final_up: float=robot.core.global_basis.y.dot(Vector3.UP)
	var grounded: bool=robot.grounded
	_check(start_up<.5,"actual settled fallen chassis")
	_check(robot.recoveries==0 and max_step<.15 and peak_torque<=robot.RIGHTING_TORQUE_LIMIT+.01,"bounded continuous native motion, no reset")
	robot.set_righting_input(false)
	await _wait(2)
	_check(robot.last_righting_torque==Vector3.ZERO and not robot.righting_active,"release clears extra torque")
	return {"held":held,"angle":angle,"start_upright":start_up,"max_upright":max_up,"end_upright":final_up,"grounded":grounded,"upright_ticks":upright_ticks,"peak_torque":peak_torque,"supported_torque_ticks":supported_torque_ticks,"unsupported_torque_ticks":unsupported_torque_ticks,"max_unsupported_streak":unsupported_max,"denied_command_ticks":denied_command_ticks,"max_step":max_step,"position":str(robot.core.global_position)}

func _run() -> void:
	var backend:=Backend.inspect()
	if not backend.verified_rapier and not "--reference-only" in OS.get_cmdline_user_args():
		quit(2)
		return
	var no:=await _trial(false,PI/2.0)
	var yes:=await _trial(true,PI/2.0)
	var other:=await _trial(true,-PI/2.0)
	print("RIGHTING_TRIALS ",JSON.stringify([no,yes,other]))
	_check(no.peak_torque==0.0 and no.upright_ticks==0,"matched uncommanded case remains fallen without forced recovery")
	_check(yes.upright_ticks>25 and other.upright_ticks>25 and yes.end_upright>.93 and other.end_upright>.93,"both fallen sides attain native upright grounded recovery")
	_check(yes.supported_torque_ticks>10 and other.supported_torque_ticks>10 and yes.denied_command_ticks==0 and other.denied_command_ticks==0 and yes.max_unsupported_streak<=1 and other.max_unsupported_streak<=1,"extra torque requires actual native contact")
	var air:=await _fixture(PI/2.0,7.0)
	air.set_righting_input(true)
	var air_max:=0.0
	for i in 25:
		await physics_frame
		air_max=maxf(air_max,air.last_righting_torque.length())
	_check(air.core.get_contact_count()==0 and air.wheel.get_contact_count()==0 and air_max==0.0,"falling separated robot cannot self-right using extra torque")
	var driving:=await _fixture(PI/2.0,.9)
	await _wait(120)
	driving.set_righting_input(true)
	driving.set_drive_input(0.8,0,0,false,false)
	var drive_peak:=0.0
	var drive_contacts:=0
	for i in 30:
		await physics_frame
		drive_peak=maxf(drive_peak,driving.last_righting_torque.length())
		drive_contacts+=int(driving.core.get_contact_count()>0 or driving.wheel.get_contact_count()>0)
	_check(drive_contacts>20 and drive_peak==0.0,"propulsive input wins even on actual fallen contact")
	var normal:=await _fixture(0.0,.95)
	normal.set_assist_profile(1.0)
	await _wait(120)
	normal.set_righting_input(true)
	await _wait(25)
	_check(normal.grounded and normal.last_righting_torque==Vector3.ZERO and not normal.righting_active,"upright ordinary rest refuses unnecessary recovery")
	_check(InputMap.has_action("self_right"),"game-local Y action installed")
	print("RIGHTING_RESULT ",JSON.stringify({"checks":checks,"failures":failures,"backend":backend,"reference_only":not backend.verified_rapier}))
	quit(0 if failures.is_empty() else 1)

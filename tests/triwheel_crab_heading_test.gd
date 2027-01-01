extends SceneTree
const Crab = preload("res://robot/triwheel_crab.gd")
const Lab = preload("res://core/triwheel_crab_lab.tscn")
const Backend = preload("res://core/backend_probe.gd")
var failures:Array[String]=[]
var checks:=0
func _check(ok:bool,label:String) -> void:
	checks+=1
	print("HEADING ","PASS " if ok else "FAIL ",label)
	if not ok: failures.append(label)
func _initialize() -> void:
	call_deferred("_run")
func _ticks(n:int) -> void:
	for i in n: await physics_frame
func _case(target:float, assisted:bool, low_scrub:bool) -> Dictionary:
	var room:=Node3D.new()
	root.add_child(room)
	var floor:=StaticBody3D.new()
	room.add_child(floor)
	floor.position.y=-0.25
	var collider:=CollisionShape3D.new()
	var box:=BoxShape3D.new()
	box.size=Vector3(50,0.5,50)
	collider.shape=box
	floor.add_child(collider)
	var crab:=Crab.new()
	crab.variable_stance=true
	crab.low_scrub=low_scrub
	crab.heading_assist=assisted
	room.add_child(crab)
	crab.set_stance(target)
	crab.set_drive_command(Vector3.ZERO,0)
	await _ticks(420)
	var start:Vector3=crab.core.global_position
	var yaw0:float=crab.get_motion_snapshot().yaw
	crab.set_drive_command(Vector3.FORWARD*3.5,0)
	var contacts:=Vector3.ZERO
	var peak_yaw:=0.0
	var peak_trim:=0.0
	var peak_torque:=0.0
	var peak_idle:=0.0
	var min_up:=1.0
	for i in 150:
		await physics_frame
		var s:Dictionary=crab.get_motion_snapshot()
		peak_yaw=maxf(peak_yaw,absf(wrapf(s.yaw-yaw0,-PI,PI)))
		peak_idle=maxf(peak_idle,absf(s.requested.z))
		peak_trim=maxf(peak_trim,absf(s.heading_trim))
		peak_torque=maxf(peak_torque,maxf(absf(s.torques.x),maxf(absf(s.torques.y),absf(s.torques.z))))
		min_up=minf(min_up,s.upright)
		for k in 3:
			if s.wheel_contacts[k]>0: contacts[k]+=1
	var s:Dictionary=crab.get_motion_snapshot()
	var d:Vector3=s.position-start
	var out:Dictionary={"stance":target,"assisted":assisted,"low_scrub":low_scrub,"delta":[d.x,d.y,d.z],"peak_yaw":peak_yaw,"final_yaw":wrapf(s.yaw-yaw0,-PI,PI),"trim":peak_trim,"idle":peak_idle,"torque":peak_torque,"upright":min_up,"contact":[contacts.x,contacts.y,contacts.z],"requested":[s.requested.x,s.requested.y,s.requested.z]}
	print("HEADING_METRIC ",JSON.stringify(out))
	_check(contacts.x==150 and contacts.y==150 and contacts.z==150,"all three actual contacts "+str(target)+"/"+str(assisted)+"/"+str(low_scrub))
	_check(min_up>0.95 and peak_torque<=Crab.MOTOR_LIMIT+0.001,"bounded upright drive")
	_check(peak_idle<0.0001,"idle disc remains idle")
	_check(peak_trim<=Crab.HEADING_MAX_RATE+0.001 and (peak_trim>0.01 if assisted else peak_trim==0.0),"bounded optional trim")
	if assisted and target==1.0 and low_scrub:
		_check(s.heading_locked,"translation locks heading")
		crab.set_drive_command(Vector3.ZERO,1.0)
		var yaw_before:float=s.yaw
		await _ticks(90)
		s=crab.get_motion_snapshot()
		_check(not s.heading_locked and s.heading_trim==0.0 and absf(wrapf(s.yaw-yaw_before,-PI,PI))>0.2,"intentional spin releases heading and actually turns")
		crab.set_drive_command(Vector3.FORWARD*3.5,0.0)
		await _ticks(2)
		s=crab.get_motion_snapshot()
		_check(s.heading_locked and absf(wrapf(s.heading_target-yaw_before,-PI,PI))>0.15,"next translation captures new heading")
		crab.set_drive_command(Vector3.ZERO,0.0,false)
		await _ticks(2)
		s=crab.get_motion_snapshot()
		_check(not s.heading_locked and s.heading_trim==0.0 and s.requested==Vector3.ZERO and s.torques==Vector3.ZERO,"coast clears assistance and motor torque")
		crab.set_motor_rates(Vector3(-9,9,0))
		await _ticks(2)
		s=crab.get_motion_snapshot()
		_check(not s.heading_locked and s.heading_trim==0.0 and s.requested==Vector3(-9,9,0),"explicit wheel rates bypass assistance")
	room.queue_free()
	await _ticks(3)
	return out
func _key(code:Key,down:bool) -> void:
	var event:=InputEventKey.new()
	event.physical_keycode=code
	event.pressed=down
	Input.parse_input_event(event)

func _run() -> void:
	var b:=Backend.inspect()
	print("RUSTROLL_BACKEND ",JSON.stringify(b))
	if not b.verified_rapier: quit(2);return
	for target in [0.0,0.5,1.0]:
		var off:=await _case(target,false,true)
		var on:=await _case(target,true,true)
		_check(on.peak_yaw<off.peak_yaw*0.6,"reduced peak yaw at stance "+str(target))
		_check(absf(on.final_yaw)<absf(off.final_yaw)*0.35,"reduced final yaw at stance "+str(target))
		_check(on.delta[2]<-2.0 and on.delta[2]<off.delta[2]+0.15,"useful forward propulsion preserved")
	var normal_off:=await _case(1.0,false,false)
	var normal_on:=await _case(1.0,true,false)
	_check(normal_on.peak_yaw<normal_off.peak_yaw*0.6,"ordinary grip also reduces yaw")
	_check(normal_on.delta[2]<normal_off.delta[2]-0.1,"ordinary grip forward distance improves but remains limited")
	var lab:=Lab.instantiate()
	root.add_child(lab)
	await _ticks(120)
	_check(lab.robot.variable_stance and not lab.robot.heading_assist,"lab starts with opt-in assist")
	_key(KEY_H,true);await _ticks(2);_key(KEY_H,false);await _ticks(2)
	_check(lab.robot.heading_assist,"H enables lab option")
	_key(KEY_W,true);await _ticks(40)
	_check(lab.robot.heading_locked,"actual lab W input captures heading")
	_key(KEY_W,false);await _ticks(2)
	_check(not lab.robot.heading_locked,"lab release clears heading target")
	_key(KEY_V,true);await _ticks(2);_key(KEY_V,false);await _ticks(2)
	_check(not lab.robot.variable_stance and lab.robot.heading_assist,"fixed chassis retains preference")
	_key(KEY_W,true);await _ticks(20)
	_check(not lab.robot.heading_locked and lab.robot.heading_trim==0.0,"fixed chassis unaffected by preference")
	_key(KEY_W,false);await _ticks(2)
	_key(KEY_H,true);await _ticks(2);_key(KEY_H,false);await _ticks(2)
	_check(not lab.robot.heading_assist,"H disables option again")
	print("HEADING_RESULT ",JSON.stringify({"checks":checks,"failures":failures}))
	quit(0 if failures.is_empty() else 1)

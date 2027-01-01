extends SceneTree
## One real game-lab obstruction: same motor commands, different physical stance.
const Crab=preload("res://robot/triwheel_crab.gd")
const Course=preload("res://robot/triwheel_crab_course.gd")
const Lab=preload("res://core/triwheel_crab_lab.tscn")
const Backend=preload("res://core/backend_probe.gd")
var checks:=0
var failures:Array[String]=[]
func _initialize()->void:
	call_deferred("_run")
func _check(ok:bool,label:String)->void:
	checks+=1
	print("CLEARANCE ","PASS " if ok else "FAIL ",label)
	if not ok: failures.append(label)
func _ticks(n:int)->void:
	for i in n: await physics_frame
func _phase(crab:Node3D,gate:StaticBody3D,n:int,blocked:=false)->Dictionary:
	crab.set_drive_command(Vector3.BACK*3.5,0)
	var delta_start:Vector3=crab.core.global_position
	var hit:=0
	var contacts:=Vector3.ZERO
	var min_up:=1.0
	var torque:=0.0
	for i in n:
		await physics_frame
		var s:Dictionary=crab.get_motion_snapshot()
		if is_instance_valid(gate) and crab.core.get_colliding_bodies().has(gate): hit+=1
		min_up=minf(min_up,s.upright)
		for k in 3:
			if s.wheel_contacts[k]>0: contacts[k]+=1
			torque=maxf(torque,absf(s.torques[k]))
	var s:Dictionary=crab.get_motion_snapshot()
	var pos:Vector3=s.position
	_check(min_up>0.95 and torque<=Crab.MOTOR_LIMIT+0.001,"upright, bounded physical wheel drive")
	if blocked:
		_check(contacts.x>0.95*n and contacts.y>0.95*n and contacts.z>=1 and contacts.z<n,"beam contact raises idle wheel; other supports retained")
	else:
		_check(contacts.x>0.95*n and contacts.y>0.95*n and contacts.z>0.95*n,"three wheels maintain actual ground contacts")
	return {"position":[pos.x,pos.y,pos.z],"dz":pos.z-delta_start.z,"beam_contact_ticks":hit,"ground_contact_ticks":[contacts.x,contacts.y,contacts.z],"upright_min":min_up,"max_motor_torque":torque}
func _case(target:float,with_gate:bool,recover:=false)->Dictionary:
	var room:=Node3D.new()
	root.add_child(room)
	var floor:=StaticBody3D.new()
	room.add_child(floor)
	floor.position.y=-0.25
	var box:=BoxShape3D.new()
	box.size=Vector3(40,0.5,40)
	var coll:=CollisionShape3D.new()
	coll.shape=box
	floor.add_child(coll)
	var beam:StaticBody3D=null
	if with_gate:
		var portal:=Course.build_clearance(room,false)
		beam=portal.get_node("ClearanceBeam")
	var crab:=Crab.new()
	crab.variable_stance=true
	crab.low_scrub=true
	crab.heading_assist=true
	room.add_child(crab)
	crab.set_stance(target)
	crab.set_drive_command(Vector3.ZERO,0)
	await _ticks(420)
	var first:=await _phase(crab,beam,180,with_gate and target==1.0)
	var result:Dictionary={"target":target,"portal":with_gate,"first":first}
	if recover:
		crab.set_drive_command(Vector3.ZERO,0)
		crab.set_stance(0)
		await _ticks(300)
		var s:Dictionary=crab.get_motion_snapshot()
		result["lowered_height"]=s.position.y
		_check(s.stance_target==0.0 and s.stance_angles.length()<0.52 and s.position.y+0.2<Course.CLEARANCE_HEIGHT,"physically lower while staying in the same scene")
		result["recovery"]=await _phase(crab,beam,180)
	print("CLEARANCE_METRIC ",JSON.stringify(result))
	room.queue_free()
	await _ticks(3)
	return result
func _run()->void:
	var b:=Backend.inspect()
	print("RUSTROLL_BACKEND ",JSON.stringify(b))
	if not b.verified_rapier: quit(2);return
	var open_high:=await _case(1.0,false)
	var wide:=await _case(0.0,true)
	var high:=await _case(1.0,true,true)
	var exit_z:=Course.CLEARANCE_Z+Course.CLEARANCE_LENGTH/2.0+0.35
	_check(open_high.first.position[2]>exit_z and open_high.first.beam_contact_ticks==0,"open-floor high stance can proceed")
	_check(wide.first.position[2]>exit_z and wide.first.beam_contact_ticks==0,"wide/low stance clears actual roof")
	_check(high.first.position[2]<Course.CLEARANCE_Z-Course.CLEARANCE_LENGTH/2.0 and high.first.beam_contact_ticks>20,"high stance physically blocked by beam")
	_check(high.first.dz<open_high.first.dz-0.5,"matched open floor isolates the obstruction")
	_check(high.recovery.position[2]>exit_z and high.recovery.beam_contact_ticks==0,"same chassis clears beam after lowering, no reset")
	var lab:=Lab.instantiate()
	root.add_child(lab)
	await _ticks(5)
	var beam:=lab.get_node_or_null("ServiceClearance/ClearanceBeam") as StaticBody3D
	_check(is_instance_valid(beam),"playable lab contains same native clearance portal")
	var collider:=beam.get_child(0) as CollisionShape3D
	_check(is_equal_approx(beam.position.y-collider.shape.size.y*0.5,Course.CLEARANCE_HEIGHT),"lab visual/collider has exact tested underside")
	_check(lab.telemetry.text.contains("clearance"),"playable HUD exposes maneuver")
	print("CLEARANCE_RESULT ",JSON.stringify({"checks":checks,"failures":failures}))
	quit(0 if failures.is_empty() else 1)


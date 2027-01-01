extends SceneTree
const Lab = preload("res://core/triwheel_crab_lab.tscn")
const Crab = preload("res://robot/triwheel_crab.gd")
const Backend = preload("res://core/backend_probe.gd")
var checks := 0
var failures: Array[String] = []
func _initialize() -> void:
	call_deferred("_run")
func _check(ok:bool,label:String) -> void:
	checks += 1
	print("STANCE ", "PASS " if ok else "FAIL ",label)
	if not ok: failures.append(label)
func _ticks(n:int) -> void:
	for i in n: await physics_frame
func _phase(crab:Node3D, label:String, target:float, rates:Vector3, frames:int) -> Dictionary:
	crab.set_stance(target)
	crab.set_motor_rates(rates)
	var start: Vector3 = crab.core.global_position
	var start_yaw: float = crab.core.global_basis.get_euler().y
	var contacts := Vector3.ZERO
	var minimum := 1.0
	var max_t := 0.0
	for i in frames:
		await physics_frame
		var s:Dictionary = crab.get_motion_snapshot()
		minimum = minf(minimum,s.upright)
		max_t = maxf(max_t,maxf(absf(s.stance_torques.x),maxf(absf(s.stance_torques.y),absf(s.stance_torques.z))))
		for w in 3:
			if s.wheel_contacts[w] > 0: contacts[w]+=1
	var s:Dictionary=crab.get_motion_snapshot()
	var out := {"height":s.position.y,"delta":s.position-start,"up":minimum,"contacts":contacts,"angles":s.stance_angles*180.0/PI,"footprints":s.footprint,"peak_stance_torque":max_t,"yaw_delta":wrapf(s.yaw-start_yaw,-PI,PI),"speed":s.velocity.length(),"yaw_mix":crab.mixer(Vector3.ZERO,2.0)}
	print("STANCE_METRIC ",label," ",out)
	_check(minimum>0.9,label+" upright")
	_check(contacts.x>frames*0.9 and contacts.y>frames*0.9 and contacts.z>frames*0.9,label+" wheel contacts")
	_check(max_t<=Crab.STANCE_TORQUE_LIMIT+0.001,label+" bounded stance")
	return out
func _room() -> Node3D:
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
	return room
func _new_crab(room:Node3D,variable:bool) -> Node3D:
	var crab:=Crab.new()
	crab.variable_stance=variable
	room.add_child(crab)
	crab.set_motor_rates(Vector3.ZERO)
	return crab
func _run() -> void:
	var backend:=Backend.inspect()
	print("RUSTROLL_BACKEND ",JSON.stringify(backend))
	if not backend.verified_rapier: quit(2);return
	var room:=_room()
	var crab:=_new_crab(room,true)
	_check(crab.legs.size()==3 and crab.stance_joints.size()==3 and crab.joints.size()==3,"six actual joints and three articulated bodies")
	var joint_ok:=true
	for i in 3:
		joint_ok = joint_ok and crab.joints[i].get_node(crab.joints[i].node_a)==crab.legs[i] and crab.stance_joints[i].get_node(crab.stance_joints[i].node_a)==crab.core and crab.stance_joints[i].get_node(crab.stance_joints[i].node_b)==crab.legs[i]
	_check(joint_ok,"wheel axles join arms, stance axes join core")
	var center:=await _phase(crab,"center",crab.stance_target,Vector3.ZERO,360)
	var wide:=await _phase(crab,"wide",-5.0,Vector3.ZERO,420)
	_check(is_zero_approx(crab.stance_target),"low request clamps")
	var middle:=await _phase(crab,"middle",0.5,Vector3.ZERO,420)
	var narrow:=await _phase(crab,"narrow",6.0,Vector3.ZERO,420)
	_check(is_equal_approx(crab.stance_target,1.0),"high request clamps")
	var wide2:=await _phase(crab,"wide restored",0.0,Vector3.ZERO,420)
	_check(narrow.height>middle.height+0.1 and middle.height>wide.height+0.1 and narrow.height>wide.height+0.30,"continuous physical clearance increase")
	_check(narrow.footprints.length()<middle.footprints.length()-0.1 and middle.footprints.length()<wide.footprints.length()-0.1,"continuous footprint decrease")
	_check(absf(wide2.height-wide.height)<0.04 and (wide2.footprints-wide.footprints).length()<0.06,"reversible stance")
	_check(narrow.yaw_mix.length()<wide.yaw_mix.length()-0.3,"mixer uses live yaw lever arm")
	_check(absf(wide.delta.x)<0.16 and absf(narrow.delta.x)<0.16 and absf(narrow.delta.z)<0.16,"stationary adjustment does not translate substantially")
	room.queue_free(); await _ticks(3)
	for target in [0.0,1.0]:
		room=_room()
		crab=_new_crab(room,true)
		# Keep prior optional scalar grip profile paired, not confounded.
		crab.low_scrub=true
		await _phase(crab,"drive settle "+str(target),target,Vector3.ZERO,420)
		var drive:=await _phase(crab,"drive "+str(target),target,crab.radial_pair_rates(Vector3.FORWARD*3.5),150)
		_check(drive.delta.length()>1.0,"actual pair locomotion "+str(target))
		var stop:=await _phase(crab,"stop "+str(target),target,Vector3.ZERO,240)
		_check(stop.speed<0.15,"physical stop "+str(target))
		var reverse:=await _phase(crab,"reverse "+str(target),target,crab.radial_pair_rates(Vector3.BACK*3.5),150)
		_check(reverse.delta.dot(drive.delta)<0,"opposing command reverses displacement "+str(target))
		var yaw:=await _phase(crab,"yaw "+str(target),target,crab.mixer(Vector3.ZERO,1.0),90)
		_check(absf(yaw.yaw_delta)>0.2,"actual yaw response "+str(target))
		room.queue_free(); await _ticks(3)
	room=_room()
	crab=_new_crab(room,false)
	var ctrl_w:=await _phase(crab,"fixed wide request",0.0,Vector3.ZERO,240)
	var ctrl_n:=await _phase(crab,"fixed narrow request",1.0,Vector3.ZERO,240)
	_check(crab.legs.is_empty() and crab.stance_joints.is_empty(),"conventional topology unchanged")
	_check(absf(ctrl_w.height-ctrl_n.height)<0.01 and ctrl_n.footprints==ctrl_w.footprints and ctrl_n.peak_stance_torque==0,"fixed negative cannot alter clearance or lever arm")
	room.queue_free(); await _ticks(3)
	var lab:=Lab.instantiate()
	root.add_child(lab)
	await _ticks(120)
	_check(lab.robot.variable_stance and lab.robot.legs.size()==3,"ordinary lab spawns articulated variant")
	var start_target:float=lab.robot.stance_target
	var key:=InputEventKey.new()
	key.physical_keycode=KEY_X
	key.pressed=true
	Input.parse_input_event(key)
	await _ticks(45)
	key.pressed=false
	Input.parse_input_event(key)
	await _ticks(4)
	_check(lab.robot.stance_target>start_target+0.2,"lab X input raises actual stance request")
	var raised_target:float=lab.robot.stance_target
	key=InputEventKey.new()
	key.physical_keycode=KEY_Z
	key.pressed=true
	Input.parse_input_event(key)
	await _ticks(45)
	key.pressed=false
	Input.parse_input_event(key)
	await _ticks(3)
	_check(lab.robot.stance_target<raised_target-0.2,"lab Z input lowers actual stance request")
	var previous_target:float=lab.robot.stance_target
	lab.robot.set_stance(NAN)
	_check(lab.robot.stance_target==previous_target,"nonfinite stance requests leave last value unchanged")
	key=InputEventKey.new()
	key.physical_keycode=KEY_V
	key.pressed=true
	Input.parse_input_event(key)
	await _ticks(3)
	key.pressed=false
	Input.parse_input_event(key)
	await _ticks(3)
	_check(not lab.robot.variable_stance and lab.robot.legs.is_empty(),"lab V event switches to conventional chassis")
	key=InputEventKey.new()
	key.physical_keycode=KEY_V
	key.pressed=true
	Input.parse_input_event(key)
	await _ticks(3)
	key.pressed=false
	Input.parse_input_event(key)
	await _ticks(3)
	_check(lab.robot.variable_stance and lab.robot.legs.size()==3,"lab V event restores articulated option")
	print("STANCE_RESULT ",JSON.stringify({"checks":checks,"failures":failures}))
	quit(0 if failures.is_empty() else 1)


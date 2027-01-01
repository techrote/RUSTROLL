extends SceneTree
const Crab = preload("res://robot/triwheel_crab.gd")
const Lab = preload("res://core/triwheel_crab_lab.tscn")
const Backend = preload("res://core/backend_probe.gd")
var checks := 0
var failed: Array[String] = []
func _initialize() -> void:
	call_deferred("_run")
func _check(ok: bool,label: String) -> void:
	checks+=1
	print("GEARING ", "PASS " if ok else "FAIL ",label)
	if not ok: failed.append(label)
func _ticks(n: int) -> void:
	for i in n: await physics_frame
func _key(code: Key, down: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = down
	Input.parse_input_event(event)
func _case(geared: bool, articulated := true) -> Dictionary:
	var room := Node3D.new()
	root.add_child(room)
	var floor := StaticBody3D.new()
	room.add_child(floor)
	floor.position.y=-.25
	var col:=CollisionShape3D.new()
	var shape:=BoxShape3D.new()
	shape.size=Vector3(100,.5,100)
	col.shape=shape
	floor.add_child(col)
	var crab:=Crab.new()
	crab.variable_stance=articulated
	crab.stance_gearing=geared
	crab.low_scrub=true
	crab.heading_assist=true
	room.add_child(crab)
	crab.set_stance(0.0)
	crab.set_drive_command(Vector3.ZERO,0)
	await _ticks(420)
	var initial: Dictionary=crab.get_motion_snapshot()
	crab.set_drive_command(Vector3.FORWARD*3.5,0)
	await _ticks(90)
	var first: Dictionary=crab.get_motion_snapshot()
	var wide_path := 0.0
	var late_path := 0.0
	var support := 0
	var min_up := 1.0
	var max_torque := 0.0
	var max_demand := 0.0
	var last:Vector3=first.position
	var narrow_early:=1.0
	var near_end_gear:=1.0
	var transition_position:=Vector3.ZERO
	for i in 360:
		if i==60:
			crab.set_stance(1.0)
			transition_position=last
		await physics_frame
		var s: Dictionary=crab.get_motion_snapshot()
		var step: Vector3=s.position-last
		var dist:=Vector2(step.x,step.z).length()
		if i<60: wide_path+=dist
		if i>=300: late_path+=dist
		if i==61: narrow_early=s.gear_scale
		if i==359: near_end_gear=s.gear_scale
		if s.support_contacts.x>0 and s.support_contacts.y>0 and s.support_contacts.z>0: support+=1
		min_up=minf(min_up,s.upright)
		max_torque=maxf(max_torque,maxf(absf(s.torques.x),maxf(absf(s.torques.y),absf(s.torques.z))))
		max_demand=maxf(max_demand,maxf(absf(s.requested.x),maxf(absf(s.requested.y),absf(s.requested.z))))
		last=s.position
	var final: Dictionary=crab.get_motion_snapshot()
	var during: Vector3=final.position-transition_position
	var result: Dictionary={"geared":geared,"articulated":articulated,"wide_mps":wide_path,"narrow_mps":late_path,"wide_scale":first.gear_scale,"early_scale":narrow_early,"late_scale":near_end_gear,"height_delta":final.position.y-initial.position.y,"min_up":min_up,"support":support,"travel_after_change":Vector2(during.x,during.z).length(),"max_torque":max_torque,"max_demand":max_demand}
	print("GEARING_METRIC ",JSON.stringify(result))
	_check(max_torque<=Crab.MOTOR_LIMIT+.01 and max_demand<=Crab.MAX_RATE+.01,"paired native motor limits retained")
	_check(min_up>.85 and support>300 and result.travel_after_change>.8,"moving stance retains real upright traction")
	if articulated: _check(result.height_delta>.20,"native arms increase chassis height during uninterrupted moving command")
	if not geared or not articulated: _check(first.gear_scale==1.0 and near_end_gear==1.0,"ordinary travel scale untouched")
	else: _check(first.gear_scale>1.25 and narrow_early>1.2 and near_end_gear<.60,"actual posture modulates travel gradually, not instant target")
	# Exclusive spin keeps its original demand; gear only reports applied planar scaling.
	crab.set_drive_command(Vector3.FORWARD*3.5,.5)
	await _ticks(2)
	_check(crab.gear_scale==1.0 and not crab.get_motion_snapshot().curve_active,"exclusive yaw unaffected by unused planar command")
	if geared and articulated:
		crab.curve_drive=true
		var turn_start: Dictionary=crab.get_motion_snapshot()
		crab.set_drive_command(Vector3.FORWARD*3.5,.3)
		await _ticks(120)
		var turn_end: Dictionary=crab.get_motion_snapshot()
		print("GEARING_CURVE ",JSON.stringify({"gear":turn_end.gear_scale,"distance":turn_end.position.distance_to(turn_start.position),"turn":wrapf(turn_end.yaw-turn_start.yaw,-PI,PI),"upright":turn_end.upright}))
		_check(turn_end.curve_active and turn_end.gear_scale<.65 and turn_end.position.distance_to(turn_start.position)>.15 and absf(wrapf(turn_end.yaw-turn_start.yaw,-PI,PI))>.05 and turn_end.upright>.9,"optional curved crawl remains genuine moving yaw")
	crab.set_motor_rates(Vector3(-9,9,0))
	await _ticks(2)
	_check(crab.get_motion_snapshot().requested==Vector3(-9,9,0) and crab.gear_scale==1.0,"diagnostic motor rates unchanged")
	crab.set_drive_command(Vector3.ZERO,0,false)
	await _ticks(2)
	_check(crab.get_motion_snapshot().requested==Vector3.ZERO and crab.get_motion_snapshot().torques==Vector3.ZERO,"no phantom driving on coast")
	room.queue_free()
	await _ticks(3)
	return result
func _run() -> void:
	var backend:=Backend.inspect()
	print("RUSTROLL_BACKEND ",JSON.stringify(backend))
	if not backend.verified_rapier: quit(2);return
	var off:=await _case(false)
	var on:=await _case(true)
	_check(on.wide_mps>off.wide_mps*1.08,"wide geared mode actually travels faster")
	_check(on.narrow_mps<off.narrow_mps*.80 and on.narrow_mps>.1,"narrow geared mode actually crawls")
	var fixed_off:=await _case(false,false)
	var fixed_on:=await _case(true,false)
	_check(absf(fixed_on.wide_mps-fixed_off.wide_mps)<.03 and absf(fixed_on.narrow_mps-fixed_off.narrow_mps)<.03,"fixed mode actual travel invariant")
	var lab:=Lab.instantiate()
	root.add_child(lab)
	await _ticks(120)
	_check(not lab.robot.stance_gearing,"lab ordinary stance gearing off by default")
	_key(KEY_K,true);await _ticks(2);_key(KEY_K,false);await _ticks(2)
	_check(lab.robot.stance_gearing,"K opt-in selected via real lab handler")
	_key(KEY_W,true);await _ticks(30)
	_check(lab.robot.get_motion_snapshot().gear_scale!=1.0,"ordinary W uses geared planar command")
	_key(KEY_W,false);await _ticks(2)
	_key(KEY_V,true);await _ticks(2);_key(KEY_V,false);await _ticks(2)
	_check(not lab.robot.variable_stance and lab.robot.stance_gearing,"fixed spawn keeps preference but does not apply")
	_key(KEY_K,true);await _ticks(2);_key(KEY_K,false);await _ticks(2)
	_check(not lab.robot.stance_gearing,"K opts out")
	print("GEARING_RESULT ",JSON.stringify({"checks":checks,"failed":failed}))
	quit(0 if failed.is_empty() else 1)

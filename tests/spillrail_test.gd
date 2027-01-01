extends SceneTree
const Robot = preload("res://robot/roll_robot.tscn")
const Yard = preload("res://districts/dismantling_yard.tscn")
const Backend = preload("res://core/backend_probe.gd")
var yard: Node3D
var robot: Node3D
var contacts := {}
var checks := 0
var failures: Array[String] = []
var actual_grind_ticks := 0
var peak_speed := 0.0

func _initialize() -> void:
	call_deferred("_run")
func _check(ok: bool,label: String) -> void:
	checks+=1
	print("SPILLRAIL ","PASS " if ok else "FAIL ",label)
	if not ok:
		failures.append(label)
func _sample() -> void:
	for b in robot.wheel.get_colliding_bodies():
		if str(b.name).begins_with("spillrail_") or str(b.name) in ["rustwash_perch","rustwash_turn"]:
			contacts[b.name]=contacts.get(b.name,0)+1
	if robot.grinding and robot.grind_surface=="yard_spillrail_main":
		actual_grind_ticks+=1
	peak_speed=maxf(peak_speed,robot.wheel.linear_velocity.length())
func _wait(n: int) -> void:
	for i in n:
		await physics_frame
		_sample()
func _go(target: Vector2, limit: int, tolerance := .7) -> bool:
	for i in limit:
		await physics_frame
		_sample()
		var p: Vector3=robot.wheel.global_position
		var d := target-Vector2(p.x,p.z)
		if d.length()<tolerance:
			return true
		var e := wrapf(atan2(d.x,-d.y)-atan2(robot.heading.x,-robot.heading.z),-PI,PI)
		robot.set_drive_input((.25 if d.length()<3 else .48)*maxf(0.0,cos(e)),clampf(e*1.8,-1,1),0,false,absf(e)>.70 or robot.wheel.linear_velocity.length() > (1.2 if d.length()<3 else 3.0))
		if robot.recoveries>0:
			return false
	return false
func _turn(target: Vector2) -> void:
	robot.set_drive_input(0,0,0,false,true)
	await _wait(90)
	for i in 400:
		await physics_frame
		_sample()
		var p: Vector3=robot.wheel.global_position
		var d := target-Vector2(p.x,p.z)
		var e := wrapf(atan2(d.x,-d.y)-atan2(robot.heading.x,-robot.heading.z),-PI,PI)
		robot.set_drive_input(0,clampf(e*1.8,-1,1),0,false,true)
		if absf(e)<.03:
			break
	robot.set_drive_input(0,0,0,false,true)
	await _wait(40)
func _run() -> void:
	var backend:=Backend.inspect()
	if not backend.verified_rapier and not "--reference-only" in OS.get_cmdline_user_args():
		quit(2)
		return
	print("SPILLRAIL_BACKEND ",JSON.stringify(backend))
	var exit_wanted: bool = "--exit" in OS.get_cmdline_user_args()
	yard=Yard.instantiate()
	root.add_child(yard)
	robot=Robot.instantiate()
	var entry_only := "--entry" in OS.get_cmdline_user_args()
	robot.position=Vector3(47,3.65,-49.5) if entry_only else Vector3(59,3.65,-49)
	robot.rotation.y=-PI/2 if entry_only else PI
	root.add_child(robot)
	robot.set_drive_input(0,0,0,false,true)
	await _wait(90)
	if entry_only:
		var approach := await _go(Vector2(55.7,-49.5),1300,.40)
		_check(approach and contacts.get("rustwash_perch",0)>20 and contacts.get("spillrail_perch_link",0)>50 and robot.grounded,"existing perch physically connects to new launch platform")
		if approach:
			print("ENTRY_PRETURN ",robot.wheel.global_position," ",robot.heading)
			await _turn(Vector2(59,-39))
			print("ENTRY_POSTTURN ",robot.wheel.global_position," ",robot.heading)
			var rail_ok := false
			var consecutive := 0
			for i in 1200:
				await physics_frame
				_sample()
				var p: Vector3=robot.wheel.global_position
				robot.set_slide_input(p.z > -44.5)
				var d := Vector2(59,-38)-Vector2(p.x,p.z)
				var e := wrapf(atan2(d.x,-d.y)-atan2(robot.heading.x,-robot.heading.z),-PI,PI)
				robot.set_drive_input(.4*maxf(0.0,cos(e)),clampf(e*1.8,-1,1),0,false,absf(e)>.70 or robot.wheel.linear_velocity.length()>2.7)
				if robot.grounded and yard.surfaces.spillrail_feed.body in robot.wheel.get_colliding_bodies() and absf(p.x-59)<.95:
					consecutive+=1
				else:
					consecutive=0
				if consecutive>=30:
					rail_ok=true
					break
			print("SPILLRAIL_ENTRY_END ",robot.wheel.global_position," consecutive=",consecutive)
			_check(rail_ok and contacts.get("spillrail_launch",0)>30 and robot.recoveries==0,"real turning pad feeds actual grounded rail")
		print("SPILLRAIL_ENTRY_RESULT ",JSON.stringify({"checks":checks,"failures":failures,"contacts":contacts,"reference_only":not backend.verified_rapier}))
		quit(0 if failures.is_empty() else 1)
		return
	robot.set_drive_input(1,0,0,false,false)
	for i in 600:
		await physics_frame
		_sample()
		if robot.wheel.global_position.z>-41.8:
			break
		if robot.recoveries>0:
			break
	var entry: Vector3=robot.wheel.global_position
	print("SPILLRAIL_ENTRY ",entry," ",robot.get_motion_snapshot())
	_check(contacts.get("spillrail_launch",0)>50 and contacts.get("spillrail_feed",0)>4 and robot.grounded,"ordinary approach reaches actual narrow rail")
	robot.set_slide_input(true)
	for i in 300:
		await physics_frame
		_sample()
		if robot.wheel.global_position.z>-35.2:
			break
	var depart: Vector3=robot.wheel.global_position
	var initial_grind:=actual_grind_ticks
	_check(initial_grind>20 and robot.grinding and contacts.get("spillrail_main",0)>8,"genuine top-face native rail grind before choice")
	robot.set_drive_input(0,0,-1 if exit_wanted else 0,false,false)
	var air_ticks:=0
	var exit_force_peak:=0.0
	for i in 275:
		await physics_frame
		_sample()
		if robot.wheel.get_contact_count()==0:
			air_ticks+=1
		exit_force_peak=maxf(exit_force_peak,absf(robot.grind_exit_force))
		if exit_wanted and contacts.get("spillrail_receiver",0)>12:
			break
		if not exit_wanted and contacts.get("spillrail_runout",0)>12:
			break
	var choice: Vector3=robot.wheel.global_position
	print("SPILLRAIL_CHOICE ",JSON.stringify({"exit":exit_wanted,"start":str(depart),"end":str(choice),"air":air_ticks,"force":exit_force_peak,"contact":contacts,"grind_ticks":actual_grind_ticks}))
	if exit_wanted:
		_check(air_ticks>0 and contacts.get("spillrail_receiver",0)>12 and choice.x>60.2 and choice.y<depart.y-.5 and exit_force_peak>20 and not robot.grinding,"deliberate contact exit falls onto real separate lower deck")
	else:
		_check(contacts.get("spillrail_receiver",0)==0 and contacts.get("spillrail_runout",0)>12 and exit_force_peak==0.0,"neutral stays on rail into continuous runout")
	robot.set_slide_input(false)
	robot.set_drive_input(0,0,0,false,true)
	await _wait(60)
	var merge_ok := await _go(Vector2(63.3 if exit_wanted else 59,-7),1500,.85)
	_check(merge_ok and contacts.get("spillrail_merge",0)>10 and robot.grounded,"chosen physical road reaches shared merge")
	if merge_ok:
		var home_ok := await _go(Vector2(61,4.5),1000,.60)
		_check(home_ok and contacts.get("spillrail_return",0)>40 and robot.grounded and robot.recoveries==0,"common descent returns to grade without recovery")
		if home_ok:
			# Carry a rolling arc across the broad new terrace instead of pivoting.
			print("SPILLRAIL_HOME_ENTRY ", robot.get_motion_snapshot())
			robot.set_drive_input(0,0,0,false,true)
			await _wait(90)
			var before_up: float = robot.get_motion_snapshot().upright
			var peak_right := 0.0
			# The matched native negative keeps the same fallen chassis, pad, and
			# tick horizon, but never commands Y. It must not magically stand.
			var refuse_right := "--no-righting" in OS.get_cmdline_user_args()
			robot.set_righting_input(not refuse_right)
			for i in 240:
				await physics_frame
				_sample()
				peak_right = maxf(peak_right,robot.last_righting_torque.length())
			robot.set_righting_input(false)
			var after_up: float = robot.get_motion_snapshot().upright
			print("SPILLRAIL_RIGHTING ", before_up, " -> ", after_up, " torque ", peak_right)
			if refuse_right:
				_check(before_up < .5 and after_up < .5 and peak_right == 0.0 and robot.recoveries==0,"matched native no-Y case stays fallen; no hidden stand-up")
				print("SPILLRAIL_NEGATIVE_RESULT ",JSON.stringify({"checks":checks,"failures":failures,"before_up":before_up,"after_up":after_up,"peak_right":peak_right}))
				quit(0 if failures.is_empty() else 1)
				return
			_check(after_up > .90 and robot.grounded and robot.recoveries==0 and (before_up >= .70 or peak_right > 20.0),"grade terrace permits ordinary contact-gated self-righting without reset")
			var arc_a := await _go(Vector2(61,8.7),800,.75)
			print("SPILLRAIL_HOME_ARC_A ", robot.get_motion_snapshot())
			var arc_b := await _go(Vector2(56.8,9.0),1200,.85)
			print("SPILLRAIL_HOME_ARC_B ", robot.get_motion_snapshot())
			var arc_c := await _go(Vector2(52.7,6.0),1200,.85)
			var old_ok := await _go(Vector2(48,4),1600,.75)
			_check(arc_a and arc_b and arc_c,"moving turn through widened terrace")
			_check(old_ok and contacts.get("spillrail_home",0)>40 and contacts.get("rustwash_turn",0)>5 and robot.grounded,"physical home link rejoins existing Rustwash turn")
	_check(robot.recoveries==0,"no explicit resets or pose-driven completion")
	print("SPILLRAIL_FINISH ",robot.wheel.global_position)
	print("SPILLRAIL_RESULT ",JSON.stringify({"checks":checks,"failures":failures,"contacts":contacts,"peak_m_s":peak_speed,"reference_only":not backend.verified_rapier}))
	quit(0 if failures.is_empty() else 1)

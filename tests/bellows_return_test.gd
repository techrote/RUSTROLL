extends SceneTree
## Old west terrace -> physical equalizer crest/dip -> old home platform.
const Backend=preload("res://core/backend_probe.gd")
const Yard=preload("res://districts/dismantling_yard.tscn")
const Robot=preload("res://robot/roll_robot.tscn")
var yard:Node3D
var robot:Node3D
var contacts:Dictionary={}
var checks:=0
var failures:Array[String]=[]
var peak_y:=-INF
var low_after_crown:=INF
var crown_seen:=false
var min_upright:=1.0

func _initialize()->void:
	call_deferred("_run")
func _check(ok:bool,label:String)->void:
	checks+=1
	print("BELLOWS ","PASS " if ok else "FAIL ",label)
	if not ok: failures.append(label)
func _sample()->void:
	for b in robot.wheel.get_colliding_bodies():
		contacts[b.name]=contacts.get(b.name,0)+1
		if b.name=="bellows_crown": crown_seen=true
	var p:Vector3=robot.wheel.global_position
	peak_y=maxf(peak_y,p.y)
	if crown_seen and p.z<13.0: low_after_crown=minf(low_after_crown,p.y)
	min_upright=minf(min_upright,robot.get_motion_snapshot().upright)
func _wait(n:int)->void:
	for i in n:
		await physics_frame
		_sample()
func _run()->void:
	var backend:=Backend.inspect()
	print("BELLOWS_BACKEND ",JSON.stringify(backend))
	if not backend.verified_rapier: quit(2);return
	yard=Yard.instantiate()
	root.add_child(yard)
	var absent:bool="--absent" in OS.get_cmdline_user_args()
	var catch_route:bool="--catch" in OS.get_cmdline_user_args()
	_check(is_instance_valid(yard.get_node_or_null("BellowsEntryBoard")) and is_instance_valid(yard.get_node_or_null("BellowsExitBoard")),"both connected route mouths have authored direction boards")
	if absent:
		for k in ["bellows_apron","bellows_climb","bellows_crown","bellows_dip","bellows_escape"]:
			yard.surfaces[k].body.collision_layer=0
	robot=Robot.instantiate()
	robot.position=Vector3(-25.1,-.67,19.5) if catch_route else Vector3(-18,1.0,26.0)
	root.add_child(robot)
	yard.bind_player(robot.core)
	robot.set_drive_input(0,0,0,false,true)
	await _wait(100)
	if catch_route:
		_check(robot.grounded and contacts.get("bellows_catch",0)>30 and robot.recoveries==0,"actual lower catch supports restart-free driving")
	else:
		_check(robot.grounded and contacts.get("shutter_outer_turn",0)>30 and robot.recoveries==0,"starts on old physical shutter terrace")
	var start:Vector3=robot.wheel.global_position
	for i in 1800:
		await physics_frame
		_sample()
		var p:Vector3=robot.wheel.global_position
		if p.z<5.0 or robot.recoveries>0 or (absent and contacts.get("bellows_catch",0)>40): break
		var d:=Vector2((-25.1 if catch_route else -18.0)-p.x,4.0-p.z)
		var e:=wrapf(atan2(d.x,-d.y)-atan2(robot.heading.x,-robot.heading.z),-PI,PI)
		var throttle:=.63 if catch_route else .47
		if p.z<8.0 and not catch_route: throttle=.30
		robot.set_drive_input(throttle*maxf(0,cos(e)),clampf(e*1.5,-1,1),0,false,absf(e)>.7 or robot.wheel.linear_velocity.length()>2.6)
	robot.set_drive_input(0,0,0,false,true)
	await _wait(60)
	var finish:Vector3=robot.wheel.global_position
	if catch_route:
		_check(contacts.get("bellows_catch_rise",0)>30 and contacts.get("gallery_north_turn",0)>20 and finish.z<6 and robot.grounded and robot.recoveries==0,"actual lower catch ramp reconnects to original gallery")
	elif absent:
		_check(not crown_seen and contacts.get("bellows_climb",0)==0 and contacts.get("bellows_dip",0)==0,"disabled actual road receives no wheel support")
		_check(contacts.get("bellows_catch",0)>40 and finish.y<-.5 and robot.recoveries==0 and contacts.get("gallery_home_link",0)==0,"without road actual lower catch receives wheel, no through passage")
	else:
		_check(contacts.get("bellows_apron",0)>10 and contacts.get("bellows_climb",0)>30 and contacts.get("bellows_crown",0)>10,"actual wheel traverses apron, rising grade and crown")
		_check(contacts.get("bellows_dip",0)>30 and contacts.get("bellows_escape",0)>10,"actual wheel crosses descent and lower escape grade")
		_check(peak_y>start.y+.55 and low_after_crown<start.y-.20,"measured vertical change covers crest and depressed trough")
		_check(finish.z<6.0 and contacts.get("gallery_home_link",0)>30 and robot.grounded and robot.recoveries==0,"same grounded robot reaches old gallery without recovery")
	print("BELLOWS_RESULT ",JSON.stringify({"checks":checks,"failures":failures,"absent":absent,"catch_route":catch_route,"start":str(start),"end":str(finish),"peak_y":peak_y,"low_after_crown":low_after_crown if is_finite(low_after_crown) else null,"min_upright":min_upright,"contacts":contacts,"recoveries":robot.recoveries}))
	quit(0 if failures.is_empty() else 1)

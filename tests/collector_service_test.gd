extends SceneTree
const Backend = preload("res://core/backend_probe.gd")
const Yard = preload("res://districts/dismantling_yard.tscn")
const Robot = preload("res://robot/roll_robot.tscn")
const Progress = preload("res://progression/yard_progression.gd")
const Store = preload("res://save/progression_store.gd")
var robot: Node3D
var yard: Node3D
var hits: Dictionary = {}
var checks := 0
var failures := 0
var progress: Node
var last_stage := -1
var max_spans := 0
var veto_fired := false
func _initialize() -> void:
	call_deferred("_run")
func _check(ok:bool,label:String)->void:
	checks+=1
	if not ok: failures+=1
	print("BANKED ", "PASS " if ok else "FAIL ",label)
func _sample()->void:
	if is_instance_valid(progress):
		max_spans = maxi(max_spans, progress._collector.next_span)
		if progress._collector.stage != last_stage:
			last_stage = progress._collector.stage
			print("COLLECTOR_STAGE ", last_stage, " spans ", progress._collector.next_span, " wheel ", robot.wheel.global_position)
	for b in robot.wheel.get_colliding_bodies():
		hits[b.name]=hits.get(b.name,0)+1
func _wait(n:int)->void:
	for i in n:
		await physics_frame
		_sample()
func _go(target: Vector2,limit:int,tolerance:=.8)->bool:
	for i in limit:
		await physics_frame
		_sample()
		var p:Vector3 = robot.wheel.global_position
		var d:=target-Vector2(p.x,p.z)
		if d.length() < tolerance:
			robot.set_drive_input(0,0,0,false,true)
			print("BANKED WAYPOINT ",target," ",p)
			return true
		if robot.recoveries>0 or p.y < -2.4: break
		var e:=wrapf(atan2(d.x,-d.y)-atan2(robot.heading.x,-robot.heading.z),-PI,PI)
		var slow:=d.length()<2.4
		robot.set_drive_input((.24 if slow else .48)*maxf(0.,cos(e)),clampf(e*1.8,-1,1),0,false,absf(e)>.68 or robot.wheel.linear_velocity.length()>(1.15 if slow else 2.5))
	robot.set_drive_input(0,0,0,false,true)
	print("BANKED TIMEOUT ",target," ",robot.wheel.global_position)
	return false
func _run()->void:
	var backend := Backend.inspect()
	print("BANKED_BACKEND ",JSON.stringify(backend))
	if not backend.verified_rapier:
		quit(2)
		return
	yard=Yard.instantiate()
	root.add_child(yard)
	var absent:bool="--absent" in OS.get_cmdline_user_args()
	var unearned:bool="--unearned" in OS.get_cmdline_user_args()
	var fail_write:bool="--fail-write" in OS.get_cmdline_user_args()
	var midway_only:bool="--midway-only" in OS.get_cmdline_user_args()
	var veto:bool="--veto" in OS.get_cmdline_user_args()
	if absent: yard.banked_link.queue_free()
	robot=Robot.instantiate()
	robot.position=Vector3(69.5,2.8,27)
	robot.rotation.y=-PI/2.
	root.add_child(robot)
	yard.bind_player(robot.core)
	var save_path := "user://rustroll-collector-%d-%d.json" % [OS.get_process_id(), Time.get_ticks_usec()]
	var ledger:=Store.fresh()
	ledger.balance=70
	ledger.summit_earned=true
	ledger.completed={"west":1}
	ledger.bests={"west:100":55}
	ledger.unlocks.append(Store.SCRAP_SERVICE_ID)
	if not unearned: ledger.unlocks.append(Store.RECLAIMER_SERVICE_ID)
	_check(Store.write(save_path,ledger)==OK,"exact prior durable certificate fixture")
	progress=Progress.new()
	root.add_child(progress)
	_check(progress.bind(yard,robot,save_path),"ordinary progression bind")
	if fail_write: progress.save_path=save_path+"/not-a-directory"
	if veto:
		robot.motion_sample.connect(func(_snapshot: Dictionary):
			if not veto_fired and progress._collector.finish_frame == Engine.get_physics_frames():
				veto_fired=true
				robot.spawn_at(robot.spawn_pose))
	robot.set_drive_input(0,0,0,false,true)
	await _wait(90)
	_check(robot.grounded and robot.recoveries==0 and hits.get("countergrade_crest",0)>10,"native original crest support")
	_check(progress.data.balance==70 and Store.COLLECTOR_SERVICE_ID not in progress.data.unlocks,"idle cannot award")
	var wp := [Vector2(76,27),Vector2(80,28),Vector2(83.2,30.6),Vector2(85.4,34.6),Vector2(86,39),Vector2(87,43.6),Vector2(88,48.1),Vector2(88.1,51.8),Vector2(87.7,54.8),Vector2(85.5,57),Vector2(82.9,57)]
	var traversed:=0
	for i in wp.size():
		if not await _go(wp[i],1000,.95): break
		traversed+=1
		if midway_only and traversed==5: break
	if absent:
		_check(traversed<3 and not hits.has("BankedSpan01"),"same original crest input cannot cross missing road")
	elif midway_only:
		_check(traversed==5 and max_spans>0 and max_spans<11,"genuine partial crossing cannot award")
	else:
		var count:=0
		for b in hits:
			if String(b).begins_with("BankedSpan"): count+=1
		_check(traversed==wp.size(),"continuous banked transition through every waypoint")
		_check(count>=8,"actual wheel support from distinct native banked collision spans")
		await _wait(45)
		var arrival:Vector3=robot.wheel.global_position
		_check(arrival.x>74.5 and arrival.x<84.1 and arrival.z>54.0 and arrival.z<60.0 and hits.get("reclaimer_return_turn",0)>10,"road reaches original physical Reclaimer catch")
		var before:float=robot.get_motion_snapshot().upright
		robot.set_righting_input(true)
		await _wait(240)
		robot.set_righting_input(false)
		print("BANKED RIGHTING ",before," -> ",robot.get_motion_snapshot().upright)
		var next_motion:=await _go(Vector2(79.0,57.0),1000)
		if veto:
			_check(veto_fired and robot.recoveries>0 and not next_motion,"actual recovery on matching physical finish sample vetoes credit")
		else:
			_check(next_motion,"ordinary righting and drive move onward on original catch")
			_check(robot.grounded and robot.recoveries==0,"whole crosslink without recovery")
	print("BANKED_METRIC ",JSON.stringify({"traversed":traversed,"contacts":hits,"end":str(robot.wheel.global_position),"recoveries":robot.recoveries}))
	await _wait(10)
	var eligible := not absent and not unearned and not midway_only and not veto
	if fail_write:
		_check(progress._collector_held and progress.data.balance==70 and Store.COLLECTOR_SERVICE_ID not in Store.read(save_path).data.unlocks,"failed commit preserves durable balance and holds exact crossing")
		progress.save_path=save_path
		_check(progress._retry_collector(),"durable retry without replaying crossing")
	var wanted:=90 if eligible else 70
	_check(progress.data.balance==wanted and (Store.COLLECTOR_SERVICE_ID in progress.data.unlocks)==eligible,"exact once-only route credit")
	_check(Store.read(save_path).ok and Store.read(save_path).data==progress.data,"durable reopen equals runtime ledger")
	_check(not progress._retry_collector() and progress.data.balance==wanted,"duplicate retry is refused")
	if eligible:
		_check(max_spans==11,"all 11 real section identities consumed")
		_check("Collector route: certified" in progress.display_text(),"actual HUD shows certification")
		var forged:Dictionary=progress.data.duplicate(true)
		forged.unlocks.erase(Store.RECLAIMER_SERVICE_ID)
		_check(Store.write(save_path,forged)!=OK and Store.read(save_path).data==progress.data,"forged reward without prerequisite refuses")
	progress.salvage.free()
	progress.free()
	progress=Progress.new()
	root.add_child(progress)
	_check(progress.bind(yard,robot,save_path) and progress.data.balance==wanted and (Store.COLLECTOR_SERVICE_ID in progress.data.unlocks)==eligible and not progress._collector_held,"new session restores once-only certificate")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path+".salvage.json"))
	print("COLLECTOR_RESULT ",checks-failures,"/",checks)
	quit(1 if failures else 0)

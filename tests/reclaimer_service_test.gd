extends SceneTree
const Backend=preload("res://core/backend_probe.gd")
const Yard=preload("res://districts/dismantling_yard.tscn")
const Robot=preload("res://robot/roll_robot.tscn")
const Progress=preload("res://progression/yard_progression.gd")
const Store=preload("res://save/progression_store.gd")
var progress: Node
var save_path: String
var yard: Node3D
var robot: Node3D
var drum: RigidBody3D
var checks:=0
var failures:=0
var touches:=0
var peak_spin:=0.0
var last_stage := -1
var surfaces:={}
func _initialize()->void:
	call_deferred("_run")
func _check(ok:bool,label:String)->void:
	checks+=1
	if not ok: failures+=1
	print("ROLLER ", "PASS " if ok else "FAIL ", label)
func _sample()->void:
	if is_instance_valid(progress) and progress._reclaimer.stage != last_stage:
		last_stage=progress._reclaimer.stage
		print("STAGE ",last_stage," pushed ",progress._reclaimer.pushed_m," spin ",progress._reclaimer.peak_spin," drum ",drum.position," contacts ",drum.get_colliding_bodies().map(func(x):return x.name))
	for b in robot.wheel.get_colliding_bodies():
		surfaces[b.name]=surfaces.get(b.name,0)+1
		if b==drum: touches+=1
	peak_spin=maxf(peak_spin,drum.angular_velocity.length())
func _wait(n:int)->void:
	for i in n:
		await physics_frame
		_sample()
func _go(target:Vector2,limit:int)->bool:
	for i in limit:
		await physics_frame
		_sample()
		var p:Vector3=robot.wheel.global_position
		var d:=target-Vector2(p.x,p.z)
		if d.length()<.8:
			robot.set_drive_input(0,0,0,false,true)
			print("ROLLER_WAYPOINT ",target," ",p)
			return true
		if robot.recoveries>0: break
		var e:=wrapf(atan2(d.x,-d.y)-atan2(robot.heading.x,-robot.heading.z),-PI,PI)
		var slow:=d.length()<3.
		robot.set_drive_input((.26 if slow else .48)*maxf(0,cos(e)),clampf(e*1.8,-1,1),0,false,absf(e)>.70 or robot.wheel.linear_velocity.length()>(1.2 if slow else 2.6))
	robot.set_drive_input(0,0,0,false,true)
	print("ROLLER_TIMEOUT ",target," ",robot.wheel.global_position)
	return false

func _run()->void:
	var be:=Backend.inspect()
	print("ROLLER_BACKEND ", JSON.stringify(be))
	if not be.verified_rapier: quit(2); return
	yard=Yard.instantiate()
	root.add_child(yard)
	drum=yard.reclaimer_drum
	robot=Robot.instantiate()
	robot.position=Vector3(54.5,1.0,63)
	robot.rotation.y=-PI/2.
	root.add_child(robot)
	yard.bind_player(robot.core)
	var args := OS.get_cmdline_user_args()
	var frozen:bool="--frozen" in args
	var unearned:bool="--unearned" in args
	var fail_write:bool="--fail-write" in args
	save_path="user://rustroll-reclaimer-service-%d-%d.json" % [OS.get_process_id(), Time.get_ticks_usec()]
	var ledger:=Store.fresh()
	ledger.balance=55
	ledger.summit_earned=true
	ledger.completed={"west":1}
	ledger.bests={"west:100":55}
	if not unearned:
		ledger.unlocks.append(Store.SCRAP_SERVICE_ID)
	_check(Store.write(save_path,ledger)==OK,"prior durable descent fixture; prior service only when eligible")
	progress=Progress.new()
	root.add_child(progress)
	_check(progress.bind(yard,robot,save_path),"ordinary progression bind")
	_check(progress.data.balance==55 and (Store.SCRAP_SERVICE_ID in progress.data.unlocks)==(not unearned),"exact starting bank and prerequisite")
	if frozen: drum.freeze=true
	robot.set_drive_input(0,0,0,false,true)
	await _wait(120)
	_check(absf(drum.position.x-59.)<.1 and robot.grounded,"idle drum remains on physical flat staging floor")
	_check(progress.data.balance==55,"idle cannot award")
	robot.set_drive_input(.6,0,0,false,false)
	for i in 600:
		await physics_frame
		_sample()
		if drum.position.x>64.0: break
	robot.set_drive_input(0,0,0,false,true)
	await _wait(500)
	print("ROLLER_METRIC ",JSON.stringify({"drum":str(drum.position),"wheel":str(robot.wheel.global_position),"contacts":touches,"spin":peak_spin,"recoveries":robot.recoveries,"surfaces":surfaces}))
	if frozen:
		_check(absf(drum.position.x-59.)<.1 and touches>0 and robot.wheel.global_position.x<58.1,"frozen drum blocks the same drive input")
	else:
		_check(touches>0 and peak_spin>1.0,"wheel contact rotates the actual unrestrained drum")
		_check(drum.position.x>74. and drum.position.y<-.65,"drum rolls into lower catch after releasing drive")
		_check(robot.recoveries==0,"no recovery during push")
		var corner:=await _go(Vector2(79,56),1400)
		var climb:=await _go(Vector2(59,56),2100)
		if fail_write:
			progress.save_path=save_path+"/not-a-directory"
		var join:=await _go(Vector2(46,56),1700)
		await _wait(10)
		print("SERVICE_STATE ",JSON.stringify({"stage":progress._reclaimer.stage,"held":progress._reclaimer_held,"pushed":progress._reclaimer.pushed_m,"spin":progress._reclaimer.peak_spin,"text":progress._reclaimer.description(),"balance":progress.data.balance,"drum_contacts":drum.get_colliding_bodies().map(func(x):return x.name)}))
		if fail_write:
			_check(progress._reclaimer_held and progress.data.balance==55 and Store.RECLAIMER_SERVICE_ID not in Store.read(save_path).data.unlocks,"failed save preserves bank and holds physical receipt")
			progress.save_path=save_path
			_check(progress._retry_reclaimer(),"retry durably publishes existing receipt once")
		_check(corner and climb and join and surfaces.get("reclaimer_return",0)>10 and surfaces.get("scrap_court_exit",0)>5 and robot.recoveries==0,"same robot climbs return road to existing court")
	var eligible := not frozen and not unearned
	var wanted := 70 if eligible else 55
	_check(progress.data.balance==wanted,"exact bank consequence")
	_check((Store.RECLAIMER_SERVICE_ID in progress.data.unlocks)==eligible,"exact single certification")
	_check(Store.read(save_path).ok and Store.read(save_path).data==progress.data,"ordinary save reopens same ledger")
	_check(not progress._retry_reclaimer() and progress.data.balance==wanted,"retry cannot duplicate an already settled reward")
	if eligible:
		_check("Reclaimer service: certified" in progress.display_text(),"visible service certification in actual HUD text")
		var forged=progress.data.duplicate(true)
		forged.unlocks.erase(Store.SCRAP_SERVICE_ID)
		_check(Store.write(save_path,forged)!=OK and Store.read(save_path).data==progress.data,"reclaimer without first service prerequisite fails closed")
	progress.salvage.free()
	progress.free()
	progress=Progress.new()
	root.add_child(progress)
	_check(progress.bind(yard,robot,save_path) and progress.data.balance==wanted and (Store.RECLAIMER_SERVICE_ID in progress.data.unlocks)==eligible and not progress._reclaimer_held,"new progression session reopens exact persisted result without pending award")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path+".salvage.json"))
	print("ROLLER_RESULT ",checks-failures,"/",checks)
	quit(1 if failures else 0)

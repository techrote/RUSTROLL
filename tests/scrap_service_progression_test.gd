extends SceneTree
const Backend = preload("res://core/backend_probe.gd")
const Yard = preload("res://districts/dismantling_yard.tscn")
const Robot = preload("res://robot/roll_robot.tscn")
const Progress = preload("res://progression/yard_progression.gd")
const Store = preload("res://save/progression_store.gd")
var progress: Node
var path: String
var original: Dictionary
var robot: Node3D
var yard: Node3D
var shuttle: Node3D
var contacts := {}
var ticks_contact := 0
var failures: Array[String] = []
var checks := 0
var max_drift := 0.0
func _initialize() -> void:
	call_deferred("_run")
func _check(ok: bool, label: String) -> void:
	checks+=1
	print("SHUTTLE ", "PASS " if ok else "FAIL ",label)
	if not ok:
		failures.append(label)
func _sample() -> void:
	for b in robot.wheel.get_colliding_bodies():
		contacts[b.name]=contacts.get(b.name,0)+1
		if b==shuttle.cart:
			ticks_contact+=1
	max_drift=maxf(max_drift,Vector2(shuttle.cart.position.y-.70,shuttle.cart.position.z).length())
func _wait(n: int) -> void:
	for i in n:
		await physics_frame
		_sample()
func _go(target: Vector2, limit: int, tolerance := .7) -> bool:
	var starting_recoveries: int=robot.recoveries
	for i in limit:
		await physics_frame
		_sample()
		var p: Vector3=robot.wheel.global_position
		var d := target-Vector2(p.x,p.z)
		if d.length()<tolerance:
			robot.set_drive_input(0,0,0,false,true)
			print("SHUTTLE_WAYPOINT ",target," ",p)
			return true
		if robot.recoveries>starting_recoveries:
			break
		var e:=wrapf(atan2(d.x,-d.y)-atan2(robot.heading.x,-robot.heading.z),-PI,PI)
		var slow:=d.length()<3
		robot.set_drive_input((.26 if slow else .48)*maxf(0,cos(e)),clampf(e*1.8,-1,1),0,false,absf(e)>.70 or robot.wheel.linear_velocity.length()>(1.2 if slow else 2.6))
	robot.set_drive_input(0,0,0,false,true)
	print("SHUTTLE_TIMEOUT ",target," ",robot.wheel.global_position)
	return false
func _run() -> void:
	var backend:=Backend.inspect()
	print("SHUTTLE_BACKEND ",JSON.stringify(backend))
	if not backend.verified_rapier:
		quit(2)
		return
	yard=Yard.instantiate()
	root.add_child(yard)
	shuttle=yard.scrap_shuttle
	robot=Robot.instantiate()
	var frozen := "--frozen" in OS.get_cmdline_user_args()
	var no_bank := "--no-bank" in OS.get_cmdline_user_args()
	var recovery := "--recover" in OS.get_cmdline_user_args()
	robot.position=Vector3(39.0,1.0,48.5)
	robot.rotation.y=-PI/2.0
	root.add_child(robot)
	yard.bind_player(robot.core)
	path="user://rustroll-scrap-service-%d-%d.json" % [OS.get_process_id(),Time.get_ticks_usec()]
	# Explicit prior-bank fixture: this test qualifies the new actual service,
	# not another unchanged ascent/descent acceptance replay.
	original=Store.fresh()
	if not no_bank:
		original.summit_earned=true
		original.completed.west=1
		original.balance=55
		original.bests["west:100"]=55
	_check(Store.write(path, original)==OK,"prior ledger fixture saved")
	progress=Progress.new()
	root.add_child(progress)
	_check(progress.bind(yard,robot,path),"actual progression bound")
	if frozen:
		shuttle.cart.freeze=true
	robot.set_drive_input(0,0,0,false,true)
	await _wait(90)
	_check(absf(shuttle.displacement())<.01 and robot.grounded,"settled stationary native guide")
	robot.set_drive_input(.5,0,0,false,false)
	for i in 340:
		await physics_frame
		_sample()
		if shuttle.displacement()>4.3:
			break
	robot.set_drive_input(0,0,0,false,true)
	await _wait(100)
	print("SHUTTLE_PUSH ",JSON.stringify({"x":shuttle.displacement(),"drift":max_drift,"wheel":str(robot.wheel.global_position),"ticks_contact":ticks_contact,"recoveries":robot.recoveries}))
	if frozen:
		_check(absf(shuttle.displacement())<.01 and ticks_contact>0 and robot.wheel.global_position.x<43.6,"frozen matched cart physically stops the wheel")
	else:
		_check(shuttle.displacement()>4.0 and shuttle.displacement()<5.15 and ticks_contact>0 and max_drift<.06,"contact shifts guided native stock without vertical or longitudinal drift")
		_check(not progress._service_held and progress.data==original,"moving stock alone cannot award points")
		if recovery:
			robot.spawn_at(Transform3D(Basis(Vector3.UP,-PI/2.0),Vector3(48.0,1.0,48.5)))
			await _wait(100)
			_check(progress._scrap_service.stage==0,"recovery vetoes prior push")
		if not no_bank and not recovery:
			_check(progress._scrap_service.stage==1,"actual player contact credited clearance")
			progress.save_path="user://nonexistent-scrap-service-%d/failed.json" % OS.get_process_id()
		var cross:=await _go(Vector2(46,54.5),1000,.8)
		_check(cross and contacts.get("scrap_court_exit",0)>5,"same driven robot accesses exit after lateral push")
		var link:=await _go(Vector2(46,63),1100,.8)
		var turn:=await _go(Vector2(32,63),1400,.8)
		var old:=await _go(Vector2(32,39),2100,.8)
		_check(link and turn and old and contacts.get("scrap_return_link",0)>10 and contacts.get("scrap_return",0)>10,"physical return road reaches old weighbridge service pad")
		_check(robot.recoveries==(1 if recovery else 0) and robot.grounded,"grounded return with expected recovery count")
		await _wait(10)
		if not no_bank and not recovery:
			_check(progress._service_held and progress.data==original and Store.read(path).data==original,"failed atomic reward retains valid prior ledger")
			_check(progress.display_text().contains("service accepted"),"held service reflected in actual HUD")
			progress.save_path=path
			_check(progress._retry_service() and not progress._retry_service(),"real accepted receipt credits once on retry")
			_check(progress.data.balance==75 and Store.SCRAP_SERVICE_ID in progress.data.unlocks and Store.read(path).data==progress.data,"one +20 durable certificate")
			_check(progress.display_text().contains("certified"),"HUD certifies completed service")
			progress.free()
			progress=Progress.new()
			root.add_child(progress)
			# Original salvage is a separately owned child of yard; remove
			# that completed session rather than create duplicate stock.
			yard.get_node("YardSalvage").free()
			_check(progress.bind(yard,robot,path) and progress.data.balance==75 and Store.SCRAP_SERVICE_ID in progress.data.unlocks,"new session loads exact certificate")
			await _wait(30)
			_check(not progress._retry_service() and progress.data.balance==75 and progress.display_text().contains("certified"),"reopen cannot re-award")
		else:
			_check(progress.data==original and Store.read(path).data==original,"ineligible physical return cannot grant certificate")
	if frozen:
		_check(progress.data==original and not progress._service_held and progress._scrap_service.stage==0,"frozen contact earns no service")
	var bad:=original.duplicate(true)
	bad.unlocks=[Store.SCRAP_SERVICE_ID,Store.SCRAP_SERVICE_ID]
	_check(Store.normalize(bad).is_empty(),"duplicate certificate refused")
	bad=Store.fresh()
	bad.unlocks=[Store.SCRAP_SERVICE_ID]
	_check(Store.normalize(bad).is_empty(),"certificate without prior bank refused")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path+".salvage.json"))
	print("SHUTTLE_RESULT ",JSON.stringify({"frozen":frozen,"checks":checks,"failures":failures,"contacts":contacts,"displacement":shuttle.displacement(),"drift":max_drift,"recoveries":robot.recoveries,"end":str(robot.wheel.global_position)}))
	quit(0 if failures.is_empty() else 1)

extends SceneTree
const Backend=preload("res://core/backend_probe.gd")
const Yard=preload("res://districts/dismantling_yard.tscn")
const Robot=preload("res://robot/roll_robot.tscn")
var failures:=0
var checks:=0
var hits: Dictionary={}
var spins: Array[float]=[0.,0.,0.]
var pivot_error:=0.
var robot:Node3D
var bridge:Node3D
func _initialize()->void:
	call_deferred("_run")
func _check(ok:bool,label:String)->void:
	checks+=1
	if not ok: failures+=1
	print("BRIDGE ","PASS " if ok else "FAIL ",label)
func _sample()->void:
	for b in robot.wheel.get_colliding_bodies():
		hits[b.name]=hits.get(b.name,0)+1
	for i in range(3):
		spins[i]=maxf(spins[i],absf(bridge.rollers[i].angular_velocity.x))
		pivot_error=maxf(pivot_error,bridge.rollers[i].global_position.distance_to(bridge.anchors[i].global_position))
func _run()->void:
	var be:=Backend.inspect()
	print("BRIDGE_BACKEND ",JSON.stringify(be))
	if not be.verified_rapier and not "--reference-only" in OS.get_cmdline_user_args():
		quit(2)
		return
	var yard:=Yard.instantiate()
	root.add_child(yard)
	bridge=yard.get_node("RollerBridge")
	var fixed:bool="--fixed" in OS.get_cmdline_user_args()
	for roller in bridge.rollers:
		if fixed: roller.freeze=true
	robot=Robot.instantiate()
	robot.position=Vector3(-37,.30,-42.5)
	robot.rotation.y=PI
	root.add_child(robot)
	yard.bind_player(robot.core)
	robot.set_drive_input(0,0,0,false,true)
	for tick in 100:
		await physics_frame
		_sample()
	_check(robot.grounded and robot.recoveries==0,"native approach supports idle wheel")
	_check(spins.max()<.05,"unpowered rollers idle")
	var joined:=true
	for z in [-45.7,-26.]:
		for x in [-26.4,-27.,-28.,-31.,-35.,-37.]:
			var ray:=PhysicsRayQueryParameters3D.create(Vector3(x,.25,z),Vector3(x,-.95,z),1)
			var hit:Dictionary=yard.get_world_3d().direct_space_state.intersect_ray(ray)
			if hit.is_empty() or absf(hit.position.y+.65)>.05:
				print("BRIDGE_JOIN_MISS ",x," ",z," ",hit)
				joined=false
	_check(joined,"both connections have native floor support at old gallery elevation")
	for i in 480:
		robot.set_drive_input(.85,0,0,false,false)
		await physics_frame
		_sample()
		if robot.wheel.global_position.z>-32.: break
	robot.set_drive_input(0,0,0,false,true)
	var end:Vector3=robot.wheel.global_position
	print("BRIDGE_METRIC ",JSON.stringify({"fixed":fixed,"end":str(end),"hits":hits,"spin":spins,"pivot_error":pivot_error,"recoveries":robot.recoveries}))
	_check(hits.get("BridgeRoller0",0)>4,"wheel actually crosses contact with first roller")
	_check(hits.get("BridgeRoller1",0)>4 and hits.get("BridgeRoller2",0)>4,"wheel contacts both subsequent rollers")
	_check(end.z>-34.5 and hits.get("roller_bridge_receive",0)>5,"ordinary drive crosses to physical receiving deck")
	_check(pivot_error<.10,"rollers remain attached to native axle centres")
	if fixed:
		_check(spins.max()<.05,"matched frozen control cannot spin")
	else:
		_check(spins.min()>.2,"all three free rollers spin from wheel contact")
	_check(robot.recoveries==0,"no automatic recovery")
	print("BRIDGE_RESULT ",checks-failures,"/",checks)
	quit(1 if failures else 0)

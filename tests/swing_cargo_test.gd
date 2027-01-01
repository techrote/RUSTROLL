extends SceneTree
const Backend = preload("res://core/backend_probe.gd")
const Yard = preload("res://districts/dismantling_yard.tscn")
const Robot = preload("res://robot/roll_robot.tscn")
var robot: Node3D
var yard: Node3D
var machine: Node3D
var n := 0
var failures: Array[String] = []
var contacts := {}
var peak := 0.
var min_z := INF
var max_pivot_error := 0.
func _initialize() -> void:
	call_deferred("_run")
func _check(ok:bool,label:String) -> void:
	n+=1
	print("SWING ", "PASS " if ok else "FAIL ",label)
	if not ok:
		failures.append(label)
func _sample() -> void:
	for body in robot.wheel.get_colliding_bodies():
		contacts[body.name]=contacts.get(body.name,0)+1
	peak=maxf(peak,machine.displacement())
	min_z=minf(min_z,robot.wheel.global_position.z)
	var joint_point:Vector3=machine.cargo.to_global(Vector3.UP*machine.ROPE_LENGTH)
	max_pivot_error=maxf(max_pivot_error,joint_point.distance_to(machine.anchor.global_position))
func _run() -> void:
	var backend:=Backend.inspect()
	print("SWING_BACKEND ",JSON.stringify(backend))
	if not backend.verified_rapier:
		quit(2)
		return
	yard=Yard.instantiate()
	root.add_child(yard)
	machine=yard.get_node("SwingCargo")
	var fixed:bool="--fixed" in OS.get_cmdline_user_args()
	if fixed:
		machine.cargo.freeze=true
	robot=Robot.instantiate()
	robot.position=Vector3(-37,2.0,-85.5)
	robot.rotation.y=PI
	root.add_child(robot)
	yard.bind_player(robot.core)
	robot.set_drive_input(0,0,0,false,true)
	for i in 100:
		await physics_frame
		_sample()
	_check(robot.grounded and robot.recoveries==0,"actual entry road support before contact")
	var joined := true
	for z in [-87.,-68.]:
		for x in [-26.5,-27.,-27.5,-28.,-31.,-35.,-37.]:
			var ray := PhysicsRayQueryParameters3D.create(Vector3(x,2.4,z),Vector3(x,.8,z),1)
			var hit := yard.get_world_3d().direct_space_state.intersect_ray(ray)
			if hit.is_empty() or absf(hit.position.y-1.05)>.04:
				joined=false
				print("SWING_JOIN_MISS ",x," ",z," ",hit)
	_check(joined,"native deck support continuous at both west gallery connections")
	_check(peak<.10,"idle native cargo hangs at rest")
	for i in 500:
		await physics_frame
		_sample()
		robot.set_drive_input(.60,0,0,false,false)
	robot.set_drive_input(0,0,0,false,true)
	var finish:Vector3=robot.wheel.global_position
	print("SWING_DRIVE ",JSON.stringify({"fixed":fixed,"finish":str(finish),"peak":peak,"contacts":contacts,"recoveries":robot.recoveries,"pivot_error":max_pivot_error}))
	_check(contacts.get("SuspendedCargo",0)>20,"actual wheel/cargo native contacts")
	if fixed:
		_check(peak<.04 and finish.z<-78.9,"matched fixed collision obstructs the route")
	else:
		_check(peak>.35 and finish.z>-78.0,"native suspended cargo moves under contact and permits advance")
		_check(max_pivot_error<.12,"native joint maintains attachment")
	for i in 300:
		await physics_frame
		robot.set_drive_input(-.24,0,0,false,robot.wheel.linear_velocity.length()>1.25)
		if robot.wheel.global_position.z<-82.0:
			break
	robot.set_drive_input(0,0,0,false,true)
	for i in 420:
		await physics_frame
	_check(robot.wheel.global_position.z<-81.0,"ordinary reverse input withdraws from cargo")
	if not fixed:
		_check(machine.displacement()<maxf(.25,peak*.35),"free cargo returns toward rest under gravity")
	_check(robot.recoveries==0,"no automatic recovery")
	print("SWING_RESULT ",JSON.stringify({"checks":n,"failures":failures,"settled":machine.displacement(),"end":str(robot.wheel.global_position),"recoveries":robot.recoveries}))
	quit(0 if failures.is_empty() else 1)

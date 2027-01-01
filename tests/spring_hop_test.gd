extends SceneTree
const Robot = preload("res://robot/roll_robot.tscn")
const Backend = preload("res://core/backend_probe.gd")
var scene: Node3D
var robot: Node3D
var checks := 0
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")
func _check(ok: bool, label: String) -> void:
	checks += 1
	print("HOP ", "PASS " if ok else "FAIL ",label)
	if not ok:
		failures.append(label)
func _wait(n: int) -> void:
	for i in n:
		await physics_frame
func _block(label: String, pos: Vector3, size: Vector3, rot := 0.0) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = label
	body.position = pos
	body.rotation.x = rot
	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	col.shape = box
	body.add_child(col)
	scene.add_child(body)
	return body
func _trial(pos: Vector3, config: String) -> void:
	if is_instance_valid(scene):
		scene.free()
		await _wait(2)
	scene = Node3D.new()
	root.add_child(scene)
	if config == "slope":
		_block("LaunchSlope",Vector3(0,-0.3,0),Vector3(14,0.6,14),0.20)
	else:
		_block("LaunchFloor",Vector3(0,-0.25,0),Vector3(14,0.5,14))
		if config == "ledge":
			_block("LandingKerb",Vector3(0,0.20,-6.0),Vector3(8,0.4,5.0))
		if config == "roof":
			_block("LowRoof",Vector3(0,2.28,0),Vector3(8,0.28,8))
	robot = Robot.instantiate()
	robot.position = pos
	scene.add_child(robot)
	robot.set_drive_input(0,0,0,false,true)
	await _wait(100)
func _run() -> void:
	var backend := Backend.inspect()
	if not backend.verified_rapier and not "--reference-only" in OS.get_cmdline_user_args():
		quit(2)
		return
	print("HOP_BACKEND ",JSON.stringify(backend))
	# Short and full stationary native launch; visual charge coupled to support.
	await _trial(Vector3(0,0.95,0),"flat")
	robot.set_drive_input(0,0,0,true,true)
	await _wait(8)
	var short_charge: float = robot.charge
	robot.set_drive_input(0,0,0,false,true)
	await _wait(3)
	var short_impulse: float = robot.last_hop_impulse
	await _trial(Vector3(0,0.95,0),"flat")
	robot.set_drive_input(0,0,0,true,true)
	await _wait(45)
	_check(robot.grounded and robot.charge > 0.95 and robot.spring_mesh[0].scale.y < 0.70 and short_charge < 0.3, "short/full contact compression visible")
	var initial_y: float = robot.wheel.global_position.y
	robot.set_drive_input(0,0,0,false,true)
	await _wait(3)
	var full_impulse: float = robot.last_hop_impulse
	_check(full_impulse > short_impulse * 1.9 and full_impulse <= robot.MAX_HOP_IMPULSE and robot.hops==1,"variable charge yields bounded distinct physical launch")
	var apex := initial_y
	for i in 70:
		await physics_frame
		apex = maxf(apex,robot.wheel.global_position.y)
	_check(apex-initial_y > 0.43 and robot.grounded,"full charge raises wheel then lands natively")
	var full_height := apex-initial_y
	print("HOP_RANGE ", JSON.stringify({"short_n_s":short_impulse,"full_n_s":full_impulse,"height_m":full_height}))
	# A low roof must physically interrupt the same charge.
	await _trial(Vector3(0,0.95,0),"roof")
	initial_y = robot.wheel.global_position.y
	robot.set_drive_input(0,0,0,true,true)
	await _wait(45)
	robot.set_drive_input(0,0,0,false,true)
	var roof_apex := initial_y
	for i in 70:
		await physics_frame
		roof_apex=maxf(roof_apex,robot.wheel.global_position.y)
	_check(roof_apex-initial_y < full_height*0.70 and robot.hops==1,"solid overhead beam reduces actual hop clearance")
	print("HOP_ROOF ",roof_apex-initial_y)
	# Sail from a rolling start onto higher actual solid step.
	await _trial(Vector3(0,0.95,2.5),"ledge")
	robot.set_drive_input(1,0,0,true,false)
	for i in 300:
		await physics_frame
		if robot.wheel.global_position.z < -2.1:
			break
	var launch_z: float = robot.wheel.global_position.z
	var launch_speed: float = -robot.wheel.linear_velocity.z
	robot.set_drive_input(1,0,0,false,false)
	var landing_ticks := 0
	var airborne_speed := 0.0
	var stage := 0
	var ledge := scene.get_node("LandingKerb")
	for i in 110:
		await physics_frame
		if not robot.grounded:
			stage = 1
			airborne_speed = maxf(airborne_speed,-robot.wheel.linear_velocity.z)
		if robot.grounded and robot.wheel.global_position.y > 1.02 and robot.wheel.global_position.z < -3.5 and ledge in robot.wheel.get_colliding_bodies():
			landing_ticks += 1
	print("HOP_LEDGE ",JSON.stringify({"launch_z":launch_z,"launch_speed":launch_speed,"airborne_speed":airborne_speed,"landing_ticks":landing_ticks,"end":str(robot.wheel.global_position)}))
	_check(stage==1 and airborne_speed > launch_speed*0.7 and landing_ticks>5,"moving charged launch retains tangential speed and touches raised landing")
	await _trial(Vector3(0,0.95,2.5),"ledge")
	robot.set_drive_input(1,0,0,false,false)
	var uncharged_landings := 0
	var kerb := scene.get_node("LandingKerb")
	for i in 300:
		await physics_frame
		if robot.grounded and robot.wheel.global_position.y > 1.02 and kerb in robot.wheel.get_colliding_bodies():
			uncharged_landings += 1
	_check(uncharged_landings==0 and robot.hops==0,"matching ordinary drive cannot surmount raised kerb")
	print("HOP_UNCHARGED ",JSON.stringify({"landing_ticks":uncharged_landings,"end":str(robot.wheel.global_position)}))
	# Uphill contact normal is used only in the bounded impulse direction.
	await _trial(Vector3(0,1.0,0),"slope")
	robot.set_drive_input(0,0,0,true,true)
	await _wait(45)
	robot.set_drive_input(0,0,0,false,true)
	await _wait(4)
	_check(robot.hops==1 and absf(robot.last_hop_direction.z)>0.035 and robot.last_hop_direction.y>0.96,"inclined real support tilts rebound modestly")
	robot.set_drive_input(0,0,0,true,false)
	await _wait(2)
	robot.set_drive_input(0,0,0,false,false)
	await _wait(3)
	_check(robot.hops==1 and robot.charge==0.0,"airborne charge/release cannot chain")
	print("HOP_RESULT ",JSON.stringify({"checks":checks,"failures":failures,"reference_only":not backend.verified_rapier}))
	quit(0 if failures.is_empty() else 1)

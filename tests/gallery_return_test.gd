extends SceneTree
## Normal drive inputs through authored alternative climb, not pose control.
const Backend = preload("res://core/backend_probe.gd")
const Yard = preload("res://districts/dismantling_yard.tscn")
const Robot = preload("res://robot/roll_robot.tscn")
const Progress = preload("res://progression/yard_progression.gd")
var failures := []
var reached := []
var checks := 0
var robot: Node3D

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, label: String) -> void:
	checks += 1
	print("GALLERY ", "PASS " if ok else "FAIL ", label)
	if not ok:
		failures.append(label)

func _wait(n: int) -> void:
	for i in n:
		await physics_frame

func _go(target: Vector2, throttle: float, limit := 1100, tolerance := 0.9, approach := false) -> bool:
	for i in limit:
		await physics_frame
		var pos: Vector3 = robot.wheel.global_position
		var d := Vector2(target.x-pos.x,target.y-pos.z)
		if d.length() < tolerance:
			print("GALLERY_WAYPOINT ",target," ",pos," heading ",robot.heading)
			return true
		var error := wrapf(atan2(d.x,-d.y)-atan2(robot.heading.x,-robot.heading.z),-PI,PI)
		var slow := approach and d.length()<4.0
		robot.set_drive_input((minf(throttle,0.28) if slow else throttle) * maxf(0.0,cos(error)),clampf(error*1.8,-1,1),0,false,absf(error)>0.7 or (slow and robot.core.linear_velocity.length()>2.0))
		if i%180 == 0:
			print("GALLERY_DRIVE ", i," ",pos," heading ",robot.heading," err ",error)
	return false

func _turn(target: Vector2) -> void:
	robot.set_drive_input(0,0,0,false,true)
	await _wait(100)
	for i in 400:
		await physics_frame
		var p: Vector3 = robot.wheel.global_position
		var d := target-Vector2(p.x,p.z)
		var e := wrapf(atan2(d.x,-d.y)-atan2(robot.heading.x,-robot.heading.z),-PI,PI)
		robot.set_drive_input(0,clampf(e*1.8,-1,1),0,false,true)
		if absf(e)<0.025:
			break
	robot.set_drive_input(0,0,0,false,true)
	await _wait(50)

func _run() -> void:
	var backend := Backend.inspect()
	if not backend.verified_rapier and not "--reference-only" in OS.get_cmdline_user_args():
		quit(2)
		return
	print("GALLERY_BACKEND ",JSON.stringify(backend))
	var yard := Yard.instantiate()
	root.add_child(yard)
	robot = Robot.instantiate()
	robot.position = yard.START
	root.add_child(robot)
	yard.bind_player(robot.core)
	var progress := Progress.new()
	root.add_child(progress)
	var save_path := "user://rustroll-gallery-%d-%d.json" % [OS.get_process_id(),Time.get_ticks_usec()]
	progress.bind(yard,robot,save_path)
	yard.marker_reached.connect(func(id: String, _kind: String, _snap: Dictionary): reached.append(id))
	robot.set_drive_input(0,0,0,false,true)
	await _wait(100)
	# Same-layer scrap may contact the gallery but cannot activate its marker.
	var scrap := RigidBody3D.new()
	scrap.position = Vector3(-23,4,-77)
	scrap.collision_layer = 2
	scrap.collision_mask = 1
	var sphere := SphereShape3D.new()
	sphere.radius = 0.25
	var col := CollisionShape3D.new()
	col.shape = sphere
	scrap.add_child(col)
	root.add_child(scrap)
	await _wait(150)
	_check(reached.is_empty() and absf(scrap.position.y-1.3)<0.15,"scrap rests on sorting deck without activating marker")
	scrap.queue_free()
	if "--late-start" in OS.get_cmdline_user_args():
		await _wait(120)
	# Native first descent from real spawn; no pose writes after spawn.
	for i in range(3000):
		await physics_frame
		var pos: Vector3 = robot.core.global_position
		var err := wrapf(atan2((-3.3 if pos.z < -48 else 0.0)-pos.x,14.0)-atan2(robot.heading.x,-robot.heading.z),-PI,PI)
		robot.set_drive_input(0.30 if pos.z < -87 else 0.8,clampf(err*1.1,-0.65,0.65),0,false,robot.core.linear_velocity.length()>(2.5 if pos.z < -87 else 5.0))
		if "yard_west_exit" in reached:
			break
	_check("yard_west_exit" in reached and "yard_summit" in reached,"ordinary ascent and west descent complete")
	var finish_ok := await _go(Vector2(-3.3,-110),0.24,1000,1.0,true)
	await _turn(Vector2(-23,-110))
	var south_ok := await _go(Vector2(-23,-110),0.28,1400,1.0,true)
	await _turn(Vector2(-23,-6))
	var mid_ok := await _go(Vector2(-23,-37),0.8,3500,0.8)
	var north_ok := await _go(Vector2(-23,4),0.35,2200,1.0,true)
	_check(finish_ok and south_ok and mid_ok and north_ok,"physically traversed rising and falling gallery from finish to north turning pad")
	await _turn(Vector2(-2,4))
	var home_ok := await _go(Vector2(-2,4),0.28,1700,1.0,true)
	_check(home_ok and robot.grounded and robot.recoveries==0,"return to original maintenance apron without recovery or teleport")
	_check("yard_gallery_sorting" in reached and "yard_gallery_tunnel" in reached,"authenticated gallery stations crossed")
	_check(progress.data.balance>0 and progress.data.completed.get("west",0)==1 and progress.data.completed.get("east",0)==0,"gallery return cannot award extra bank")
	await _turn(Vector2(0,-5))
	var reentry_ok := await _go(Vector2(0,-6),0.45,1500,0.85)
	_check(reentry_ok and reached.count("yard_entry")==2 and robot.recoveries==0,"second climb physically entered from returned robot")
	print("GALLERY_RESULT ",JSON.stringify({"checks":checks,"fails":failures,"markers":reached,"balance":progress.data.balance,"reference_only":not backend.verified_rapier}))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path + ".salvage.json"))
	quit(0 if failures.is_empty() else 1)

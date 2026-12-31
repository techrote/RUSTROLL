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
	print("FOUNDRY ", "PASS " if ok else "FAIL ", label)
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
			print("FOUNDRY_WAYPOINT ",target," ",pos," heading ",robot.heading)
			return true
		var error := wrapf(atan2(d.x,-d.y)-atan2(robot.heading.x,-robot.heading.z),-PI,PI)
		var slow := approach and d.length()<4.0
		robot.set_drive_input((minf(throttle,0.28) if slow else throttle) * maxf(0.0,cos(error)),clampf(error*1.8,-1,1),0,false,absf(error)>0.7 or (slow and robot.core.linear_velocity.length()>2.0))
		if i%180 == 0:
			print("FOUNDRY_DRIVE ", i," ",pos," heading ",robot.heading," err ",error)
	return false

func _run() -> void:
	var backend := Backend.inspect()
	if not backend.verified_rapier and not "--reference-only" in OS.get_cmdline_user_args():
		quit(2)
		return
	print("FOUNDRY_BACKEND ",JSON.stringify(backend))
	var yard := Yard.instantiate()
	root.add_child(yard)
	robot = Robot.instantiate()
	robot.position = yard.START
	root.add_child(robot)
	yard.bind_player(robot.core)
	var progress := Progress.new()
	root.add_child(progress)
	progress.bind(yard,robot,"user://rustroll-foundry-%d-%d.json" % [OS.get_process_id(),Time.get_ticks_usec()])
	yard.marker_reached.connect(func(id: String, _kind: String, _snap: Dictionary): reached.append(id))
	robot.set_drive_input(0,0,0,false,true)
	await _wait(90)
	# Scrap cannot trigger the new station or bank.
	var scrap := RigidBody3D.new()
	scrap.position = Vector3(-12.3,4.0,-32.0)
	scrap.collision_layer = 2
	scrap.collision_mask = 1
	var sphere := SphereShape3D.new()
	sphere.radius = 0.25
	var col := CollisionShape3D.new()
	col.shape = sphere
	scrap.add_child(col)
	root.add_child(scrap)
	await _wait(100)
	_check(reached.is_empty() and absf(scrap.position.y-2.0)<0.35,"scrap contacts alternative deck, cannot emit authenticated station")
	var miss := RigidBody3D.new()
	miss.position = Vector3(-16.9,4.0,-37)
	miss.collision_layer = 2
	miss.collision_mask = 1
	var miss_col := CollisionShape3D.new()
	miss_col.shape = sphere
	miss.add_child(miss_col)
	root.add_child(miss)
	await _wait(140)
	_check(absf(miss.position.y+1.65)<0.15 and absf(miss.position.x+16.9)<0.1,"missed outer edge falls onto physical catch, not disappearing")
	if "--late-start" in OS.get_cmdline_user_args():
		await _wait(120)
	# Start at original spawn; aim successive physical turn pads and summit points.
	var goals: Array[Vector2] = [Vector2(0,-16.5),Vector2(-3.3,-19.5),Vector2(-12.2,-28.6),
		Vector2(-12.1,-35.0),Vector2(-12.3,-44.2),Vector2(-6.0,-52.0)]
	var ok := true
	var n := 0
	for target in goals:
		if not await _go(target,0.46 if n<3 or n>4 else 0.9,1100,0.85,n==2):
			ok = false
			break
		n += 1
		if n == 3 or n == 5 or n == 6:
			# A real braking and steering manoeuvre on the flat turn pad or summit.
			robot.set_drive_input(0,0,0,false,true)
			await _wait(90)
			for _turn in range(240):
				await physics_frame
				var p: Vector3 = robot.wheel.global_position
				var desired := atan2(-6.0-p.x,52.0+p.z) if n==5 else 0.0
				var e := wrapf(desired-atan2(robot.heading.x,-robot.heading.z),-PI,PI)
				robot.set_drive_input(0,clampf(e*1.8,-1,1),0,false,true)
				if absf(e)<0.025:
					break
			robot.set_drive_input(0,0,0,false,true)
			await _wait(90)
			print("FOUNDRY_TURN ",robot.wheel.global_position," heading ",robot.heading)
	# Shared descent uses a forward look-ahead rather than stopping on a slope.
	for i in range(2600):
		await physics_frame
		if not ok or "yard_west_exit" in reached:
			break
		var pos: Vector3 = robot.core.global_position
		var err := wrapf(atan2(-3.3-pos.x,14.0)-atan2(robot.heading.x,-robot.heading.z),-PI,PI)
		robot.set_drive_input(0.7,clampf(err*1.1,-0.65,0.65),0,false,robot.core.linear_velocity.length()>5.0)
	ok = ok and "yard_west_exit" in reached
	robot.set_drive_input(0,0,0,false,true)
	await _wait(50)
	_check(ok, "complete physical alternative climb and ordinary west descent")
	_check("yard_entry" in reached and "yard_foundry_turn" in reached and "yard_summit" in reached,"entry, unique bypass station and shared summit emitted")
	_check("yard_west_exit" in reached and progress.data.balance>0 and progress.data.completed.get("west",0)==1,"actual shared descent banked once")
	_check("yard_east_exit" not in reached and robot.recoveries==0,"no wrong exit or recovery teleport")
	print("FOUNDRY_RESULT ",JSON.stringify({"checks":checks,"fails":failures,"markers":reached,"balance":progress.data.balance,"reference_only":not backend.verified_rapier}))
	quit(0 if failures.is_empty() else 1)

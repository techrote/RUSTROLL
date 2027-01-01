extends SceneTree
## Native local rack fixture, ordinary control movement through a new loop.
## The fixture does not assert first ascent or score; no pose edits after spawn.
const Backend = preload("res://core/backend_probe.gd")
const Yard = preload("res://districts/dismantling_yard.tscn")
const Robot = preload("res://robot/roll_robot.tscn")
const Progress = preload("res://progression/yard_progression.gd")
var yard: Node3D
var robot: Node3D
var progress: Node
var reached := []
var contacts := {}
var failures := []
var checks := 0
var peak_speed := 0.0
var save_path: String

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, label: String) -> void:
	checks += 1
	print("DRAIN ","PASS " if ok else "FAIL ",label)
	if not ok:
		failures.append(label)

func _sample() -> void:
	for b in robot.wheel.get_colliding_bodies():
		if String(b.name).begins_with("rustwash_"):
			contacts[b.name] = contacts.get(b.name,0)+1
	peak_speed = maxf(peak_speed,robot.wheel.linear_velocity.length())

func _wait(n: int) -> void:
	for i in n:
		await physics_frame
		_sample()

func _go(target: Vector2, throttle: float, limit := 1200, tolerance := 0.75, speed_cap := 2.7) -> bool:
	for i in limit:
		await physics_frame
		_sample()
		var p: Vector3 = robot.wheel.global_position
		var d := target-Vector2(p.x,p.z)
		if d.length()<tolerance:
			print("DRAIN_WAYPOINT ", target, " ",p)
			return true
		var e := wrapf(atan2(d.x,-d.y)-atan2(robot.heading.x,-robot.heading.z),-PI,PI)
		var near := d.length()<3.0
		var t := minf(throttle,.23) if near else throttle
		robot.set_drive_input(t*maxf(0.0,cos(e)),clampf(e*1.8,-1,1),0,false,absf(e)>.70 or robot.wheel.linear_velocity.length() > (1.15 if near else speed_cap))
		if i%240==0:
			print("DRAIN_DRIVE ",i," ",p," heading ",robot.heading," error ",e)
		if robot.recoveries>0:
			return false
	return false

func _turn(target: Vector2) -> void:
	robot.set_drive_input(0,0,0,false,true)
	await _wait(100)
	for i in 400:
		await physics_frame
		_sample()
		var p: Vector3 = robot.wheel.global_position
		var d := target-Vector2(p.x,p.z)
		var e := wrapf(atan2(d.x,-d.y)-atan2(robot.heading.x,-robot.heading.z),-PI,PI)
		robot.set_drive_input(0,clampf(e*1.8,-1,1),0,false,true)
		if absf(e)<.028:
			break
	robot.set_drive_input(0,0,0,false,true)
	await _wait(50)

func _spawn(pos: Vector3, yaw: float) -> void:
	robot = Robot.instantiate()
	robot.position = pos
	robot.rotation.y = yaw
	root.add_child(robot)
	yard.bind_player(robot.core)
	robot.set_drive_input(0,0,0,false,true)
	await _wait(150)

func _run() -> void:
	var backend := Backend.inspect()
	if not backend.verified_rapier and not "--reference-only" in OS.get_cmdline_user_args():
		quit(2)
		return
	print("DRAIN_BACKEND ",JSON.stringify(backend))
	yard = Yard.instantiate()
	root.add_child(yard)
	yard.marker_reached.connect(func(id: String, _kind: String, _s: Dictionary): reached.append(id))
	var args := OS.get_cmdline_user_args()
	if "--hop" in args or "--no-hop" in args:
		var use_hop := "--hop" in args
		await _spawn(Vector3(49,3.65,-48.5),PI)
		robot.set_drive_input(1,0,0,use_hop,false)
		for i in 300:
			await physics_frame
			_sample()
			if robot.wheel.global_position.z > -45.0:
				break
		var launch_pos: Vector3 = robot.wheel.global_position
		var launch_speed: float = robot.wheel.linear_velocity.z
		robot.set_drive_input(1,0,0,false,false)
		var air := false
		var landed := 0
		var sill: StaticBody3D = yard.surfaces.rustwash_hop_sill.body
		for i in 150:
			await physics_frame
			_sample()
			air = air or not robot.grounded
			if sill in robot.wheel.get_colliding_bodies() and robot.grounded and robot.wheel.global_position.y>3.65 and robot.wheel.global_position.z>-43.5:
				landed+=1
		print("DRAIN_SILL ",JSON.stringify({"use_hop":use_hop,"launch":str(launch_pos),"launch_speed":launch_speed,"landed_ticks":landed,"hops":robot.hops,"end":str(robot.wheel.global_position)}))
		if use_hop:
			_check(air and robot.hops==1 and landed>8 and robot.recoveries==0,"charged launch makes actual raised sill contact")
			var high_ok := await _go(Vector2(49,-27),.40,1200,.75,3.1)
			_check(high_ok and contacts.get("rustwash_high_chute",0)>60 and "yard_rustwash_transfer" in reached,"raised chute reaches the real shared transfer")
			if high_ok:
				var exit_ok := await _go(Vector2(49,4),.35,1800,.75,3.0)
				_check(exit_ok and contacts.get("rustwash_lower_chute",0)>80 and robot.grounded and robot.recoveries==0 and "yard_rustwash_turn" in reached,"raised route reaches the same grade-level turn")
		else:
			_check(landed==0 and robot.hops==0 and robot.wheel.global_position.z < -43,"ordinary drive refused by same physical sill")
	else:
		await _spawn(Vector3(25,2.4,-49.5),-PI/2)
		progress = Progress.new()
		root.add_child(progress)
		save_path = "user://rustroll-drain-%d-%d.json" % [OS.get_process_id(),Time.get_ticks_usec()]
		progress.bind(yard,robot,save_path)
		yard.bind_shortcut(robot,progress)
		var perch_ok := await _go(Vector2(43.5,-49.5),0.90,2500,.65,3.0)
		_check(perch_ok and robot.grounded and robot.wheel.global_position.y>3.15 and contacts.get("rustwash_spur",0)>80 and "yard_rustwash_perch" in reached,"climbed from Crane Rack on real spur to raised perch")
		if not perch_ok:
			quit(1)
			return
		await _turn(Vector2(43.5,-28))
		var chute_ok := await _go(Vector2(43.5,-28),.54,1800,.85,4.8)
		_check(chute_ok and contacts.get("rustwash_grate_chute",0)>80 and contacts.get("rustwash_hop_sill",0)==0,"ordinary lower line bypasses raised sill with actual chute contact")
		if not chute_ok:
			quit(1)
			return
		var merge_ok: bool = contacts.get("rustwash_transfer",0)>0 and "yard_rustwash_transfer" in reached
		var home_ok := await _go(Vector2(43.5,4),.32,2400,.75,3.0)
		_check(merge_ok and home_ok and contacts.get("rustwash_lower_chute",0)>80 and robot.grounded and robot.wheel.global_position.y<1.0 and "yard_rustwash_turn" in reached,"both chute lines feed a physically lower deck")
		await _turn(Vector2(25,4))
		var return_ok := await _go(Vector2(25,4),.42,1600,.9)
		_check(return_ok and contacts.get("rustwash_home_link",0)>80 and robot.grounded and robot.recoveries==0,"real return link joins existing Crane Graveyard without recovery")
		_check(progress.data.balance==0 and progress.data.completed.is_empty() and not progress.data.summit_earned,"practice fixture cannot grant summit or banked run")
		DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path))
		DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path+".salvage.json"))
	print("DRAIN_RESULT ",JSON.stringify({"checks":checks,"failures":failures,"contacts":contacts,"markers":reached,"peak_m_s":peak_speed,"reference_only":not backend.verified_rapier}))
	quit(0 if failures.is_empty() else 1)

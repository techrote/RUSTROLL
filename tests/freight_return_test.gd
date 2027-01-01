extends SceneTree
const Yard = preload("res://districts/dismantling_yard.tscn")
const Robot = preload("res://robot/roll_robot.tscn")
const Progress = preload("res://progression/yard_progression.gd")
const Store = preload("res://save/progression_store.gd")
var checks := 0
var fails := 0
var banks := 0
func _initialize() -> void:
	call_deferred("run")
func check(label: String, ok: bool) -> void:
	checks += 1
	fails += int(not ok)
	print(("PASS " if ok else "FAIL ") + label)
func wait_ticks(n: int) -> void:
	for i in n:
		await physics_frame
func run() -> void:
	check("native Rapier", PhysicsServer3D.get_class().to_lower().contains("rapier"))
	var path := "user://freight-return-%d.json" % OS.get_process_id()
	# Already earned and paid save fixture: deliberately not a claimed route bank.
	var saved := Store.fresh()
	saved.summit_earned = true
	saved.completed = {"west":1}
	saved.balance = 25
	saved.unlocks = [Store.LIFT_ID]
	check("valid prior purchase fixture", Store.write(path, saved) == OK)
	var original := FileAccess.get_file_as_bytes(path)
	var yard := Yard.instantiate()
	root.add_child(yard)
	var robot := Robot.instantiate()
	robot.position = yard.START
	root.add_child(robot)
	yard.bind_player(robot.core)
	var progress := Progress.new()
	root.add_child(progress)
	progress.bind(yard, robot, path)
	yard.bind_shortcut(robot, progress)
	progress.banked.connect(func(_route, _points): banks += 1)
	var lift = yard.freight_lift
	robot.set_drive_input(0,0,0,false,true)
	await wait_ticks(100)
	check("remote request refused", not lift.interact() and lift.trip == 0)
	# Explicit recovery fixture starts on lower dock. Native ordinary drive
	# crosses onto the shuttle; no spawn/position edit during either ride.
	robot.spawn_at(Transform3D(Basis(Vector3.UP, -PI/2), lift.LOWER+Vector3(-6.0,0.95,0)))
	await wait_ticks(90)
	robot.set_drive_input(.28,0,0,false,false)
	for i in 500:
		await physics_frame
		if robot.wheel.global_position.x > 12.2:
			break
	robot.set_drive_input(0,0,0,false,true)
	await wait_ticks(270)
	check("actual drive boards lower dock", lift._aboard())
	check("paid F starts original ascent", lift.interact() and lift.trip == 1 and not lift.return_with_rider)
	var up_ticks := 0
	var up_contacts := 0
	for i in 1600:
		await physics_frame
		up_ticks += 1
		up_contacts += int(lift._aboard())
		if lift.trip == 2:
			break
	check("native ascent reaches upper aboard", lift.trip == 2 and lift._aboard() and robot.wheel.global_position.y > 3.6)
	await wait_ticks(60)
	check("upper dock advertises explicit return", "F to descend" in lift.status_text())
	var start: Vector3 = robot.wheel.global_position
	var press := InputEventKey.new()
	press.physical_keycode = KEY_F
	press.pressed = true
	press.echo = true
	lift._unhandled_key_input(press)
	check("held F echo cannot start return", lift.trip == 2)
	press.echo = false
	lift._unhandled_key_input(press)
	check("upper aboard F explicitly returns", lift.trip == -1 and lift.return_with_rider and "stay aboard" in lift.status_text())
	check("mid-trip request refused", not lift.interact())
	var down_ticks := 0
	var down_contacts := 0
	for i in 1600:
		await physics_frame
		down_ticks += 1
		down_contacts += int(lift._aboard())
		if lift.trip == 0:
			break
	var finish: Vector3 = robot.wheel.global_position
	check("same native contact rider back at lower dock", lift.trip == 0 and lift._aboard() and finish.z > -8 and finish.y < 1.5 and robot.core.global_basis.y.dot(Vector3.UP) > .7)
	check("both rides contact carried", up_contacts > up_ticks*.8 and down_contacts > down_ticks*.8 and finish.distance_to(start) > 40)
	check("no charge, bank, or save edit", banks == 0 and progress.data == Store.read(path).data and FileAccess.get_file_as_bytes(path) == original)
	await wait_ticks(60)
	robot.set_drive_input(-.28,0,0,false,false)
	for i in 500:
		await physics_frame
		if robot.wheel.global_position.x < 9.6:
			break
	robot.set_drive_input(0,0,0,false,true)
	await wait_ticks(180)
	check("ordinary lower-dock exit", robot.wheel.global_position.x < 10.5 and robot.grounded and not lift._aboard())
	print("RECEIPT ",JSON.stringify({"up_ticks":up_ticks,"up_contacts":up_contacts,"down_ticks":down_ticks,"down_contacts":down_contacts,"start":str(start),"finish":str(finish),"bank_count":banks,"checks":checks,"failures":fails}))
	quit(1 if fails else 0)

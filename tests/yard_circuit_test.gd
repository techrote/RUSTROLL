extends SceneTree
const Backend = preload("res://core/backend_probe.gd")
const Yard = preload("res://districts/dismantling_yard.tscn")
const Robot = preload("res://robot/roll_robot.tscn")
const Progress = preload("res://progression/yard_progression.gd")
const Store = preload("res://save/progression_store.gd")

var checks := 0
var failures: Array[String] = []
var path := ""
var receipts: Array[Dictionary] = []

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, label: String) -> void:
	checks += 1
	print("CIRCUIT ", "PASS " if ok else "FAIL ", label)
	if not ok:
		failures.append(label)

func _wait(n: int) -> void:
	for i in n:
		await physics_frame

# Each leg reopens the actual persistent session, starts at the authored
# opening apron, and drives actual markers through the normal motor adapter.
func _leg(route: String, veto: bool, expected_bonus: int) -> void:
	var yard := Yard.instantiate()
	root.add_child(yard)
	var robot := Robot.instantiate()
	robot.position = yard.START
	root.add_child(robot)
	yard.bind_player(robot.core)
	var progress := Progress.new()
	root.add_child(progress)
	_check(progress.bind(yard, robot, path), "bind reopened " + route)
	var before: Dictionary = progress.data.duplicate(true)
	var markers: Array[String] = []
	var awards: Array[int] = []
	progress.banked.connect(func(_id: String, points: int): awards.append(points))
	yard.marker_reached.connect(func(id: String, _kind: String, _snapshot: Dictionary):
		markers.append(id)
		if veto and id == "yard_" + route + "_exit":
			robot.spawn_at(robot.spawn_pose))
	robot.set_drive_input(0,0,0,false,true)
	await _wait(120)
	robot.set_drive_input(1,0,0,false,false)
	for i in range(3000):
		await physics_frame
		if route == "east" and robot.core.global_position.z < -44:
			var current: Vector3 = robot.core.global_position
			var difference := Vector3(6.0, 0, current.z - 14.0) - current
			var actual_heading: Vector3 = robot.heading
			var error := wrapf(atan2(difference.x, -difference.z) - atan2(actual_heading.x, -actual_heading.z), -PI, PI)
			robot.set_drive_input(0.65, clampf(error * 1.1, -0.65, 0.65), 0, false, robot.core.linear_velocity.length() > 4.3)
		if "yard_" + route + "_exit" in markers:
			break
	robot.set_drive_input(0,0,0,false,true)
	await _wait(10)
	_check("yard_entry" in markers and "yard_summit" in markers and "yard_" + route + "_exit" in markers, "native ascent and "+route+" exit")
	if veto:
		_check(awards.is_empty() and robot.recoveries==1 and before==progress.data, "actual same-frame recovery cannot complete circuit")
	else:
		var delta: int = progress.data.balance - before.balance
		var pb: int = progress.data.bests.get(route+":100",0)
		_check(awards.size()==1 and awards[0]==delta and robot.recoveries==0, "single native bank receipt")
		_check(progress.data.completed.get(route,0)==before.completed.get(route,0)+1, "exact route count")
		if not before.completed.has(route):
			_check(delta==pb+expected_bonus, "first route PB excludes circuit reward")
		else:
			_check(delta<=pb and expected_bonus==0, "repeat route never earns circuit bonus")
		_check(progress.state.contains("Yard Circuit")==(expected_bonus>0), "award feedback matches actual payout")
	_check(Store.read(path).data==progress.data, "exact persistent state")
	_check(progress.display_text().contains("Yard Circuit: %d/2" % progress.data.completed.size()), "HUD actual completion count")
	receipts.append({"route":route,"veto":veto,"awards":awards,"balance":progress.data.balance,"bests":progress.data.bests,"completed":progress.data.completed,"recoveries":robot.recoveries})
	progress.free()
	robot.free()
	yard.free()
	await _wait(3)

func _run() -> void:
	var backend := Backend.inspect()
	if not backend.verified_rapier and not "--reference-only" in OS.get_cmdline_user_args():
		quit(2)
		return
	print("CIRCUIT_BACKEND ", JSON.stringify(backend))
	path = "user://rustroll-circuit-test-%d-%d.json" % [OS.get_process_id(), Time.get_ticks_usec()]
	await _leg("west",false,0)
	await _leg("west",false,0)
	await _leg("east",true,0)
	await _leg("east",false,Progress.CIRCUIT_BONUS)
	await _leg("east",false,0)
	print("CIRCUIT_RESULT ",JSON.stringify({"checks":checks,"failures":failures,"legs":receipts,"reference_only":not backend.verified_rapier}))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path+".salvage.json"))
	quit(0 if failures.is_empty() else 1)

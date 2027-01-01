extends SceneTree
const Backend = preload("res://core/backend_probe.gd")
const Yard = preload("res://districts/dismantling_yard.tscn")
const Robot = preload("res://robot/roll_robot.tscn")
const Progress = preload("res://progression/yard_progression.gd")
const Store = preload("res://save/progression_store.gd")
const NavigationCue = preload("res://ui/navigation_cue.gd")
var checks := 0
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, label: String) -> void:
	checks += 1
	print("ROUTE_GUIDANCE ", "PASS " if ok else "FAIL ", label)
	if not ok:
		failures.append(label)

func _wait(n: int) -> void:
	for i in n:
		await physics_frame

func _bearing(robot: Node3D, yard: Node3D, id: String) -> String:
	return NavigationCue.target(robot.core.global_position, robot.heading, yard.markers[id].global_position)

func _run() -> void:
	var backend := Backend.inspect()
	print("ROUTE_GUIDANCE_BACKEND ", JSON.stringify(backend))
	if not backend.verified_rapier:
		quit(2)
		return
	var skip := "--skip-ascent" in OS.get_cmdline_user_args()
	var path := "user://rustroll-route-guidance-%d-%d.json" % [OS.get_process_id(), Time.get_ticks_usec()]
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
	var seen: Dictionary = {}
	var bank: Array = []
	var score_at_finish := [0]
	progress.banked.connect(func(route: String, points: int): bank.append([route, points]))
	yard.marker_reached.connect(func(id: String, _kind: String, _snapshot: Dictionary):
		if id == "yard_entry":
			seen[id] = progress.navigation_text() == "Summit bearing: " + _bearing(robot, yard, "yard_summit")
		elif id == "yard_summit":
			seen[id] = progress.navigation_text() == "Chute bearings: W %s | E %s" % [_bearing(robot, yard, "yard_west_entry"), _bearing(robot, yard, "yard_east_entry")]
		elif id == "yard_west_entry":
			seen[id] = progress.navigation_text() == "West finish bearing: " + _bearing(robot, yard, "yard_west_exit")
		elif id == "yard_west_exit":
			seen[id] = progress.navigation_text()
			score_at_finish[0] = progress._estimated_points())
	robot.set_drive_input(0,0,0,false,true)
	await _wait(120)
	_check(progress.navigation_text() == "Climb entry bearing: " + _bearing(robot, yard, "yard_entry"), "initial cue follows actual entry marker")
	var before: Dictionary = progress.data.duplicate(true)
	for i in 100:
		progress.display_text()
	_check(progress.data == before and progress._run.is_empty() and not FileAccess.file_exists(path), "HUD reads never grant eligibility, points or write a save")
	# Native fixture places the robot on the chute without passing ascent.
	if skip:
		robot.spawn_at(Transform3D(Basis.IDENTITY, Vector3(-3.3, 4.1, -60)))
		await _wait(50)
	robot.set_drive_input(1,0,0,false,false)
	var sampled := false
	for i in range(3000):
		await physics_frame
		if not progress._run.is_empty() and progress._run.meters > 5.0 and not sampled:
			sampled = true
			var prior: Dictionary = progress._run.duplicate(true)
			var old_data: Dictionary = progress.data.duplicate(true)
			var old_save := FileAccess.get_file_as_string(path)
			var report: String = progress.display_text()
			_check(report.contains("West finish bearing: " + _bearing(robot, yard, "yard_west_exit")), "real finish bearing updates during descent")
			_check(report.contains("Score est %d (not banked; PB -)" % (floori(prior.meters) + floori(minf(prior.peak,20.0)*2.0))), "nonbanked score uses actual native motion samples")
			for k in 100:
				progress.display_text()
			_check(progress._run == prior and progress.data == old_data and FileAccess.get_file_as_string(path) == old_save and bank.is_empty(), "live repeated guidance does not change motion ledger or save")
		if seen.has("yard_west_exit"):
			break
	robot.set_drive_input(0,0,0,false,true)
	await _wait(10)
	_check(seen.has("yard_west_exit"), "actual native finish overlap")
	if skip:
		_check(not sampled and bank.is_empty() and progress.data.balance == 0 and not progress.data.summit_earned, "unearned physical finish cannot acquire score")
		_check(progress.navigation_text().begins_with("Climb entry bearing:") and not FileAccess.file_exists(path), "unearned finish cannot leave false guidance or save")
	else:
		_check(seen.get("yard_entry",false) and seen.get("yard_summit",false) and seen.get("yard_west_entry",false), "actual ascent and route overlaps change correct native marker cues")
		_check(sampled and seen["yard_west_exit"] == "Finish pending; checking safe bank", "physical finish displays pending not banked")
		_check(bank.size()==1 and bank[0]==["west",score_at_finish[0]] and progress.data.balance==score_at_finish[0], "score estimate equals legitimate first-route bank, once")
		_check(progress.navigation_text().begins_with("Climb entry bearing:") and Store.read(path).data==progress.data and robot.recoveries==0, "after bank points back to climb; exact durable receipt")
	print("ROUTE_GUIDANCE_RESULT ",JSON.stringify({"checks":checks,"failures":failures,"skip":skip,"bank":bank,"score_at_finish":score_at_finish[0],"actual_markers":seen.keys()}))
	progress.free()
	robot.free()
	yard.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path+".salvage.json"))
	quit(0 if failures.is_empty() else 1)

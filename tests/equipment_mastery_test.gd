extends SceneTree
const Backend = preload("res://core/backend_probe.gd")
const Yard = preload("res://districts/dismantling_yard.tscn")
const Robot = preload("res://robot/roll_robot.tscn")
const Progress = preload("res://progression/yard_progression.gd")
const Store = preload("res://save/progression_store.gd")
const Custody = preload("res://save/salvage_store.gd")
var failures: Array[String] = []
var checks := 0
var path := ""
var expected: Dictionary
func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, label: String) -> void:
	checks += 1
	print("MASTERY ", "PASS " if ok else "FAIL ", label)
	if not ok:
		failures.append(label)

func _wait(n: int) -> void:
	for i in n:
		await physics_frame

func _leg(fitted: bool, fail_write: bool, bonus: int) -> void:
	var yard := Yard.instantiate()
	root.add_child(yard)
	var robot := Robot.instantiate()
	robot.position = yard.START
	root.add_child(robot)
	yard.bind_player(robot.core)
	var progress := Progress.new()
	root.add_child(progress)
	_check(progress.bind(yard, robot, path), "bind actual session")
	var initial: Dictionary = progress.data.duplicate(true)
	var markers: Array[String] = []
	var awards: Array[int] = []
	var before_bytes := [""]
	progress.banked.connect(func(_id: String, points: int): awards.append(points))
	yard.marker_reached.connect(func(id: String, _kind: String, _snapshot: Dictionary):
		markers.append(id)
		if fail_write and id == "yard_west_exit":
			before_bytes[0] = FileAccess.get_file_as_string(path)
			progress.save_path = path + "-absent/blocked.json")
	robot.set_drive_input(0,0,0,false,true)
	await _wait(120)
	_check(is_instance_valid(robot.mounted_skid)==fitted, "native mounted equipment matches selected family")
	robot.set_drive_input(1,0,0,false,false)
	for i in range(3000):
		await physics_frame
		if "yard_west_exit" in markers:
			break
	robot.set_drive_input(0,0,0,false,true)
	await _wait(10)
	_check("yard_entry" in markers and "yard_summit" in markers and "yard_west_entry" in markers and "yard_west_exit" in markers and robot.recoveries==0, "real continuous west descent")
	if fail_write:
		_check(progress.data==initial and awards.is_empty() and FileAccess.get_file_as_string(path)==before_bytes[0], "failed write leaves previous bank byte-identical")
		var held: Dictionary = progress._bank_retry.duplicate(true)
		_check(not held.is_empty() and held.get("versatile",false) and held.get("award",0)==held.get("points",0)+bonus, "accepted native receipt contains mastery reward")
		_check(not progress.retry_pending_bank() and progress._bank_retry==held, "failed retry retains exact receipt")
		progress.save_path=path
		_check(progress.retry_pending_bank() and not progress.retry_pending_bank(), "retry durable once and duplicate rejected")
	var delta: int = progress.data.balance-initial.balance
	var score: int = progress.data.bests.get("west:100:skid" if fitted else "west:100",0)
	_check(awards.size()==1 and awards[0]==delta and delta>bonus and delta-bonus<=score, "actual bank amount includes only due bonus")
	_check(progress.state.contains("Equipment Mastery")==(bonus>0), "only new mastery earns reward feedback")
	_check(progress._route_equipment("west",progress.data.bests)==(3 if fitted else 1) and progress._route_equipment("east",progress.data.bests)==0, "route-local earned family mask")
	_check(progress.display_text().contains("Equipment Mastery: West %d/2 | East 0/2" % (2 if fitted else 1)), "HUD reports actual route mastery")
	_check(Store.read(path).data==progress.data, "persistent exact bank")
	expected=progress.data.duplicate(true)
	progress.free()
	robot.free()
	yard.free()
	await _wait(3)

func _run() -> void:
	var backend := Backend.inspect()
	print("MASTERY_BACKEND ",JSON.stringify(backend))
	if not backend.verified_rapier and not "--reference-only" in OS.get_cmdline_user_args():
		quit(2)
		return
	path="user://rustroll-equipment-mastery-%d-%d.json" % [OS.get_process_id(),Time.get_ticks_usec()]
	await _leg(false,false,0)
	var stock := Custody.fresh()
	stock.parts[1]=Custody.record("mounted",Transform3D(Basis.IDENTITY,Custody.SKID_MOUNT_OFFSET),0.67,Vector3.ZERO,Vector3.ZERO,Custody.SKID_ID)
	_check(Custody.write(path+".salvage.json",stock)==OK,"persist existing mounted skid fixture between sessions")
	await _leg(true,true,Progress.VERSATILITY_BONUS)
	await _leg(true,false,0)
	var probe := Progress.new()
	_check(probe._route_equipment("west",{"west:100:legacy":50,"west:0:legacy":50})==0,"legacy evidence does not establish family")
	_check(probe._route_equipment("west",{"west:100:skid":10,"west:0:skid-serviced":20})==2,"assistance and skid service variants do not duplicate family")
	_check(probe._route_equipment("west",{"west:50":10,"east:50:skid":20})==1,"different routes cannot combine for mastery")
	probe.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path+".salvage.json"))
	print("MASTERY_RESULT ",JSON.stringify({"checks":checks,"failures":failures,"balance":expected.balance,"bests":expected.bests,"reference_only":not backend.verified_rapier}))
	quit(0 if failures.is_empty() else 1)
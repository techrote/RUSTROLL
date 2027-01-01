extends SceneTree
## The actual authored opening, climb and west chute. Each trial scores
## only from real marker/contact/motion callbacks. Negative arms affect
## settlement after the physically achieved finish, never synthesize points.
const Backend = preload("res://core/backend_probe.gd")
const Yard = preload("res://districts/dismantling_yard.tscn")
const Robot = preload("res://robot/roll_robot.tscn")
const Progress = preload("res://progression/yard_progression.gd")
const Store = preload("res://save/progression_store.gd")
var failures: Array[String] = []
var checks := 0
var marks: Array[String] = []
var awards: Array[int] = []
var finish := {}
var finish_text := ""
var before_bytes := ""
func _initialize() -> void:
	call_deferred("_run")
func _check(ok: bool,label: String) -> void:
	checks += 1
	print("DESCENT_RECEIPT ", "PASS " if ok else "FAIL ",label)
	if not ok:
		failures.append(label)
func _wait(n: int) -> void:
	for i in n:
		await physics_frame
func _run() -> void:
	var backend := Backend.inspect()
	if not backend.verified_rapier:
		quit(2)
		return
	print("DESCENT_RECEIPT_BACKEND ",JSON.stringify(backend))
	var veto := "--veto" in OS.get_cmdline_user_args()
	var held := "--held" in OS.get_cmdline_user_args()
	var no_hop := "--no-hop" in OS.get_cmdline_user_args()
	var yard := Yard.instantiate()
	root.add_child(yard)
	var robot := Robot.instantiate()
	robot.position = yard.START
	root.add_child(robot)
	yard.bind_player(robot.core)
	var progress := Progress.new()
	root.add_child(progress)
	var path := "user://rustroll-receipt-%d-%d.json" % [OS.get_process_id(),Time.get_ticks_usec()]
	_check(progress.bind(yard,robot,path) and progress.descent_receipt_text()=="","fresh session has no invented receipt")
	progress.banked.connect(func(_id: String, points: int): awards.append(points))
	yard.marker_reached.connect(func(id: String,_kind: String,_s: Dictionary):
		marks.append(id)
		if id=="yard_west_exit":
			finish = progress._pending.duplicate(true)
			finish_text = progress.descent_receipt_text()
			if veto:
				robot.spawn_at(robot.spawn_pose)
			elif held:
				before_bytes = FileAccess.get_file_as_string(path)
				progress.save_path = path+"-absent/blocked.json")
	robot.set_drive_input(0,0,0,false,false)
	await _wait(120)
	robot.set_drive_input(1,0,0,false,false)
	var charge_frames := 0
	var released := false
	for i in range(2800):
		await physics_frame
		if "yard_west_exit" in marks:
			break
		if not no_hop and not progress._run.is_empty() and not released:
			if charge_frames==0:
				robot.set_drive_input(1,0,0,true,false)
			charge_frames += 1
			if charge_frames>=45:
				robot.set_drive_input(1,0,0,false,false)
				released=true
	robot.set_drive_input(0,0,0,false,true)
	await _wait(10)
	_check("yard_entry" in marks and "yard_summit" in marks and "yard_west_entry" in marks and "yard_west_exit" in marks,"true eligible opening-to-finish native route")
	if finish.is_empty():
		quit(1)
		return
	var b: Dictionary = finish.breakdown
	var expected_hop := 0 if no_hop else 5
	_check(b.base>0 and b.grind==0 and b.landing==expected_hop and b.pair==0 and finish.points==b.base+b.landing,"actual frozen breakdown agrees with score")
	_check(finish_text.begins_with("Pending finish (not credited)") and finish_text.contains("hop %d" % expected_hop) and not finish_text.contains("credited %d" % finish.points),"pending readout never claims credit")
	var pending_print := progress.descent_receipt_text()
	if veto:
		_check(robot.recoveries==1 and awards.is_empty() and progress.data.balance==0 and progress.descent_receipt_text()=="","same-tick veto erases pending readout and bank")
	elif held:
		_check(progress.data.balance==0 and awards.is_empty() and progress._bank_retry.breakdown==b and FileAccess.get_file_as_string(path)==before_bytes,"failure freezes exact earned components without mutating durable bytes")
		_check(pending_print.begins_with("Held finish (not credited)") and pending_print.contains("hop %d" % expected_hop) and not pending_print.contains("credited %d" % finish.points),"held HUD distinguishes earned from credited")
		var retained := progress._bank_retry.duplicate(true)
		_check(not progress.retry_pending_bank() and progress._bank_retry==retained,"failed retry leaves exact receipt intact")
		progress.save_path = path
		_check(progress.retry_pending_bank(),"explicit retry commits ordinary held receipt")
	if not veto:
		var last := progress.descent_receipt_text()
		_check(awards==[finish.points] and progress.data.balance==finish.points and last.begins_with("Last bank West") and last.contains("hop %d" % expected_hop) and last.contains("credited %d" % finish.points),"one truthful credited receipt after durable write")
		_check(progress.display_text().contains(last) and not progress.retry_pending_bank() and awards.size()==1,"normal HUD exposes same receipt and cannot mint on reopen/retry")
		_check(progress._tricks.points()==0 and progress._last_bank_breakdown.breakdown==b,"settle clears observer but retains frozen presentation")
	_check(Store.read(path).data==progress.data,"ordinary native store reopens exact ledger")
	print("DESCENT_RECEIPT_NATIVE ",JSON.stringify({"before":finish_text,"after":progress.descent_receipt_text(),"held_text":pending_print,"breakdown":b,"awards":awards,"balance":progress.data.balance,"checks":checks,"failures":failures,"held":held,"veto":veto,"no_hop":no_hop}))

	var exact_ledger: Dictionary = progress.data.duplicate(true)
	progress.free()
	robot.free()
	yard.free()
	await _wait(3)
	yard=Yard.instantiate()
	root.add_child(yard)
	robot=Robot.instantiate()
	robot.position=yard.START
	root.add_child(robot)
	yard.bind_player(robot.core)
	progress=Progress.new()
	root.add_child(progress)
	_check(progress.bind(yard,robot,path) and progress.data==exact_ledger and progress.descent_receipt_text()=="" and not progress.retry_pending_bank(),"fresh session retains exact ledger without inventing historical payout or replayable receipt")
	print("DESCENT_RECEIPT_REOPEN ",JSON.stringify({"checks":checks,"failures":failures}))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path+".salvage.json"))
	quit(0 if failures.is_empty() else 1)

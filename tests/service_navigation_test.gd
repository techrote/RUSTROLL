extends SceneTree
## User-facing read-only objective selection, actual world nodes/collision geometry.
## Prior bank/certificates and observer stages are explicitly seeded test fixtures;
## this is not a replay or proof of earning those physical receipts.
const Backend = preload("res://core/backend_probe.gd")
const Yard = preload("res://districts/dismantling_yard.tscn")
const Robot = preload("res://robot/roll_robot.tscn")
const Progress = preload("res://progression/yard_progression.gd")
const Store = preload("res://save/progression_store.gd")
const HUD = preload("res://ui/progression_hud.gd")
const Waypoint = preload("res://ui/service_navigation.gd")
const Cue = preload("res://ui/navigation_cue.gd")
const Link = preload("res://world/banked_link.gd")
var checks := 0
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, label: String) -> void:
	checks += 1
	print("SERVICE_NAV ", "PASS " if ok else "FAIL ", label)
	if not ok:
		failures.append(label)

func _event(echo := false, ctrl := false) -> InputEventKey:
	var ev := InputEventKey.new()
	ev.physical_keycode = KEY_P
	ev.pressed = true
	ev.echo = echo
	ev.ctrl_pressed = ctrl
	return ev

func _cue(robot: Node3D, point: Vector3) -> String:
	return Cue.target(robot.core.global_position, robot.heading, point)

func _run() -> void:
	var backend := Backend.inspect()
	print("SERVICE_NAV_BACKEND ", JSON.stringify(backend))
	if not backend.verified_rapier and not "--reference-only" in OS.get_cmdline_user_args():
		quit(2)
		return
	var path := "user://rustroll-service-nav-%d-%d.json" % [OS.get_process_id(), Time.get_ticks_usec()]
	var yard := Yard.instantiate()
	root.add_child(yard)
	var robot := Robot.instantiate()
	robot.position = yard.START
	root.add_child(robot)
	yard.bind_player(robot.core)
	var progress := Progress.new()
	root.add_child(progress)
	progress.bind(yard,robot,path)
	yard.bind_shortcut(robot, progress)
	var hud := HUD.new()
	root.add_child(hud)
	hud.attach(progress)
	robot.set_drive_input(0,0,0,false,true)
	await physics_frame
	await physics_frame
	var banks := []
	progress.banked.connect(func(route: String, points: int): banks.append([route,points]))
	_check(progress.service_navigation_text() == "Track: bank a descent first" and not FileAccess.file_exists(path), "unbanked Auto cannot suggest service credit")
	_check(progress.service_navigation_text("Collector") == "Track: bank a descent first", "manual selection cannot bypass first bank")
	# Explicit validated prerequisite ledger for read-only fixture.
	var seed := Store.fresh()
	seed.summit_earned = true
	seed.completed.west = 1
	seed.bests["west:50"] = 40
	seed.balance = 70
	progress.data = Store.normalize(seed)
	_check(Store.write(path,progress.data) == OK, "fixture prior bank durably saved")
	var freight := progress.service_navigation_text()
	_check(freight.contains("Track Freight") and freight.ends_with(_cue(robot,yard.surfaces.freight_lower_dock.body.to_global(Vector3.UP*.22))), "Auto prioritizes affordable actual freight dock")
	_check(progress.service_navigation_text("Reclaimer") == "Track Reclaimer: certify Scrap Transfer first", "Reclaimer respects prerequisite")
	_check(progress.service_navigation_text("Collector") == "Track Collector: certify Reclaimer first", "Collector respects prerequisite")
	_check(progress.service_navigation_text("Scrap").ends_with(_cue(robot,yard.scrap_shuttle.cart.global_position)), "live shuttle bearing uses actual cart")
	var first_cart := progress.service_navigation_text("Scrap")
	# Test-only move a live native body, not a service completion witness.
	yard.scrap_shuttle.cart.global_position += Vector3(4,0,0)
	_check(progress.service_navigation_text("Scrap") != first_cart and progress.service_navigation_text("Scrap").ends_with(_cue(robot,yard.scrap_shuttle.cart.global_position)), "changed actual cart location changes bearing")
	for i in 3:
		progress._scrap_service.stage = i+1
		var ids := ["scrap_court_exit","scrap_return_link","scrap_return"]
		_check(progress.service_navigation_text("Scrap").ends_with(_cue(robot,yard.surfaces[ids[i]].body.to_global(Vector3.UP*.22))), "Scrap stage %d selects actual deck" % (i+1))
	_check(progress.service_navigation_text() == progress.service_navigation_text("Scrap"), "Auto does not interrupt a physically started service for a freight purchase")
	progress._has_entry = true
	_check(progress.service_navigation_text() == "Track: complete current descent", "Auto prioritizes active ascent")
	progress._has_entry = false
	progress._scrap_service.stage = 4
	_check(progress.service_navigation_text("Scrap").ends_with("Checking durable bank"), "finish pending is not a waypoint")
	progress._scrap_service.reset()
	progress.data.unlocks = [Store.LIFT_ID,Store.SCRAP_SERVICE_ID]
	_check(progress.service_navigation_text().contains("Track Reclaimer") and progress.service_navigation_text().ends_with(_cue(robot,yard.reclaimer_drum.global_position)), "after durable Scrap, Auto tracks real Reclaimer drum")
	for i in 3:
		progress._reclaimer.stage = i+1
		var ids := ["reclaimer_bottom","reclaimer_return","scrap_court_exit"]
		_check(progress.service_navigation_text("Reclaimer").ends_with(_cue(robot,yard.surfaces[ids[i]].body.to_global(Vector3.UP*.22))), "Reclaimer stage %d selects actual surface" % (i+1))
	progress._reclaimer.reset()
	progress.data.unlocks.append(Store.RECLAIMER_SERVICE_ID)
	_check(progress.service_navigation_text().ends_with(_cue(robot,yard.surfaces.countergrade_crest.body.to_global(Vector3.UP*.22))), "Auto progresses to physical Countergrade crest")
	progress._collector.stage = 1
	for i in 11:
		progress._collector.next_span = i
		var native_target := Waypoint.span_target(yard,i)
		var independent_midpoint: Vector3 = yard.banked_link.to_global((Link.CENTRES[i]+Link.CENTRES[i+1])*.5)
		_check(native_target.is_finite() and native_target.distance_to(independent_midpoint)<1.25 and native_target.distance_to(yard.banked_link.global_position)>10.0 and progress.service_navigation_text("Collector").ends_with(_cue(robot,native_target)), "Collector span %d bearing follows physical prism not shared body origin" % (i+1))
	progress._collector.stage = 2
	_check(progress.service_navigation_text("Collector").ends_with(_cue(robot,yard.surfaces.reclaimer_return_turn.body.to_global(Vector3.UP*.22))), "complete spans target original catch")
	progress._collector.stage = 3
	_check(progress.service_navigation_text("Collector").contains("drive inward upright"), "catch stage shows required action")
	progress._collector.stage = 1
	progress._collector.next_span = 2
	yard.banked_link.sections[2].collision_layer = 0
	_check(progress.service_navigation_text("Collector").ends_with("bearing unavailable"), "disabled physical section fails closed instead of invented coordinate")
	yard.banked_link.sections[2].collision_layer = 1
	progress._collector_held = true
	_check(progress.service_navigation_text("Scrap") == "Track: service accepted; U retries bank", "held transaction dominates manual focus")
	progress._collector_held = false
	progress.data.unlocks.append(Store.COLLECTOR_SERVICE_ID)
	_check(Store.write(path,progress.data) == OK, "fixture full passport durably saved")
	_check(progress.service_navigation_text() == "Track: service passport complete; select practice with P", "completed passport shows completion rather than another reward")
	_check(progress.service_navigation_text("Collector").contains("certified practice") and progress.service_navigation_text("Collector").ends_with(_cue(robot,yard.surfaces.countergrade_crest.body.to_global(Vector3.UP*.22))), "certified practice starts at real crest not old stage")
	_check(progress.service_navigation_text("Freight").contains("restored"), "restored shortcut stays discoverable")
	var data_before: Dictionary = progress.data.duplicate(true)
	var save_before := FileAccess.get_file_as_string(path)
	var custody_before: Dictionary = progress.salvage.roster.duplicate(true)
	var all_modes: Array[String] = []
	for i in 5:
		hud._process(0.0)
		var mode: String = Waypoint.MODES[hud.service_focus_index]
		all_modes.append(mode)
		_check(hud.text.contains("P track [" + mode + "]") and hud.text.contains(progress.service_navigation_text(mode)), "HUD actual selected mode " + mode)
		hud._unhandled_key_input(_event())
	_check(all_modes == Waypoint.MODES and hud.service_focus_index == 0, "ordinary P cycles all modes and returns to Auto")
	hud._unhandled_key_input(_event(true))
	hud._unhandled_key_input(_event(false,true))
	_check(hud.service_focus_index == 0, "echo and modified P do not cycle")
	for i in 100:
		hud._process(0)
		hud._unhandled_key_input(_event())
	_check(progress.data == data_before and progress.salvage.roster == custody_before and FileAccess.get_file_as_string(path)==save_before and banks.is_empty() and progress._run.is_empty(), "repeated tracking never changes bank, custody, save, run or emits award")
	progress.save_ok = false
	_check(progress.service_navigation_text("Collector") == "Track: save unavailable; service credit disabled", "unavailable save reflected in tracker")
	print("SERVICE_NAV_RESULT ",JSON.stringify({"checks":checks,"failures":failures,"backend":backend,"modes":all_modes}))
	hud.free()
	progress.free()
	robot.free()
	yard.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path+".salvage.json"))
	quit(0 if failures.is_empty() else 1)

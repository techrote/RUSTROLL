extends SceneTree
const Backend = preload("res://core/backend_probe.gd")
const Yard = preload("res://districts/dismantling_yard.tscn")
const Robot = preload("res://robot/roll_robot.tscn")
const Progress = preload("res://progression/yard_progression.gd")
const Store = preload("res://save/salvage_store.gd")
var checks := 0
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool,label: String) -> void:
	checks += 1
	print("WORKSHOP ","PASS " if ok else "FAIL ",label)
	if not ok:
		failures.append(label)

func _wait(n: int) -> void:
	for i in n:
		await physics_frame

func _make_session(path: String) -> Dictionary:
	var yard := Yard.instantiate()
	root.add_child(yard)
	var robot := Robot.instantiate()
	robot.position = yard.START
	root.add_child(robot)
	yard.bind_player(robot.core)
	var progress := Progress.new()
	root.add_child(progress)
	progress.bind(yard,robot,path)
	robot.set_drive_input(0,0,0,false,true)
	return {"yard":yard,"robot":robot,"progress":progress,"salvage":progress.salvage}

func _free_session(s: Dictionary) -> void:
	s.progress.free()
	s.robot.free()
	s.yard.free()

func _approach(robot: Node3D, point: Vector3, offset := 1.05) -> void:
	# Local fixture positions the actor near the observed item, not the part.
	# Actual contact, settling, reach and clearance remain native queries.
	robot.spawn_at(Transform3D(Basis.IDENTITY,Vector3(point.x,0.95,point.z+offset)))
	await _wait(100)

func _two_ids() -> bool:
	var actual := []
	for body in get_nodes_in_group("rustroll_salvage"):
		actual.append(body.get_meta("part_id"))
	actual.sort()
	return actual == Store.IDS.duplicate() # IDs authored in lexical order.

func _run() -> void:
	var backend := Backend.inspect()
	if not backend.verified_rapier and not "--reference-only" in OS.get_cmdline_user_args():
		quit(2)
		return
	print("WORKSHOP_BACKEND ",JSON.stringify(backend))
	var path := "user://rustroll-workshop-test-%d-%d.json" % [OS.get_process_id(),Time.get_ticks_usec()]
	var custody := path+".salvage.json"
	var old := Store.record("loose",Transform3D(Basis.IDENTITY,Store.START),0.42)
	var f := FileAccess.open(custody,FileAccess.WRITE)
	f.store_string(JSON.stringify(old))
	f.close()
	_check(Store.read(custody).reason=="migrate_v1","legacy v1 recognized")
	var s := _make_session(path)
	var robot: Node3D = s.robot
	var salvage: Node3D = s.salvage
	await _wait(100)
	var r := Store.read(custody)
	_check(r.ok and r.reason=="loaded" and r.roster.parts.size()==2 and absf(r.data.condition-0.42)<0.001 and absf(r.roster.parts[1].condition-0.67)<0.001,"legacy condition retained and v2 written once")
	_check(_two_ids(),"one actual body per authored ID")
	_check(not salvage.bind(robot,custody) and _two_ids(),"duplicate bind does not create new bodies")
	var roller: RigidBody3D = salvage.bodies[Store.ID]
	var skid: RigidBody3D = salvage.bodies[Store.SKID_ID]
	var roller_instance := roller.get_instance_id()
	var skid_instance := skid.get_instance_id()
	_check(not salvage.collect(Store.SKID_ID),"remote second part refused")
	await _approach(robot,roller.global_position)
	_check(salvage.collect() and salvage.carried_id()==Store.ID and not roller.visible and skid.visible,"nearest roller occupies only carry slot")
	await _approach(robot,skid.global_position)
	_check(not salvage.collect(Store.SKID_ID) and salvage.carried_id()==Store.ID,"nearby second pickup refused when carrying")
	await _approach(robot,Store.workshop_slot(Store.SKID_ID))
	_check(not salvage.store_at_workshop() and salvage.carried_id()==Store.ID,"wrong workshop bay refused")
	await _approach(robot,Store.workshop_slot(Store.ID))
	var block := StaticBody3D.new()
	block.position=Store.workshop_slot(Store.ID)
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size=Vector3(0.7,0.5,0.7)
	col.shape=shape
	block.add_child(col)
	root.add_child(block)
	await _wait(3)
	_check(not salvage.store_at_workshop() and salvage.carried_id()==Store.ID,"occupied bay refuses transaction")
	block.free()
	await _wait(3)
	_check(salvage.store_at_workshop() and salvage.carried_id().is_empty() and roller.freeze and roller.visible and roller.get_instance_id()==roller_instance and roller.global_position.distance_to(Store.workshop_slot(Store.ID))<0.001,"roller physically parked in matching bay")
	await _approach(robot,skid.global_position)
	_check(salvage.collect() and salvage.carried_id()==Store.SKID_ID and not skid.visible and roller.visible,"second distinct part can be gathered")
	await _approach(robot,Store.workshop_slot(Store.SKID_ID))
	_check(salvage.store_at_workshop() and skid.freeze and skid.visible and skid.get_instance_id()==skid_instance and _two_ids(),"second part parked without replacing first")
	_check(not salvage.store_at_workshop() and salvage.carried_id().is_empty(),"repeat storage cannot duplicate")
	r=Store.read(custody)
	_check(r.ok and r.roster.parts[0].state=="stored" and r.roster.parts[1].state=="stored","both parked records atomically persisted")
	var bad: Dictionary=r.roster.duplicate(true)
	bad.parts[1]=bad.parts[0].duplicate(true)
	_check(Store.write(custody,bad)!=OK and Store.read(custody).roster==r.roster,"duplicate ID cannot overwrite valid ledger")
	bad=r.roster.duplicate(true)
	bad.parts.pop_back()
	_check(Store.write(custody,bad)!=OK,"missing part cannot overwrite valid ledger")
	bad=r.roster.duplicate(true)
	bad.parts[0].state="carried"
	bad.parts[1].state="carried"
	_check(Store.write(custody,bad)!=OK,"two carried identities rejected")
	bad=r.roster.duplicate(true)
	bad.parts[1].position[0]+=1
	_check(Store.write(custody,bad)!=OK,"forged workshop pose rejected")
	_free_session(s)
	await _wait(2)
	s=_make_session(path)
	robot=s.robot
	salvage=s.salvage
	roller=salvage.bodies[Store.ID]
	skid=salvage.bodies[Store.SKID_ID]
	_check(_two_ids() and roller.freeze and skid.freeze and roller.visible and skid.visible and skid.global_position.distance_to(Store.workshop_slot(Store.SKID_ID))<0.001,"reload restores both parked unique identities")
	await _approach(robot,skid.global_position)
	_check(salvage.collect() and salvage.carried_id()==Store.SKID_ID and roller.visible and roller.freeze,"parked skid can be reclaimed independently")
	var id_before := skid.get_instance_id()
	_check(salvage.release_spare() and skid.get_instance_id()==id_before and skid.visible and not skid.freeze,"release reuses physical skid")
	var release_y := skid.global_position.y
	await _wait(100)
	_check(skid.global_position.y<release_y-0.25 and roller.freeze and roller.global_position.distance_to(Store.workshop_slot(Store.ID))<0.001,"released skid falls while stored roller remains")
	salvage.checkpoint()
	r=Store.read(custody)
	_check(r.ok and r.roster.parts[0].state=="stored" and r.roster.parts[1].state=="loose" and Store.pose(r.roster.parts[1]).origin.distance_to(skid.global_position)<0.1,"one stored and one loose pose survive same checkpoint")
	# Eject the loose skid from the unobstructed west edge of the opening.
	# Its recovery must use its own tray, without moving the parked roller.
	skid.apply_central_impulse(Vector3(-36,8,0))
	for i in 500:
		await physics_frame
		if salvage.roster.parts[1].state=="tray":
			break
	await _wait(80)
	_check(salvage.roster.parts[1].state=="tray" and skid.global_position.distance_to(Store.SKID_TRAY)<0.5 and roller.global_position.distance_to(Store.workshop_slot(Store.ID))<0.001 and _two_ids(),"skid offworld recovery uses its distinct tray and preserves the stored roller")
	r=Store.read(custody)
	_check(r.ok and r.roster.parts[1].state=="tray" and r.roster.parts[0].state=="stored","distinct tray identity persisted")
	_check(s.progress.data.balance==0 and s.progress.data.completed.is_empty(),"workshop cannot award bank points")
	_free_session(s)
	await _wait(2)
	# An invalid V2 must be preserved, not interpreted as initial stock.
	bad=r.roster.duplicate(true)
	bad.parts.pop_back()
	f=FileAccess.open(custody,FileAccess.WRITE)
	f.store_string(JSON.stringify(bad))
	f.close()
	var invalid_text:=FileAccess.get_file_as_string(custody)
	s=_make_session(path)
	_check(not s.salvage.enabled and get_nodes_in_group("rustroll_salvage").is_empty() and FileAccess.get_file_as_string(custody)==invalid_text,"incomplete v2 fails closed without regenerating any part")
	_free_session(s)
	print("WORKSHOP_RESULT ",JSON.stringify({"checks":checks,"failures":failures,"reference_only":not backend.verified_rapier}))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(custody))
	quit(0 if failures.is_empty() else 1)

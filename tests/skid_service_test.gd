extends SceneTree
## Native earn + local workshop transaction and matched physical broadphase.
const Backend = preload("res://core/backend_probe.gd")
const Yard = preload("res://districts/dismantling_yard.tscn")
const Robot = preload("res://robot/roll_robot.tscn")
const Progress = preload("res://progression/yard_progression.gd")
const Store = preload("res://save/salvage_store.gd")
const Ledger = preload("res://save/progression_store.gd")
var checks := 0
var failures: Array[String] = []
var reached: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, label: String) -> void:
	checks += 1
	print("SERVICE ", "PASS " if ok else "FAIL ",label)
	if not ok:
		failures.append(label)

func _wait(n: int) -> void:
	for i in n:
		await physics_frame

func _session(path: String) -> Dictionary:
	var yard := Yard.instantiate()
	root.add_child(yard)
	var robot := Robot.instantiate()
	robot.position = yard.START
	root.add_child(robot)
	yard.bind_player(robot.core)
	var progress := Progress.new()
	root.add_child(progress)
	progress.bind(yard,robot,path)
	yard.marker_reached.connect(func(id: String,_kind: String,_snap: Dictionary): reached.append(id))
	robot.set_drive_input(0,0,0,false,true)
	return {"yard":yard,"robot":robot,"progress":progress,"salvage":progress.salvage}

func _free_session(s: Dictionary) -> void:
	s.progress.free()
	s.robot.free()
	s.yard.free()

func _approach(robot: Node3D, point: Vector3) -> void:
	# The local workshop test uses a documented spawn fixture near the item,
	# not a pose setter for the part or a forged run. Native settling,
	# proximity, visibility, grounding and collision queries still decide.
	robot.spawn_at(Transform3D(Basis.IDENTITY,Vector3(point.x,0.95,point.z+1.05)))
	await _wait(100)

func _block(point: Vector3, size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = point
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	col.shape = shape
	body.add_child(col)
	root.add_child(body)
	return body

func _extension_contact(robot: Node3D) -> bool:
	# Point in new length increment, outside stock pad and stock core shell.
	var query := PhysicsShapeQueryParameters3D.new()
	var probe := SphereShape3D.new()
	probe.radius = 0.008
	query.shape = probe
	query.margin = 0.001
	query.collision_mask = 2
	query.transform = Transform3D(Basis.IDENTITY, robot.skid_mount_pose() * Vector3(0,0,0.245))
	for hit in root.get_world_3d().direct_space_state.intersect_shape(query):
		if hit.collider == robot.core:
			return true
	return false

func _clean(path: String) -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path+".salvage.json"))

func _run() -> void:
	var backend := Backend.inspect()
	if not backend.verified_rapier and not "--reference-only" in OS.get_cmdline_user_args():
		quit(2)
		return
	print("SERVICE_BACKEND ",JSON.stringify(backend))
	var prefix := "user://rustroll-service-%d-%d" % [OS.get_process_id(),Time.get_ticks_usec()]
	var path := prefix+"-unearned.json"
	var negative_roster := Store.fresh()
	negative_roster.parts[1] = Store.record("stored",Transform3D(Basis.IDENTITY,Store.workshop_slot(Store.SKID_ID)),0.67,Vector3.ZERO,Vector3.ZERO,Store.SKID_ID)
	_check(Store.write(path+".salvage.json",negative_roster)==OK,"fresh parked skid local control")
	var s := _session(path)
	var robot: Node3D = s.robot
	var salvage: Node3D = s.salvage
	var skid: RigidBody3D = salvage.bodies[Store.SKID_ID]
	await _approach(robot,Store.workshop_slot(Store.SKID_ID))
	_check(robot.grounded and not salvage.service_stored_skid() and salvage.notice.contains("first banked") and skid.get_node("Shape").shape.size==salvage.SKID_SIZE and salvage.roster.parts[1].condition==0.67,"unearned grounded request leaves exact stock geometry and condition")
	_check(salvage.collect(Store.SKID_ID) and salvage.toggle_skid() and robot.mounted_skid==skid and s.progress._profile()=="100:skid","unearned service cannot strand spare; stock remains fit-compatible")
	await _wait(3)
	_check(not _extension_contact(robot),"native probe outside original fitted pad")
	_free_session(s)
	_clean(path)
	await _wait(3)
	path = prefix+"-earned.json"
	s = _session(path)
	robot = s.robot
	salvage = s.salvage
	skid = salvage.bodies[Store.SKID_ID]
	reached.clear()
	await _wait(100)
	# Genuine normal-input route from initial spawn. No marker or bank writes.
	for i in range(3000):
		await physics_frame
		var p: Vector3 = robot.core.global_position
		var err := wrapf(atan2((-3.3 if p.z < -48 else 0.0)-p.x,14.0)-atan2(robot.heading.x,-robot.heading.z),-PI,PI)
		robot.set_drive_input(0.30 if p.z < -87 else 0.8,clampf(err*1.1,-0.65,0.65),0,false,robot.core.linear_velocity.length()>(2.5 if p.z < -87 else 5.0))
		if "yard_west_exit" in reached:
			break
	robot.set_drive_input(0,0,0,false,true)
	await _wait(3)
	var banked: Dictionary = s.progress.data.duplicate(true)
	_check("yard_west_exit" in reached and "yard_summit" in reached and banked.balance>0 and banked.completed.get("west",0)==1 and robot.recoveries==0 and salvage.service_available(),"first actual descent opens service")
	if not failures.is_empty():
		print("SERVICE_RESULT ", JSON.stringify({"checks":checks,"failures":failures}))
		quit(1)
		return
	# Local station fixture after the real bank; not proof of return traversal.
	await _approach(robot,skid.global_position)
	_check(salvage.collect(Store.SKID_ID),"collect actual finite skid")
	await _approach(robot,Store.workshop_slot(Store.SKID_ID))
	_check(salvage.store_at_workshop() and skid.freeze and skid.visible,"real bay physically parks skid")
	var identity := skid.get_instance_id()
	var collider: CollisionShape3D = skid.get_node("Shape")
	var stock: Dictionary = salvage.roster.duplicate(true)
	_check(collider.shape.size==salvage.SKID_SIZE and not salvage.skid_serviced(),"stock collider unchanged until transaction")
	# Intersect only enlarged rear envelope, not original parked pad.
	var blocker := _block(Store.workshop_slot(Store.SKID_ID)+Vector3(0,0,0.285),Vector3(0.03,0.03,0.02))
	await _wait(2)
	_check(not salvage.service_stored_skid() and salvage.notice.contains("clearance") and collider.shape.size==salvage.SKID_SIZE and salvage.roster==stock,"blocked enlargement leaves original pad and record")
	blocker.free()
	await _wait(3)
	var real_path: String = salvage.path
	salvage.path="user://missing-service-dir/failed.json"
	_check(not salvage.service_stored_skid() and collider.shape.size==salvage.SKID_SIZE and salvage.roster==stock,"failed durable write cannot mutate geometry")
	salvage.path=real_path
	_check(salvage.service_stored_skid() and salvage.skid_serviced() and collider.shape.size==salvage.SERVICED_SKID_SIZE and skid.get_instance_id()==identity and Store.read(real_path).roster==salvage.roster,"one successful service durably expands same physical collider")
	_check(not salvage.service_stored_skid() and salvage.roster.parts.size()==2 and s.progress.data==banked,"repeat service no-op with finite identities and no additional bank")
	_check(salvage.collect(Store.SKID_ID) and salvage.toggle_skid() and collider.get_parent()==robot.core and skid.get_instance_id()==identity and s.progress._profile()=="100:skid-serviced","same serviced part mounts and selects separate PB bucket")
	await _wait(3)
	_check(_extension_contact(robot),"native probe hits actual restored fitted pad outside old volume")
	# Both shapes must deploy and stow from normal flat workshop floor.
	robot.set_skid_input(true)
	await _wait(8)
	_check(robot.skid_deployed and not robot.skid_blocked,"serviced pad can still deploy at actual workshop apron")
	robot.set_skid_input(false)
	await _wait(8)
	_check(not robot.skid_deployed,"serviced pad can still stow")
	_check(s.progress.display_text().contains("PB Serviced skid") and s.progress.display_text().contains("West –") and s.progress.data.bests.has("west:100"),"serviced HUD does not borrow bare PB")
	var probe_ledger := Ledger.fresh()
	probe_ledger.summit_earned=true
	probe_ledger.completed.west=1
	probe_ledger.bests["west:100:skid"]=48
	probe_ledger.bests["west:100:skid-serviced"]=52
	_check(Ledger.normalize(probe_ledger)==probe_ledger,"strict ledger allows independent worn and serviced PBs")
	_free_session(s)
	await _wait(3)
	s = _session(path)
	robot=s.robot
	salvage=s.salvage
	await _wait(100)
	skid=salvage.bodies[Store.SKID_ID]
	_check(salvage.skid_serviced() and skid==robot.mounted_skid and robot.skid_shape.shape.size==salvage.SERVICED_SKID_SIZE and s.progress._profile()=="100:skid-serviced" and s.progress.data==banked,"reopen mounted service geometry and actual bank")
	_check(_extension_contact(robot) and get_nodes_in_group("rustroll_salvage").size()==2,"native expanded volume persists without new body")
	_free_session(s)
	_clean(path)
	print("SERVICE_RESULT ",JSON.stringify({"checks":checks,"failures":failures,"actual_banked":banked.balance,"reference_only":not backend.verified_rapier}))
	quit(0 if failures.is_empty() else 1)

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

func _check(ok: bool, label: String) -> void:
	checks += 1
	print("EXCHANGE ", "PASS " if ok else "FAIL ", label)
	if not ok: failures.append(label)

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
	var progression := Progress.new()
	root.add_child(progression)
	progression.bind(yard,robot,path)
	robot.set_drive_input(0,0,0,false,true)
	return {"yard":yard,"robot":robot,"progress":progression,"salvage":progression.salvage}

func _free_session(s: Dictionary) -> void:
	s.progress.free()
	s.robot.free()
	s.yard.free()

func _approach(robot: Node3D,p: Vector3) -> void:
	# Place only the actor at the local fixture's intended approach; actual
	# grounded, ray, settled-body, collider and gravity checks are native.
	robot.spawn_at(Transform3D(Basis.IDENTITY,Vector3(p.x,0.95,p.z+1.05)))
	await _wait(100)

func _two_ids() -> bool:
	var actual := []
	for b in get_nodes_in_group("rustroll_salvage"):
		actual.append(b.get_meta("part_id"))
	actual.sort()
	return actual == Store.IDS.duplicate()

func _run() -> void:
	var backend := Backend.inspect()
	print("EXCHANGE_BACKEND ",JSON.stringify(backend))
	if not backend.verified_rapier and not "--reference-only" in OS.get_cmdline_user_args():
		quit(2)
		return
	var path := "user://exchange-test-%d-%d.json" % [OS.get_process_id(),Time.get_ticks_usec()]
	var custody := path+".salvage.json"
	var s := _make_session(path)
	var robot: Node3D = s.robot
	var salvage: Node3D = s.salvage
	await _wait(100)
	_check(_two_ids() and not salvage.exchange_loose(),"empty carry refused; exactly two authored bodies")
	var roller: RigidBody3D = salvage.bodies[Store.ID]
	var skid: RigidBody3D = salvage.bodies[Store.SKID_ID]
	var rid: int=roller.get_instance_id()
	var sid: int=skid.get_instance_id()
	await _approach(robot,roller.global_position)
	_check(salvage.collect(Store.ID),"native nearby roller collected")
	_check(not salvage.exchange_loose() and salvage.carried_id()==Store.ID,"remote exchange refused")
	await _approach(robot,skid.global_position)
	print("EXCHANGE_STATE ",JSON.stringify({"p":str(robot.core.global_position),"target":str(skid.global_position),"grounded":robot.grounded,"probe":str(salvage._exchange_probe()),"vel":str(robot.core.linear_velocity),"spin":str(skid.angular_velocity)}))
	_check(salvage._exchange_probe().status=="ready" and "O exchange" in salvage.display_text(),"actual ready HUD when stopped near settled target")
	_check(not salvage.collect(Store.SKID_ID),"ordinary collect still refuses second carry")
	var prior: Dictionary=salvage.roster.duplicate(true)
	var site: Vector3=skid.global_position
	# Clear ray still reaches target centre, but a side shelf overhang blocks
	# the outgoing larger body at every permitted vertical lift.
	var blocker:=StaticBody3D.new()
	blocker.collision_layer=1
	blocker.position=site+Vector3(.245,.39,0)
	var col:=CollisionShape3D.new()
	var shape:=BoxShape3D.new()
	shape.size=Vector3(.10,.45,.60)
	col.shape=shape
	blocker.add_child(col)
	root.add_child(blocker)
	await _wait(3)
	_check(salvage._pickup_status(Store.SKID_ID)=="ready","matched obstruction preserves actual pickup ray")
	_check(salvage._exchange_probe().status=="exchange clearance blocked","native outgoing-shape blocker rejects every candidate")
	_check(not salvage.exchange_loose() and salvage.carried_id()==Store.ID and not roller.visible and skid.visible,"blocked exchange leaves custody and colliders")
	blocker.free()
	await _wait(3)
	_check(salvage._exchange_probe().status=="ready","cleared real blocker restores eligibility")
	var before:=FileAccess.get_file_as_string(custody)
	var before_roster:Dictionary=salvage.roster.duplicate(true)
	var valid_path:String=salvage.path
	salvage.path=custody+"/cannot-write"
	_check(not salvage.exchange_loose() and salvage.roster==before_roster and salvage.carried_id()==Store.ID and not roller.visible and skid.visible,"failed atomic write changes neither body nor roster")
	salvage.path=valid_path
	_check(FileAccess.get_file_as_string(custody)==before,"failed write retains exact durable bytes")
	site=skid.global_position
	_check(salvage.exchange_loose() and salvage.carried_id()==Store.SKID_ID and roller.visible and not skid.visible,"clear field exchange transfers both identities")
	_check(roller.get_instance_id()==rid and skid.get_instance_id()==sid and _two_ids() and not roller.freeze and skid.freeze,"same native bodies, one carry slot")
	_check(Vector2(roller.global_position.x,roller.global_position.z).distance_to(Vector2(site.x,site.z))<.001 and roller.global_position.y>site.y and roller.global_position.y<=site.y+.321,"released part at actual recovery site and bounded lift")
	var durable:=Store.read(custody)
	_check(durable.ok and durable.roster.parts[0].state=="loose" and durable.roster.parts[1].state=="carried" and absf(durable.roster.parts[0].condition-.83)<.001 and absf(durable.roster.parts[1].condition-.67)<.001,"single persisted two-item handoff retains wear")
	await _wait(120)
	salvage.checkpoint()
	var landed:Vector3=roller.global_position
	_check(landed.distance_to(site)<.55 and _two_ids(),"outgoing body settles physically near original site")
	_free_session(s)
	await _wait(2)
	s=_make_session(path)
	salvage=s.salvage
	robot=s.robot
	roller=salvage.bodies[Store.ID]
	skid=salvage.bodies[Store.SKID_ID]
	_check(salvage.carried_id()==Store.SKID_ID and not skid.visible and roller.visible and roller.global_position.distance_to(landed)<.05 and _two_ids(),"ordinary reopen restores exact custody and released recovery position")
	await _wait(100)
	await _approach(robot,roller.global_position)
	_check(salvage.exchange_loose() and salvage.carried_id()==Store.ID and _two_ids(),"reverse field exchange restores opposite custody without duplication")
	_free_session(s)
	await _wait(2)
	print("EXCHANGE_RESULT ",JSON.stringify({"checks":checks,"failures":failures,"backend":backend,"landed":str(landed)}))
	quit(0 if failures.is_empty() else 1)


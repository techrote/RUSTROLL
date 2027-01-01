extends SceneTree
const Backend = preload("res://core/backend_probe.gd")
const Yard = preload("res://districts/dismantling_yard.tscn")
const Robot = preload("res://robot/roll_robot.tscn")
const Progress = preload("res://progression/yard_progression.gd")
const Store = preload("res://save/salvage_store.gd")
var count := 0
var failures: Array[String] = []
func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, label: String) -> void:
	count += 1
	print("RECOVERY ", "PASS " if ok else "FAIL ", label)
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

func _block() -> StaticBody3D:
	var block := StaticBody3D.new()
	block.position = Store.TRAY
	block.collision_layer = 1
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(0.8,0.7,0.8)
	col.shape = shape
	block.add_child(col)
	root.add_child(block)
	return block

func _run() -> void:
	var backend := Backend.inspect()
	if not backend.verified_rapier and not "--reference-only" in OS.get_cmdline_user_args():
		quit(2)
		return
	print("RECOVERY_BACKEND ", JSON.stringify(backend))
	var path := "user://rustroll-blocked-recovery-%d-%d.json" % [OS.get_process_id(),Time.get_ticks_usec()]
	var custody := path + ".salvage.json"
	var seed := Store.fresh()
	# Explicit test fixture save—not a player route. Release a real native
	# rigid body below the apron, still inside the recovery threshold, and
	# leave the unrelated skid physically stored in its own distinct bay.
	seed.parts[0] = Store.record("loose",Transform3D(Basis.IDENTITY,Vector3(70,-5,0)),0.42)
	seed.parts[1] = Store.record("stored",Transform3D(Basis.IDENTITY,Store.workshop_slot(Store.SKID_ID)),0.67,Vector3.ZERO,Vector3.ZERO,Store.SKID_ID)
	_check(Store.write(custody,seed)==OK,"valid saved fixture contains two finite identities")
	var block := _block()
	var s := _make_session(path)
	var salvage: Node3D = s.salvage
	var roller: RigidBody3D = salvage.body
	var first := roller.get_instance_id()
	var start := roller.global_position.y
	await _wait(20)
	_check(roller.global_position.y<start-.1 and salvage.data.state=="loose","native body falls before reaching recovery threshold")
	for i in 150:
		await physics_frame
		if salvage.data.state=="recovery_pending":
			break
	_check(salvage.data.state=="recovery_pending" and roller.get_instance_id()==first and roller.freeze and not roller.visible and roller.collision_layer==0 and roller.collision_mask==0,"occupied tray queues same body without overlap")
	var pending := Store.read(custody)
	_check(pending.ok and pending.data.state=="recovery_pending" and absf(pending.data.condition-.42)<.001 and Store.pose(pending.data).origin.distance_to(Store.TRAY)<.001,"same condition and named pending tray durable")
	_check(pending.roster.parts[1]==seed.parts[1] and get_nodes_in_group("rustroll_salvage").size()==2,"other stored skid unchanged, exactly two IDs")
	_check(not salvage.collect(Store.ID) and salvage.carried_id().is_empty(),"pending body cannot be collected")
	_check(salvage.display_text().contains("Clear marked recovery tray"),"HUD states actionable tray blockage")
	var bad: Dictionary = pending.roster.duplicate(true)
	bad.parts[0].position[0]+=1
	_check(Store.write(custody,bad)!=OK and Store.read(custody).roster==pending.roster,"forged pending location rejected")
	bad=pending.roster.duplicate(true)
	bad.parts[0].velocity[0]=1
	_check(Store.write(custody,bad)!=OK and Store.read(custody).roster==pending.roster,"forged pending velocity rejected")
	await _wait(130)
	_check(Store.read(custody).roster==pending.roster and roller.freeze and not roller.visible,"blocked across checkpoints without falling out of record bounds")
	_free_session(s)
	await _wait(2)
	s=_make_session(path)
	salvage=s.salvage
	roller=salvage.body
	first=roller.get_instance_id()
	await _wait(20)
	_check(salvage.data.state=="recovery_pending" and not roller.visible and roller.freeze and not salvage.collect(Store.ID),"reload while obstructed preserves withheld identity")
	# A refused save must keep the pending custody and collision state.
	salvage.path = path + "/missing/blocked.json"
	block.free()
	await _wait(20)
	_check(salvage.data.state=="recovery_pending" and roller.freeze and not roller.visible and Store.read(custody).roster==pending.roster,"clear tray but failed persistence never exposes body")
	salvage.path = custody
	await _wait(80)
	_check(salvage.data.state=="tray" and roller.visible and not roller.freeze and roller.collision_layer==8 and roller.get_instance_id()==first and roller.global_position.distance_to(Store.TRAY)<.5,"clear tray releases same real body exactly once")
	_check(get_nodes_in_group("rustroll_salvage").size()==2 and salvage.roster.parts[1]==seed.parts[1] and Store.read(custody).data.state=="tray","exact finite roster preserved after recovery")
	_check(s.progress.data.balance==0 and s.progress.data.completed.is_empty(),"recovery cannot mint progression")
	_free_session(s)
	await _wait(2)
	s=_make_session(path)
	salvage=s.salvage
	await _wait(80)
	_check(salvage.data.state=="tray" and salvage.body.visible and not salvage.body.freeze and get_nodes_in_group("rustroll_salvage").size()==2,"ordinary reopen after recovery does not duplicate or requeue")
	_free_session(s)
	print("RECOVERY_RESULT ",JSON.stringify({"checks":count,"failures":failures,"reference_only":not backend.verified_rapier}))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(custody))
	quit(0 if failures.is_empty() else 1)

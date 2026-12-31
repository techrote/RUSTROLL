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
	print("SKID ","PASS " if ok else "FAIL ",label)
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
	print("SKID_BACKEND ",JSON.stringify(backend))
	var path := "user://rustroll-mount-test-%d-%d.json" % [OS.get_process_id(),Time.get_ticks_usec()]
	var custody := path+".salvage.json"
	var s := _make_session(path)
	var robot: Node3D = s.robot
	var salvage: Node3D = s.salvage
	await _wait(100)
	var skid: RigidBody3D = salvage.bodies[Store.SKID_ID]
	var id := skid.get_instance_id()
	var collider: CollisionShape3D = skid.get_node("Shape")
	var mass: float = robot.core.mass
	_check(not salvage.toggle_skid(),"empty carry cannot fit")
	_check(not robot.can_fit_part(Store.ID,Store.SKID_MOUNT),"roller incompatible with skid socket")
	await _approach(robot,skid.global_position)
	_check(salvage.collect(Store.SKID_ID),"collect real skid")
	var block := StaticBody3D.new()
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(0.10,0.10,0.10)
	col.shape = shape
	block.position = robot.skid_mount_pose().origin
	block.add_child(col)
	root.add_child(block)
	await _wait(2)
	_check(not salvage.toggle_skid() and salvage.carried_id()==Store.SKID_ID and robot.core.mass==mass,"occupied socket blocks fit")
	block.free()
	await _wait(3)
	var fits := []
	robot.part_fitted.connect(func(part_id: String,mount_id: String,condition: float):
		fits.append([part_id,mount_id,condition]))
	var real_path: String = salvage.path
	salvage.path = "user://nonexistent-directory/blocked.json"
	_check(not salvage.toggle_skid() and salvage.carried_id()==Store.SKID_ID and collider.get_parent()==skid and fits.is_empty(),"failed save cannot fit")
	salvage.path = real_path
	_check(salvage.toggle_skid() and salvage.carried_id().is_empty() and fits.size()==1 and fits[0][0]==Store.SKID_ID and fits[0][1]==Store.SKID_MOUNT and absf(fits[0][2]-0.67)<0.001,"committed fit event carries finite identity, mount and condition")
	_check(is_equal_approx(robot.core.mass,mass+skid.mass) and collider.get_parent()==robot.core and collider.position.distance_to(Store.SKID_MOUNT_OFFSET)<0.001 and not collider.disabled,"real core compound collider and mass")
	_check(not skid.visible and skid.freeze and skid.collision_layer==0 and _two_ids(),"no duplicate loose body")
	_check(not salvage.collect(Store.SKID_ID),"mounted identity cannot be picked")
	await _wait(3)
	var probe := PhysicsShapeQueryParameters3D.new()
	var probe_shape := SphereShape3D.new()
	probe_shape.radius = 0.05
	probe.shape = probe_shape
	probe.collision_mask = 2
	probe.transform = Transform3D(Basis.IDENTITY,robot.skid_mount_pose().origin)
	var hits := root.get_world_3d().direct_space_state.intersect_shape(probe)
	_check(hits.size()==1 and hits[0].collider==robot.core,"native broadphase resolves skid surface to actual core")
	_check(Store.read(custody).roster.parts[1].state=="mounted","mounted record persisted")
	var saved: Dictionary = Store.read(custody).roster
	var bad: Dictionary = saved.duplicate(true)
	bad.parts[1].position[2] += 0.5
	_check(Store.write(custody,bad)!=OK and Store.read(custody).roster==saved,"forged socket pose rejected")
	robot.spawn_at(Transform3D(Basis.IDENTITY,Vector3(0,0.95,0)))
	await _wait(100)
	_check(collider.get_parent()==robot.core and collider.global_position.distance_to(robot.skid_mount_pose().origin)<0.001 and skid.get_instance_id()==id,"recovery retains actual fitted part")
	_free_session(s)
	await _wait(3)
	s=_make_session(path)
	robot=s.robot
	salvage=s.salvage
	skid=salvage.bodies[Store.SKID_ID]
	id=skid.get_instance_id()
	await _wait(100)
	_check(robot.mounted_skid==skid and _two_ids() and is_equal_approx(robot.core.mass,mass+skid.mass),"reload restores one fitted identity and mass")
	var detach_count := [0]
	robot.part_detached.connect(func(part_id: String,_pose: Transform3D,_impulse: Vector3):
		if part_id==Store.SKID_ID:
			detach_count[0]+=1)
	var detach_block := StaticBody3D.new()
	var detach_col := CollisionShape3D.new()
	var detach_shape := BoxShape3D.new()
	detach_shape.size = Vector3(0.15,0.15,0.15)
	detach_col.shape = detach_shape
	detach_block.add_child(detach_col)
	detach_block.position = robot.core.global_position + robot.heading*1.30 + Vector3.UP*0.30
	root.add_child(detach_block)
	await _wait(2)
	_check(not salvage.toggle_skid() and detach_count[0]==0 and robot.mounted_skid==skid,"blocked departure retains physical mount")
	detach_block.free()
	await _wait(3)
	salvage.path="user://nonexistent-directory/blocked.json"
	_check(not salvage.toggle_skid() and detach_count[0]==0 and robot.mounted_skid==skid,"failed detach save preserves mount and emits nothing")
	salvage.path=real_path
	_check(salvage.toggle_skid() and detach_count[0]==1 and not is_instance_valid(robot.mounted_skid),"one committed detach event")
	_check(skid.visible and not skid.freeze and skid.get_instance_id()==id and is_equal_approx(robot.core.mass,mass) and skid.get_node("Shape").get_parent()==skid,"same physical body released; core restored")
	var y := skid.global_position.y
	await _wait(100)
	_check(skid.global_position.y<y-0.25 and _two_ids(),"released skid falls physically without duplication")
	_check(Store.read(custody).roster.parts[1].state=="loose","loose state checkpointed")
	_check(not salvage.toggle_skid() and detach_count[0]==1,"repeated detach cannot duplicate event")
	_free_session(s)
	print("SKID_RESULT ",JSON.stringify({"checks":checks,"failures":failures,"reference_only":not backend.verified_rapier}))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(custody))
	quit(0 if failures.is_empty() else 1)

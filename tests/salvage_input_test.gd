extends SceneTree
## Headless native input-routing witness: injected in-engine key events, not OS
## input or a human playthrough. Real reach/collider/mass/save checks.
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
	print("SALVAGE_KEYS ", "PASS " if ok else "FAIL ", label)
	if not ok:
		failures.append(label)

func _ticks(n: int) -> void:
	for i: int in n:
		await physics_frame

func _key(code: int, pressed: bool, repeat := false, modifier := "") -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode=code
	ev.keycode=code
	ev.pressed=pressed
	ev.echo=repeat
	ev.ctrl_pressed=modifier=="ctrl"
	ev.alt_pressed=modifier=="alt"
	ev.shift_pressed=modifier=="shift"
	ev.meta_pressed=modifier=="meta"
	Input.parse_input_event(ev)
	Input.flush_buffered_events()

func _tap(code: int, modifier := "") -> void:
	_key(code,true,false,modifier)
	_key(code,false,false,modifier)
	await _ticks(2)

func _session(path: String) -> Dictionary:
	var yard := Yard.instantiate()
	root.add_child(yard)
	var robot := Robot.instantiate()
	robot.position=yard.START
	root.add_child(robot)
	yard.bind_player(robot.core)
	var progress := Progress.new()
	root.add_child(progress)
	progress.bind(yard,robot,path)
	robot.set_drive_input(0,0,0,false,true)
	return {"yard":yard,"robot":robot,"progress":progress,"salvage":progress.salvage}

func _dispose(s: Dictionary) -> void:
	s.progress.free()
	s.robot.free()
	s.yard.free()

func _approach(robot: Node3D, point: Vector3, offset := 1.05) -> void:
	# Local fixture places only the actor. The part, contacts, clearance and
	# ordinary input/transaction methods remain actual native scene behavior.
	robot.set_drive_input(0,0,0,false,true)
	robot.spawn_at(Transform3D(Basis.IDENTITY,Vector3(point.x,.95,point.z+offset)))
	await _ticks(100)

func _ids() -> bool:
	var actual := []
	for body in get_nodes_in_group("rustroll_salvage"):
		actual.append(body.get_meta("part_id"))
	actual.sort()
	return actual==Store.IDS.duplicate()

func _state(salvage: Node3D, path: String, expected: String) -> bool:
	var durable := Store.read(path)
	return durable.ok and durable.roster.parts[1].state==expected and salvage.roster.parts[1].state==expected and _ids()

func _run() -> void:
	var backend := Backend.inspect()
	print("SALVAGE_KEYS_BACKEND ",JSON.stringify(backend))
	if not backend.verified_rapier:
		quit(2)
		return
	var path := "user://salvage-keys-%d-%d.json" % [OS.get_process_id(),Time.get_ticks_usec()]
	var custody := path+".salvage.json"
	var s := _session(path)
	var robot: Node3D=s.robot
	var salvage: Node3D=s.salvage
	await _ticks(100)
	var skid: RigidBody3D=salvage.bodies[Store.SKID_ID]
	var id := skid.get_instance_id()
	var collider: CollisionShape3D=skid.get_node("Shape")
	var mass: float=robot.core.mass
	await _approach(robot,skid.global_position)
	_check(salvage._pickup_status(Store.SKID_ID)=="ready" and "1 collect" in salvage.display_text(),"real loose skid ready with new pickup cue")
	var before := FileAccess.get_file_as_string(custody)
	_key(KEY_G,true)
	_check(Input.is_action_pressed("service_pivot"),"G still reaches locomotion action")
	_key(KEY_G,false)
	_check(salvage.carried_id().is_empty() and skid.visible and FileAccess.get_file_as_string(custody)==before,"G press/release cannot collect ready skid or change durable bytes")
	# A real supported pivot uses ordinary input while a reachable part is nearby.
	robot.release_drive_input()
	_key(KEY_G,true)
	_key(KEY_D,true)
	await _ticks(14)
	_check(robot.pivot_active and robot.grounded and salvage.carried_id().is_empty() and skid.visible,"native G+D service pivot does not collect")
	_key(KEY_D,false)
	_key(KEY_G,false)
	await _approach(robot,skid.global_position)
	for modifier: String in ["ctrl","alt","shift","meta"]:
		await _tap(KEY_1,modifier)
		_check(salvage.carried_id().is_empty() and skid.visible,"modified "+modifier+"+1 refused")
	_key(KEY_1,true,true)
	_key(KEY_1,false)
	await _ticks(2)
	_check(salvage.carried_id().is_empty() and skid.visible,"auto-repeat without fresh 1 cannot collect")
	await _tap(KEY_1)
	_check(salvage.carried_id()==Store.SKID_ID and skid.freeze and not skid.visible and _state(salvage,custody,"carried"),"ordinary 1 collects actual finite skid and persists it")
	_check("2 release" in salvage.display_text() and "3 fit" in salvage.display_text(),"carried HUD advertises nonconflicting keys")
	# Grounded, stopped and a clear genuine mount socket. K used to fit here.
	_check(robot.can_fit_part(Store.SKID_ID,Store.SKID_MOUNT) and salvage._clear(Store.SKID_ID,robot.skid_mount_pose()),"real fit is eligible before legacy-key negative")
	before=FileAccess.get_file_as_string(custody)
	_key(KEY_K,true)
	_check(Input.is_action_pressed("air_pitch_down"),"K still reaches air-pitch action")
	_key(KEY_K,false)
	_check(salvage.carried_id()==Store.SKID_ID and FileAccess.get_file_as_string(custody)==before and not is_instance_valid(robot.mounted_skid),"K cannot fit or write custody at eligible socket")
	_key(KEY_H,true)
	_check(Input.is_action_pressed("overdrive"),"H still reaches overdrive action")
	_key(KEY_H,false)
	_check(salvage.carried_id()==Store.SKID_ID and FileAccess.get_file_as_string(custody)==before,"H cannot release or write carried skid")
	await _tap(KEY_3,"ctrl")
	_check(salvage.carried_id()==Store.SKID_ID and not is_instance_valid(robot.mounted_skid),"modified fit refused")
	var fitted: Array[String]=[]
	var detached: Array[String]=[]
	robot.part_fitted.connect(func(part_id: String,_mount_id: String,_condition: float): fitted.append(part_id))
	robot.part_detached.connect(func(part_id: String,_pose: Transform3D,_impulse: Vector3): detached.append(part_id))
	_key(KEY_3,true)
	await _ticks(2)
	_check(robot.mounted_skid==skid and fitted==[Store.SKID_ID] and collider.get_parent()==robot.core and is_equal_approx(robot.core.mass,mass+skid.mass) and _state(salvage,custody,"mounted"),"3 physically fits same collider and mass, one durable event")
	_check("3 detach" in salvage.display_text(),"mounted HUD uses distinct 3")
	_key(KEY_3,true,true)
	_key(KEY_3,false)
	await _ticks(3)
	_check(robot.mounted_skid==skid and detached.is_empty(),"held/echo 3 and release cannot immediately detach")
	await _tap(KEY_K)
	_check(robot.mounted_skid==skid and detached.is_empty(),"locomotion K cannot detach mounted finite part")
	# Move only the actor to an ordinary open bay location, retaining mount.
	await _approach(robot,Vector3.ZERO,0.0)
	await _tap(KEY_3)
	_check(not is_instance_valid(robot.mounted_skid) and detached==[Store.SKID_ID] and skid.get_instance_id()==id and skid.visible and not skid.freeze and is_equal_approx(robot.core.mass,mass) and _state(salvage,custody,"loose"),"fresh 3 detaches same finite native body into local clearance")
	await _ticks(95)
	await _approach(robot,skid.global_position)
	await _tap(KEY_1)
	_check(salvage.carried_id()==Store.SKID_ID and _state(salvage,custody,"carried"),"fresh 1 reclaims released physical part")
	before=FileAccess.get_file_as_string(custody)
	await _tap(KEY_2,"alt")
	_check(salvage.carried_id()==Store.SKID_ID and FileAccess.get_file_as_string(custody)==before,"modified release refused")
	robot.release_drive_input()
	_key(KEY_W,true)
	_key(KEY_H,true)
	await _ticks(16)
	_check(robot.overdrive_active and salvage.carried_id()==Store.SKID_ID and not skid.visible,"actual supported W+H overdrive retains carried skid")
	_key(KEY_H,false)
	_key(KEY_W,false)
	await _approach(robot,Vector3.ZERO,0.0)
	await _tap(KEY_2)
	_check(salvage.carried_id().is_empty() and skid.get_instance_id()==id and skid.visible and not skid.freeze and _state(salvage,custody,"loose"),"2 releases same part and persists loose custody")
	await _ticks(95)
	await _approach(robot,skid.global_position)
	await _tap(KEY_1)
	_check(salvage.carried_id()==Store.SKID_ID,"1 pickup remains repeatable only after release")
	await _approach(robot,Store.workshop_slot(Store.SKID_ID))
	await _tap(KEY_J,"shift")
	_check(salvage.carried_id()==Store.SKID_ID,"modified J bay command refused")
	await _tap(KEY_J)
	_check(salvage.carried_id().is_empty() and skid.visible and skid.freeze and _state(salvage,custody,"stored"),"existing plain J bay command still parks actual skid")
	var r := Store.read(custody)
	_check(absf(r.roster.parts[1].condition-.67)<.001 and s.progress.data.balance==0 and s.progress.data.completed.is_empty(),"stock condition, no points and no descent fabricated")
	_dispose(s)
	await _ticks(3)
	s=_session(path)
	salvage=s.salvage
	skid=salvage.bodies[Store.SKID_ID]
	_check(_state(salvage,custody,"stored") and skid.visible and skid.freeze and skid.global_position.distance_to(Store.workshop_slot(Store.SKID_ID))<.001,"ordinary reopen restores same authored part identity and stored state")
	_dispose(s)
	print("SALVAGE_KEYS_RESULT ",JSON.stringify({"checks":checks,"failures":failures,"backend":backend}))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(custody))
	quit(0 if failures.is_empty() else 1)
 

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
	print("GUIDANCE ","PASS " if ok else "FAIL ",label)
	if not ok:
		failures.append(label)

func _wait(n: int) -> void:
	for i in n:
		await physics_frame

func _line(salvage: Node3D, prefix: String) -> String:
	for line in salvage.display_text().split("\n"):
		if line.begins_with(prefix):
			return line
	return ""

func _run() -> void:
	var backend := Backend.inspect()
	print("GUIDANCE_BACKEND ",JSON.stringify(backend))
	if not backend.verified_rapier:
		quit(2)
		return
	var path := "user://guidance-test-%d-%d.json" % [OS.get_process_id(),Time.get_ticks_usec()]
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
	var salvage: Node3D = progress.salvage
	await _wait(100)
	var roller: RigidBody3D = salvage.bodies[Store.ID]
	var initial_origin: Vector3 = robot.core.global_position
	var forward: Vector3 = robot.heading.normalized()
	var right := forward.cross(Vector3.UP)
	var directions := ["ahead","front-right","right","back-right","behind","back-left","left","front-left"]
	for i in 8:
		var offset := (forward*cos(i*PI/4.0)+right*sin(i*PI/4.0))*4.0
		_check(salvage._target_cue(initial_origin+offset).ends_with(directions[i]),"bearing sector "+directions[i])
	_check(salvage._target_cue(initial_origin+Vector3.UP*3).ends_with("here above"),"vertical target above")
	_check(salvage._target_cue(initial_origin+forward*3-Vector3.UP*2).ends_with("ahead below"),"vertical target below")
	# Test fixture places the robot near the unchanged physical part, never grants possession.
	robot.spawn_at(Transform3D(Basis.IDENTITY,Vector3(roller.global_position.x,0.95,roller.global_position.z+1.05)))
	await _wait(100)
	print("GUIDANCE_NEAR ",_line(salvage,"Roller"))
	_check(_line(salvage,"Roller").contains("G collect"),"real reachable part has pickup cue")
	var wall := StaticBody3D.new()
	wall.collision_layer = 1
	wall.collision_mask = 0
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.6,0.7,0.04)
	shape.shape = box
	wall.add_child(shape)
	root.add_child(wall)
	wall.global_position = robot.core.global_position.lerp(roller.global_position,0.52)
	await _wait(3)
	print("GUIDANCE_BLOCKED ",_line(salvage,"Roller"))
	_check(_line(salvage,"Roller").contains("blocked") and not _line(salvage,"Roller").contains("G collect"),"actual blocker suppresses misleading pickup cue")
	_check(not salvage.collect(Store.ID),"same native gate refuses blocked collection")
	wall.free()
	await _wait(3)
	_check(_line(salvage,"Roller").contains("G collect"),"clearing blocker restores cue")
	_check(salvage.collect(Store.ID),"real native collect succeeds after blocker removal")
	var line := _line(salvage,"Roller")
	_check(line.contains("J bay: "+salvage._target_cue(Store.workshop_slot(Store.ID))),"carried target is exact matching workshop bay")
	_check(_line(salvage,"Skid").contains("carry slot full"),"second identity reports full carry slot")
	var before: Dictionary = salvage.roster.duplicate(true)
	var save_before := FileAccess.get_file_as_string(path+".salvage.json")
	for i in 100:
		salvage.display_text()
	_check(before==salvage.roster and save_before==FileAccess.get_file_as_string(path+".salvage.json"),"HUD reads never mutate custody")
	_check(progress.data.balance==0 and progress.data.completed.is_empty() and get_nodes_in_group("rustroll_salvage").size()==2,"no invented rewards or stock")
	progress.free()
	robot.free()
	yard.free()
	await _wait(2)
	var r := Store.read(path+".salvage.json")
	_check(r.ok and r.roster.parts[0].state=="carried" and r.roster.parts.size()==2,"saved custody unchanged by guidance")
	print("GUIDANCE_RESULT ",JSON.stringify({"checks":checks,"failures":failures}))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path+".salvage.json"))
	quit(0 if failures.is_empty() else 1)


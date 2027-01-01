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
	print("EAST_CUSTODY ", "PASS " if ok else "FAIL ", label)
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
func _run() -> void:
	var backend := Backend.inspect()
	print("EAST_CUSTODY_BACKEND ",JSON.stringify(backend))
	if not backend.verified_rapier:
		quit(2)
		return
	var path := "user://rustroll-east-custody-%d-%d.json" % [OS.get_process_id(),Time.get_ticks_usec()]
	var custody := path + ".salvage.json"
	var seed := Store.fresh()
	# Explicit saved loose-body fixtures: real collector road and outside east
	# extent. They do not simulate a physical detach or award any progression.
	seed.parts[0] = Store.record("loose",Transform3D(Basis.IDENTITY,Vector3(86,1.95,39)),.42)
	seed.parts[1] = Store.record("loose",Transform3D(Basis.IDENTITY,Vector3(98,1,39)),.67,Vector3.ZERO,Vector3.ZERO,Store.SKID_ID)
	_check(Store.write(custody,seed)==OK,"two finite loose fixtures durably created")
	var s := _make_session(path)
	var salvage: Node3D = s.salvage
	var roller: RigidBody3D = salvage.bodies[Store.ID]
	var skid: RigidBody3D = salvage.bodies[Store.SKID_ID]
	var id := roller.get_instance_id()
	var skid_id := skid.get_instance_id()
	await _wait(80)
	var p := roller.global_position
	print("EAST_CUSTODY_POSITION ",p," speed ",roller.linear_velocity.length())
	_check(salvage.data.state=="loose" and roller.get_instance_id()==id and roller.visible and not roller.freeze,"collector loose roller stays same active native body")
	_check(p.x>80 and p.x<96 and p.y>-.5 and p.y<1.6 and roller.linear_velocity.length()<.6,"actual body settles on eastern collector road above fall threshold")
	_check(salvage.roster.parts[1].state=="tray" and skid.get_instance_id()==skid_id and Vector2(skid.global_position.x,skid.global_position.z).distance_to(Vector2(Store.SKID_TRAY.x,Store.SKID_TRAY.z))<.3,"outside eastern guard same skid returns to its own tray")
	salvage.checkpoint()
	var saved := Store.read(custody)
	_check(saved.ok and saved.roster.parts[0].state=="loose" and absf(saved.roster.parts[0].condition-.42)<.001 and Store.pose(saved.roster.parts[0]).origin.distance_to(p)<.25,"checkpoint preserves actual road pose and wear")
	_check(saved.ok and saved.roster.parts[1].state=="tray" and absf(saved.roster.parts[1].condition-.67)<.001,"outside return retains distinct saved condition")
	_check(s.progress.data.balance==0 and s.progress.data.completed.is_empty(),"no progression minted by custody")
	_free_session(s)
	await _wait(2)
	s=_make_session(path)
	salvage=s.salvage
	roller=salvage.bodies[Store.ID]
	await _wait(30)
	_check(salvage.data.state=="loose" and roller.global_position.distance_to(p)<.6 and roller.global_position.x>80,"reload keeps loose collectible stock on road")
	_check(get_nodes_in_group("rustroll_salvage").size()==2 and salvage.roster.parts[1].state=="tray","reload exactly two authored identities")
	print("EAST_CUSTODY_CHECKS ",count-failures.size(),"/",count)
	_free_session(s)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(custody))
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	quit(0 if failures.is_empty() else 1)

extends SceneTree
const Backend = preload("res://core/backend_probe.gd")
const Yard = preload("res://districts/dismantling_yard.tscn")
const Robot = preload("res://robot/roll_robot.tscn")
const Progress = preload("res://progression/yard_progression.gd")
const Tricks = preload("res://progression/descent_tricks.gd")
const Store = preload("res://save/progression_store.gd")

var failures: Array[String] = []
var checks := 0
var yard: Node3D
var robot: Node3D
var observer: RefCounted
var frontier := 0.0
var route_reached := false
var bank_events := 0
var finish_points := 0
var finish_bonus := 0
var base_points := 0

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, label: String) -> void:
	checks += 1
	print("TRICK ", "PASS " if ok else "FAIL ", label)
	if not ok:
		failures.append(label)

func _wait(n: int) -> void:
	for i in n:
		await physics_frame

func _sample(snapshot: Dictionary) -> void:
	var new_frontier := minf(frontier, snapshot.position.z)
	observer.observe(snapshot, frontier-new_frontier)
	frontier = new_frontier

func _trial(pos: Vector3) -> void:
	if is_instance_valid(robot):
		robot.free()
		await _wait(2)
	robot = Robot.instantiate()
	robot.position = pos
	root.add_child(robot)
	robot.set_drive_input(0,0,0,false,true)
	await _wait(90)
	observer = Tricks.new()
	frontier = robot.core.global_position.z
	robot.motion_sample.connect(_sample)

func _run() -> void:
	var backend := Backend.inspect()
	if not backend.verified_rapier and not "--reference-only" in OS.get_cmdline_user_args():
		quit(2)
		return
	var veto := "--veto" in OS.get_cmdline_user_args()
	var no_hop := "--no-hop" in OS.get_cmdline_user_args()
	print("TRICK_BACKEND ", JSON.stringify(backend))
	yard = Yard.instantiate()
	root.add_child(yard)
	if not veto and not no_hop:
		# Independent actual native material-contact arm. This is not an eligible
		# descent and cannot bank; it exercises the exact observer only.
		await _trial(Vector3(-6.1,4.46,-62.0))
		robot.set_slide_input(true)
		await _wait(40)
		_check(observer.points()==0, "stationary braked native wheel earns no grind reward")
		robot.set_slide_input(false)
		robot.set_drive_input(1,0,0,false,false)
		await _wait(105)
		robot.set_slide_input(true)
		await _wait(100)
		_check(observer.earned_grind and observer.points()==Tricks.GRIND_BONUS,"actual continuous moving rail contact earns one grind")
		robot.set_slide_input(false)
		await _wait(3)
		robot.set_slide_input(true)
		await _wait(40)
		_check(observer.points()==Tricks.GRIND_BONUS,"real repeat rail engagement cannot re-award")
		await _trial(Vector3(-4.4,4.01,-63.0))
		robot.set_drive_input(1,0,0,false,false)
		await _wait(110)
		robot.set_slide_input(true)
		await _wait(40)
		_check(not observer.earned_grind and observer.points()==0,"native adjacent chute slide yields no rail credit")
		robot.free()
		await _wait(2)
	# A genuine descent through physical markers, with one moving spring hop.
	robot = Robot.instantiate()
	robot.position = yard.START
	root.add_child(robot)
	yard.bind_player(robot.core)
	var progress := Progress.new()
	root.add_child(progress)
	var path := "user://rustroll-trick-%d-%d.json" % [OS.get_process_id(), Time.get_ticks_usec()]
	_check(progress.bind(yard,robot,path),"bind native authoritative markers and motion")
	progress.banked.connect(func(_id: String,_points: int): bank_events += 1)
	yard.marker_reached.connect(func(id: String,_kind: String,_s: Dictionary):
		if id=="yard_west_exit":
			route_reached = true
			finish_points = progress._pending.get("points",0)
			finish_bonus = progress._tricks.points()
			if not progress._run.is_empty():
				base_points = floori(progress._run.meters)+floori(minf(progress._run.peak,20.0)*2.0)
			if veto:
				robot.spawn_at(robot.spawn_pose)
	)
	robot.set_drive_input(0,0,0,false,false)
	await _wait(120)
	robot.set_drive_input(1,0,0,false,false)
	var charge_frames := 0
	var released := false
	var hud_seen := false
	for i in range(2700):
		await physics_frame
		if route_reached:
			break
		if not no_hop and not progress._run.is_empty() and not released:
			if charge_frames==0:
				robot.set_drive_input(1,0,0,true,false)
			charge_frames += 1
			if charge_frames>=45:
				robot.set_drive_input(1,0,0,false,false)
				released=true
		if progress._tricks.earned_landing:
			hud_seen = progress.display_text().contains("hop landing earned")
	robot.set_drive_input(0,0,0,false,true)
	await _wait(10)
	print("TRICK_RUN ",JSON.stringify({"reached":route_reached,"charge_frames":charge_frames,"hops":robot.hops,"bonus":finish_bonus,"base":base_points,"points":finish_points,"events":bank_events,"balance":progress.data.balance,"veto":veto,"no_hop":no_hop}))
	if no_hop:
		_check(route_reached and robot.hops==0 and finish_bonus==0 and finish_points==base_points,"native ordinary descent preserves original score calculation")
		_check(bank_events==1 and progress.data.balance==base_points and Store.read(path).data==progress.data,"ordinary descent banks and reopens without extra points")
	else:
		_check(route_reached and released and robot.hops==1,"actual climb and moving hop reach legitimate west exit")
		_check(hud_seen and finish_bonus==Tricks.LANDING_BONUS and finish_points==base_points+finish_bonus,"same-tick HUD preview and pending score carry one native landing bonus")
		if veto:
			_check(robot.recoveries==1 and bank_events==0 and progress.data.balance==0 and progress.data.bests.is_empty() and Store.read(path).data==progress.data,"actual same-tick recovery veto leaves no trick award or PB")
		else:
			_check(bank_events==1 and progress.data.balance==finish_points and progress.data.bests.get("west:100",0)==finish_points and Store.read(path).data==progress.data,"bonus banks once and reopens in PB/ledger")
	_check(progress._tricks.points()==0 and not progress.retry_pending_bank(),"completed or vetoed run clears transient trick receipt; retry cannot mint points")
	if not veto and not no_hop:
		# Isolated symbolic boundary controls: no launch = no landing,
		# and repeated stationary/retreat samples consume no frontier.
		var t := Tricks.new()
		var s := {"velocity":Vector3(0,0,-5),"grounded":true,"grinding":false,"grind_surface":"","hop_count":0,"upright":1.0}
		t.observe(s,0.0)
		for i in 10:
			s.grounded=false
			t.observe(s,0.1)
		s.grounded=true
		for i in 10:
			t.observe(s,0.1)
		_check(t.points()==0,"ordinary airborne drop without real hop count is not a trick")
		s.hop_count=1
		t.observe(s,0.0)
		for i in 10:
			s.grounded=false
			t.observe(s,0.0)
		s.grounded=true
		for i in 15:
			t.observe(s,0.0)
		_check(t.points()==0,"hop without new forward frontier cannot earn landing")
		s.grinding=true
		s.grind_surface="yard_west_rail"
		for i in 80:
			t.observe(s,0.0)
		_check(t.points()==0,"stationary and retraced rail samples cannot farm")
		# Pair bonus has finite semantics: qualify two distinct trick families
		# with synthetic coherent samples; production physical witnesses above
		# establish each family separately.
		var both := Tricks.new()
		s.grinding=true
		s.hop_count=0
		for i in 24:
			both.observe(s,0.1)
		_check(both.points()==Tricks.GRIND_BONUS,"synthetic paired receipt starts with only grind points")
		s.grinding=false
		s.hop_count=1
		both.observe(s,0.1)
		for i in 14:
			s.grounded=false
			both.observe(s,0.1)
		s.grounded=true
		for i in 5:
			both.observe(s,0.1)
		_check(both.points()==15,"bounded pair bonus includes both distinct families exactly once")
		s.grinding=true
		for i in 80:
			both.observe(s,0.1)
		_check(both.points()==15,"paired receipt cannot exceed fifteen points")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path+".salvage.json"))
	print("TRICK_RESULT ",JSON.stringify({"checks":checks,"failures":failures,"reference_only":not backend.verified_rapier}))
	quit(0 if failures.is_empty() else 1)

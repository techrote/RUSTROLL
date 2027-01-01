extends SceneTree
const Crab = preload("res://robot/triwheel_crab.gd")
const Lab = preload("res://core/triwheel_crab_lab.tscn")
const Backend = preload("res://core/backend_probe.gd")
var failures: Array[String] = []
var checks := 0
func _check(ok: bool, label: String) -> void:
	checks += 1
	print("CURVE ", "PASS " if ok else "FAIL ", label)
	if not ok: failures.append(label)
func _initialize() -> void:
	call_deferred("_run")
func _ticks(n: int) -> void:
	for i in n: await physics_frame
func _case(curved: bool, target: float, turn: float, articulated := true) -> Dictionary:
	var room := Node3D.new()
	root.add_child(room)
	var floor := StaticBody3D.new()
	room.add_child(floor)
	floor.position.y = -0.25
	var collider := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(40,0.5,40)
	collider.shape = box
	floor.add_child(collider)
	var crab := Crab.new()
	crab.variable_stance = articulated
	crab.low_scrub = true
	crab.heading_assist = true
	crab.curve_drive = curved
	room.add_child(crab)
	crab.set_stance(target)
	crab.set_drive_command(Vector3.ZERO,0)
	await _ticks(420)
	var start: Vector3 = crab.core.global_position
	var yaw0: float = crab.get_motion_snapshot().yaw
	crab.set_drive_command(Vector3.FORWARD * 3.5, turn)
	var path := 0.0
	var last := start
	var min_up := 1.0
	var peak_rate := 0.0
	var peak_torque := 0.0
	var active := 0
	var all_support := 0
	for i in 120:
		await physics_frame
		var s: Dictionary = crab.get_motion_snapshot()
		var delta: Vector3 = s.position - last
		path += Vector2(delta.x,delta.z).length()
		last = s.position
		min_up = minf(min_up,s.upright)
		peak_rate = maxf(peak_rate,maxf(s.requested.abs().x,maxf(s.requested.abs().y,s.requested.abs().z)))
		peak_torque = maxf(peak_torque,maxf(s.torques.abs().x,maxf(s.torques.abs().y,s.torques.abs().z)))
		if s.curve_active: active += 1
		if s.support_contacts.x>0 and s.support_contacts.y>0 and s.support_contacts.z>0: all_support += 1
	var s: Dictionary = crab.get_motion_snapshot()
	var d: Vector3 = s.position-start
	var out := {"curved":curved,"stance":target,"turn":turn,"articulated":articulated,"delta":[d.x,d.y,d.z],"path":path,"yaw":wrapf(s.yaw-yaw0,-PI,PI),"up":min_up,"request":peak_rate,"torque":peak_torque,"active":active,"support":all_support}
	print("CURVE_METRIC ",JSON.stringify(out))
	_check(peak_rate <= Crab.MAX_RATE + 0.001 and peak_torque <= Crab.MOTOR_LIMIT + 0.001,"bounded paired motor demands")
	_check(min_up > 0.88 and all_support >= 100,"actual three-wheel support and upright travel")
	_check(active == (120 if curved and articulated else 0),"curve branch only when permitted")
	_check(not s.heading_locked and s.heading_trim == 0.0,"intentional yaw releases heading assist")
	crab.set_drive_command(Vector3.FORWARD*3.5,0.0)
	await _ticks(3)
	s = crab.get_motion_snapshot()
	_check(not s.curve_active and s.heading_locked == articulated,"straight command restores heading semantics")
	crab.set_motor_rates(Vector3(-9,9,0))
	await _ticks(2)
	s = crab.get_motion_snapshot()
	_check(not s.curve_active and s.requested == Vector3(-9,9,0),"explicit motor rates override curve")
	crab.set_drive_command(Vector3.ZERO,0,false)
	await _ticks(2)
	s = crab.get_motion_snapshot()
	_check(not s.curve_active and s.requested == Vector3.ZERO and s.torques == Vector3.ZERO,"coast releases actual drive torques")
	room.queue_free()
	await _ticks(3)
	return out
func _key(code: Key, down: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = down
	Input.parse_input_event(event)
func _run() -> void:
	var b := Backend.inspect()
	print("RUSTROLL_BACKEND ",JSON.stringify(b))
	if not b.verified_rapier:
		quit(2)
		return
	for turn in [-0.6,0.6]:
		var off := await _case(false,0.5,turn)
		var on := await _case(true,0.5,turn)
		_check(on.path>off.path+0.5,"combined yaw and propulsion travel further than ordinary spin")
		_check(absf(on.yaw)>0.10 and absf(off.yaw)>0.10,"both modes cause physical yaw")
	var fixed_off := await _case(false,0.5,0.6,false)
	var fixed_on := await _case(true,0.5,0.6,false)
	_check(absf(fixed_on.path-fixed_off.path)<0.025 and absf(fixed_on.yaw-fixed_off.yaw)<0.025,"fixed chassis retains ordinary spin")
	var lab := Lab.instantiate()
	root.add_child(lab)
	await _ticks(120)
	_check(not lab.robot.curve_drive,"lab default remains off")
	_key(KEY_J,true); await _ticks(2); _key(KEY_J,false); await _ticks(2)
	_check(lab.robot.curve_drive,"J opts in")
	_key(KEY_W,true); _key(KEY_E,true); await _ticks(30)
	_check(lab.robot.get_motion_snapshot().curve_active,"actual W+E invokes mixed motor drive")
	_key(KEY_E,false); _key(KEY_W,false); await _ticks(2)
	_key(KEY_V,true); await _ticks(2); _key(KEY_V,false); await _ticks(2)
	_check(not lab.robot.variable_stance and lab.robot.curve_drive,"fixed chassis retains preference")
	_key(KEY_J,true); await _ticks(2); _key(KEY_J,false); await _ticks(2)
	_check(not lab.robot.curve_drive,"J opts out")
	print("CURVE_RESULT ",JSON.stringify({"checks":checks,"failures":failures}))
	quit(0 if failures.is_empty() else 1)

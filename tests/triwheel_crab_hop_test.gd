extends SceneTree
const Crab = preload("res://robot/triwheel_crab.gd")
const Lab = preload("res://core/triwheel_crab_lab.tscn")
const Backend = preload("res://core/backend_probe.gd")
var checks := 0
var failures: Array[String] = []
func _initialize() -> void:
	call_deferred("_run")
func _check(ok: bool, label: String) -> void:
	checks += 1
	print("HOP ", "PASS " if ok else "FAIL ", label)
	if not ok: failures.append(label)
func _ticks(n: int) -> void:
	for i in n: await physics_frame
func _room() -> Node3D:
	var room := Node3D.new()
	root.add_child(room)
	var floor := StaticBody3D.new()
	room.add_child(floor)
	floor.position.y = -0.25
	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(30, 0.5, 30)
	col.shape = box
	floor.add_child(col)
	return room
func _spawn(room: Node3D, articulated: bool) -> Node3D:
	var crab := Crab.new()
	crab.variable_stance = articulated
	room.add_child(crab)
	crab.set_motor_rates(Vector3.ZERO)
	return crab
func _sample(crab: Node3D, phase: String, frames: int, try_repeat: bool) -> Dictionary:
	var start: Vector3 = crab.core.global_position
	var peak := start.y
	var air := 0
	var current_air := 0
	var longest_air := 0
	var peak_v := 0.0
	var peak_torque := 0.0
	var up := 1.0
	var rejected := 0
	var landed := false
	var unsustained := false
	for i in frames:
		await physics_frame
		var s: Dictionary = crab.get_motion_snapshot()
		peak = maxf(peak,s.position.y)
		peak_v = maxf(peak_v,s.velocity.y)
		peak_torque = maxf(peak_torque,maxf(absf(s.stance_torques.x),maxf(absf(s.stance_torques.y),absf(s.stance_torques.z))))
		up = minf(up,s.upright)
		if s.wheel_contacts == [0,0,0]:
			air += 1
			current_air += 1
			longest_air = maxi(longest_air,current_air)
			if try_repeat:
				if not crab.begin_hop_charge() and not crab.release_hop_charge(): rejected += 1
		else:
			if current_air > 0 and s.wheel_contacts[0]>0 and s.wheel_contacts[1]>0 and s.wheel_contacts[2]>0: landed = true
			current_air = 0
		if i > ceili(Crab.HOP_PULSE_SECONDS * 60.0) + 1 and maxf(absf(s.stance_torques.x),maxf(absf(s.stance_torques.y),absf(s.stance_torques.z))) > Crab.STANCE_TORQUE_LIMIT+0.01: unsustained=true
	var end: Dictionary = crab.get_motion_snapshot()
	var out := {"start":start.y,"peak":peak,"end":end.position.y,"peak_vertical":peak_v,
		"air_ticks":air,"longest_air":longest_air,"landed":landed,"rejected":rejected,
		"max_torque":peak_torque,"upright":up,"end_speed":end.velocity.length(),"pulse_remaining":end.hop_pulse_remaining,
		"hop_count":end.hop_count,"contacts":end.wheel_contacts,"after_pulse_unbounded":unsustained}
	print("HOP_METRIC ",phase," ",JSON.stringify(out))
	return out
func _key(down: bool) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = KEY_SPACE
	e.pressed = down
	Input.parse_input_event(e)
func _run() -> void:
	var backend := Backend.inspect()
	print("RUSTROLL_BACKEND ",JSON.stringify(backend))
	if not backend.verified_rapier: quit(2); return
	var room := _room()
	var crab := _spawn(room,true)
	crab.set_stance(0.0)
	await _ticks(420)
	crab.set_stance(1.0)
	var slow := await _sample(crab,"ordinary wide->narrow",180,false)
	_check(slow.air_ticks==0 and not slow.landed and slow.hop_count==0,"ordinary slow stance is not a hop")
	_check(slow.max_torque<=Crab.STANCE_TORQUE_LIMIT+0.001,"ordinary stance torque unchanged")
	room.queue_free(); await _ticks(3)
	room=_room()
	crab=_spawn(room,true)
	await _ticks(120)
	var stance:float=crab.stance_target
	_check(crab.begin_hop_charge(),"supported stance accepts charge")
	_check(not crab.begin_hop_charge(),"duplicate charge refused")
	_check(not crab.release_hop_charge() and crab.stance_target==stance and crab.hop_count==0,"early release restores target without firing")
	_check(crab.begin_hop_charge(),"new charge accepted")
	await _ticks(420)
	_check(crab.can_release_hop() and crab.hop_status()=="COMPRESSED","actual mechanical compression ready")
	_check(crab.release_hop_charge() and crab.hop_count==1,"one supported release accepted")
	_check(not crab.release_hop_charge(),"duplicate release refused")
	var hop := await _sample(crab,"spring release",180,true)
	_check(hop.longest_air>=6 and hop.air_ticks>=6 and hop.landed,"all three real wheels leave and regain contact")
	_check(hop.peak>slow.peak+0.08 and hop.peak_vertical>1.5,"peak core elevation and upward velocity exceed ordinary control")
	_check(hop.rejected==hop.air_ticks and hop.hop_count==1,"all in-air charge/release attempts refuse, one shot")
	_check(hop.max_torque<=Crab.HOP_STANCE_LIMIT+0.001 and not hop.after_pulse_unbounded and hop.pulse_remaining==0.0,"game pulse bounded then normal torque restored")
	_check(hop.upright>0.95 and hop.end_speed<0.2 and hop.contacts[0]>0 and hop.contacts[1]>0 and hop.contacts[2]>0,"stable actual three-contact landing")
	_check(crab.begin_hop_charge(),"new cycle possible after landing")
	crab.cancel_hop_charge()
	_check(not crab.hop_charging and crab.stance_target==1.0 and crab.hop_count==1,"cancel restores previous target")
	room.queue_free(); await _ticks(3)
	room=_room()
	crab=_spawn(room,false)
	await _ticks(120)
	_check(not crab.begin_hop_charge() and not crab.release_hop_charge() and crab.hop_count==0,"fixed chassis refuses hop")
	room.queue_free(); await _ticks(3)
	var lab := Lab.instantiate()
	root.add_child(lab)
	await _ticks(180)
	_key(true)
	await _ticks(300)
	_check(lab.robot.can_release_hop(),"ordinary lab Space press charges real stance")
	_key(false)
	await _ticks(5)
	_check(lab.robot.hop_count==1 and lab.robot.hop_pulse_remaining>0.0,"ordinary lab Space release activates once")
	await _ticks(120)
	_check(lab.robot.hop_count==1 and lab.robot.hop_pulse_remaining==0.0,"lab no automatic repeat")
	_key(true); await _ticks(5)
	lab._notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT)
	_key(false); await _ticks(5)
	_check(not lab.robot.hop_charging and lab.robot.hop_count==1,"focus loss cancels pending charge")
	print("HOP_RESULT ",JSON.stringify({"checks":checks,"failures":failures}))
	quit(0 if failures.is_empty() else 1)


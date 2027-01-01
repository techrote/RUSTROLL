extends SceneTree
const Crab = preload("res://robot/triwheel_crab.gd")
const Course = preload("res://robot/triwheel_crab_course.gd")
const Backend = preload("res://core/backend_probe.gd")
var failures: Array[String] = []
var checks := 0
func _initialize() -> void:
	call_deferred("_run")
func _check(ok: bool, label: String) -> void:
	checks += 1
	print("GRADE ", "PASS " if ok else "FAIL ", label)
	if not ok: failures.append(label)
func _ticks(count: int) -> void:
	for i in count: await physics_frame
func _phase(crab: Node3D, label: String, rates: Vector3, frames: int, brake := true) -> Dictionary:
	crab.set_motor_rates(rates, brake)
	var initial: Vector3 = crab.core.global_position
	var min_up := 1.0
	var contact_ticks := Vector3.ZERO
	var max_torque := 0.0
	var min_z := initial.z
	var max_y := initial.y
	var start_yaw: float = crab.core.global_basis.get_euler().y
	var rms_slip := 0.0
	var count := 0
	for i in frames:
		await physics_frame
		var s: Dictionary = crab.get_motion_snapshot()
		min_up = minf(min_up, s.upright)
		min_z = minf(min_z, s.position.z)
		max_y = maxf(max_y, s.position.y)
		for w in 3:
			max_torque = maxf(max_torque, absf(s.torques[w]))
			if s.wheel_contacts[w] > 0:
				contact_ticks[w] += 1
				# Signed tread-rate vs world-horizontal wheel centre velocity.
				# This is only a scrub proxy, not a manifold-level slip measurement.
				var tangent: Vector3 = (crab.core.global_basis * crab.axes[w]).cross(Vector3.UP).normalized()
				var slip: float = crab.wheels[w].linear_velocity.dot(tangent) - s.rates[w] * Crab.RADIUS
				rms_slip += slip * slip
				count += 1
	var s: Dictionary = crab.get_motion_snapshot()
	var delta: Vector3 = s.position - initial
	var result := {"phase": label, "delta": [delta.x, delta.y, delta.z], "start_z": initial.z, "final_z": s.position.z,
		"min_z": min_z, "max_rise": max_y - initial.y, "upright": min_up,
		"contact_ticks": [contact_ticks.x, contact_ticks.y, contact_ticks.z], "max_torque": max_torque,
		"speed": s.velocity.length(), "yaw_delta": wrapf(s.yaw - start_yaw, -PI, PI), "scrub_proxy_rms": sqrt(rms_slip / maxf(1.0, float(count)))}
	print("GRADE_METRIC ", JSON.stringify(result))
	_check(min_up > 0.8, label + " remains upright")
	_check(max_torque <= Crab.MOTOR_LIMIT + 0.01, label + " bounded motors")
	_check(contact_ticks.x > frames * 0.7 and contact_ticks.y > frames * 0.7 and contact_ticks.z > frames * 0.7, label + " actual wheel contacts")
	_check(is_finite(result.scrub_proxy_rms), label + " finite contact scrub proxy")
	return result
func _case(brake: bool, relieved: bool, full := false) -> Dictionary:
	var room := Node3D.new()
	root.add_child(room)
	var floor := StaticBody3D.new()
	room.add_child(floor)
	floor.position.y = -0.25
	var collision := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(40, 0.5, 40)
	collision.shape = box
	floor.add_child(collision)
	Course.build(room, false, true)
	var crab := Crab.new()
	crab.low_scrub = relieved
	room.add_child(crab)
	crab.set_motor_rates(Vector3.ZERO)
	await _ticks(100)
	var ascend := await _phase(crab, "ascent " + str(brake) + "/" + str(relieved), crab.radial_pair_rates(Vector3.FORWARD * 3.5), 390 if full else 220)
	var idle_expected := Crab.RELIEVED_GRIP if relieved else Crab.NORMAL_GRIP
	_check(is_equal_approx(crab.wheels[0].physics_material_override.friction, Crab.NORMAL_GRIP)
		and is_equal_approx(crab.wheels[1].physics_material_override.friction, Crab.NORMAL_GRIP)
		and is_equal_approx(crab.wheels[2].physics_material_override.friction, idle_expected),
		"only idle wheel receives relieved material if enabled")
	var hold := await _phase(crab, "stop " + str(brake) + "/" + str(relieved), Vector3.ZERO, 180, brake)
	_check(hold.max_torque > 0.01 if brake else hold.max_torque < 0.0001, "brake and coast differ in actual motor torque")
	var stop_expected := Crab.RELIEVED_GRIP if relieved and not brake else Crab.NORMAL_GRIP
	_check(crab.wheels.all(func(wheel): return is_equal_approx(wheel.physics_material_override.friction, stop_expected)),
		"stop/coast material matches demand")
	var reverse := await _phase(crab, "reverse " + str(brake) + "/" + str(relieved), crab.radial_pair_rates(Vector3.BACK * 3.5), 300)
	crab.low_scrub = false
	await _ticks(2)
	_check(crab.wheels.all(func(wheel): return is_equal_approx(wheel.physics_material_override.friction, Crab.NORMAL_GRIP)),
		"disabling profile restores all physical materials")
	room.queue_free()
	await _ticks(3)
	return {"ascent": ascend, "hold": hold, "reverse": reverse}
func _run() -> void:
	var backend := Backend.inspect()
	print("RUSTROLL_BACKEND ", JSON.stringify(backend))
	if not backend.verified_rapier:
		quit(2); return
	var powered := await _case(true, true)
	var coast := await _case(false, true)
	var rigid := await _case(true, false)
	var landing := await _case(true, true, true)
	_check(landing.ascent.final_z < -7.4 and landing.ascent.delta[1] > Course.RISE * 0.87, "physical raised landing reached")
	print("GRADE_COMPARISON ", JSON.stringify({"brake":powered,"coast":coast,"rigid":rigid}))
	# Assertions reflect physical requirements, not exact replay coordinates.
	_check(powered.ascent.max_rise > 0.22 and powered.ascent.final_z < -3.2 and powered.ascent.max_rise > rigid.ascent.max_rise + 0.10, "ascent gains actual height on physical grade")
	_check(absf(powered.hold.delta[2]) < 0.35 and powered.hold.speed < 0.2, "powered stop prevents significant rollback")
	_check(powered.reverse.delta[2] > 0.8 and powered.reverse.delta[1] < -0.08, "reversing pair descends under actual gravity")
	_check(absf(coast.hold.delta[2]) > absf(powered.hold.delta[2]) + 0.12, "coasting negative rolls more than powered stop")
	print("GRADE_RESULT ", JSON.stringify({"checks":checks, "failures":failures}))
	quit(0 if failures.is_empty() else 1)
extends SceneTree
const Crab = preload("res://robot/triwheel_crab.gd")
const Backend = preload("res://core/backend_probe.gd")
var failures: Array[String] = []
var checks := 0
func _initialize() -> void:
	call_deferred("_run")
func _check(value: bool, label: String) -> void:
	checks += 1
	print("CRAB ", "PASS " if value else "FAIL ", label)
	if not value: failures.append(label)
func _ticks(count: int) -> void:
	for i in count: await physics_frame
func _case(label: String, command: Vector3, brake: bool, frames: int, mixer_mode := 0) -> Dictionary:
	var room := Node3D.new()
	root.add_child(room)
	var floor := StaticBody3D.new()
	room.add_child(floor)
	floor.position.y = -0.25
	var collision := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(100, 0.5, 100)
	collision.shape = box
	floor.add_child(collision)
	var crab := Crab.new()
	room.add_child(crab)
	crab.set_motor_rates(Vector3.ZERO, true)
	await _ticks(100)
	var start := crab.core.global_transform
	if mixer_mode == 2:
		crab.set_motor_rates(crab.radial_pair_rates(Vector3(command.x, 0, command.z)), brake)
	else:
		crab.set_motor_rates(crab.mixer(Vector3(command.x, 0, command.z), command.y) if mixer_mode == 1 else command, brake)
	var angle := 0.0
	var previous: float = crab.core.global_basis.get_euler().y
	var min_up := 1.0
	var contact_ticks := Vector3.ZERO
	var max_torque := 0.0
	var third_motor_sum := 0.0
	for i in frames:
		await physics_frame
		var s: Dictionary = crab.get_motion_snapshot()
		angle += wrapf(float(s.yaw) - previous, -PI, PI)
		previous = s.yaw
		third_motor_sum += absf(s.torques.z)
		min_up = minf(min_up, s.upright)
		for w in 3:
			if s.wheel_contacts[w] > 0: contact_ticks[w] += 1
			max_torque = maxf(max_torque, absf(s.torques[w]))
	var final := crab.get_motion_snapshot()
	var delta: Vector3 = crab.core.global_position - start.origin
	var result := {"case": label, "delta": [delta.x, delta.y, delta.z], "yaw": angle, "upright": min_up,
		"contact_ticks": [contact_ticks.x, contact_ticks.y, contact_ticks.z], "max_motor": max_torque, "third_motor_sum": third_motor_sum,
		"speed": final.velocity.length(), "rates": [final.rates.x, final.rates.y, final.rates.z]}
	print("CRAB_METRIC ", JSON.stringify(result))
	_check(max_torque <= Crab.MOTOR_LIMIT + 0.01, label + " bounded torques")
	_check(min_up > 0.75, label + " remains upright")
	_check(contact_ticks.x > frames * 0.7 and contact_ticks.y > frames * 0.7 and contact_ticks.z > frames * 0.7, label + " three actual contacts")
	room.queue_free()
	await _ticks(3)
	return result
func _run() -> void:
	var backend := Backend.inspect()
	print("RUSTROLL_BACKEND ", JSON.stringify(backend))
	if not backend.verified_rapier:
		quit(2); return
	var passive := await _case("passive", Vector3.ZERO, true, 180)
	var yaw := await _case("yaw", Vector3.ONE * 9.0, true, 180)
	var translate := await _case("opposite/brake", Vector3(-9, 9, 0), true, 180)
	var reverse := await _case("opposite/reverse", Vector3(9, -9, 0), true, 180)
	var mixed := await _case("mixer/open-loop diagonal", Vector3(1.5, 0, 1.5), true, 180, 1)
	var snapped := await _case("sector/snapped side", Vector3(3.5, 0, 0), true, 180, 2)
	var coast := await _case("opposite/coast", Vector3(-9, 9, 0), false, 180)
	_check(absf(passive.yaw) < 0.12 and Vector2(passive.delta[0], passive.delta[2]).length() < 0.15, "passive negative remains near start")
	_check(absf(yaw.yaw) > 0.5, "equal signs generate genuine yaw")
	_check(Vector2(yaw.delta[0], yaw.delta[2]).length() < 0.9, "equal signs mostly spin rather than translate")
	_check(translate.delta[2] > 0.35 and absf(translate.delta[2]) > absf(translate.delta[0]), "opposite signs translate mainly along third radial axis")
	_check(coast.delta[2] > 0.35 and absf(coast.delta[2]) > absf(coast.delta[0]), "coasting third disc translates mainly along third radial axis")
	_check(reverse.delta[2] < -0.35 and absf(reverse.delta[2]) > absf(reverse.delta[0]), "reversing pair reverses radial movement")
	_check(absf(translate.yaw) < 0.4 and absf(reverse.yaw) < 0.4, "matched opposite-pair yaw drift remains small")
	_check(coast.third_motor_sum < 0.0001 and translate.third_motor_sum > 0.01, "coasting truly removes third motor torque; braking does not")
	_check(snapped.delta[0] > 0.8 and absf(snapped.yaw) < 0.4, "side command chooses stable physical radial pair")
	# Keep the raw diagonal experiment observable; it is NOT admitted as accurate
	# omnidirectional motion. No pass criterion is relaxed to claim diagonal fidelity.
	print("CRAB_EXPERIMENTAL_DIAGONAL ", JSON.stringify(mixed))
	print("CRAB_RESULT ", JSON.stringify({"checks": checks, "failures": failures}))
	quit(0 if failures.is_empty() else 1)

extends SceneTree
const Lab = preload("res://core/triwheel_crab_lab.tscn")
const Backend = preload("res://core/backend_probe.gd")
const Crab = preload("res://robot/triwheel_crab.gd")
var failures: Array[String] = []
var checks := 0

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, label: String) -> void:
	checks += 1
	print("PRESET ", "PASS " if ok else "FAIL ", label)
	if not ok: failures.append(label)

func _ticks(n: int) -> void:
	for i in n: await physics_frame

func _key(code: Key, pressed: bool, echo := false) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = pressed
	event.echo = echo
	Input.parse_input_event(event)

func _tap(code: Key) -> void:
	_key(code, true)
	await _ticks(2)
	_key(code, false)
	await _ticks(2)

func _run() -> void:
	var backend := Backend.inspect()
	print("RUSTROLL_BACKEND ", JSON.stringify(backend))
	if not backend.verified_rapier: quit(2); return
	var lab := Lab.instantiate()
	root.add_child(lab)
	await _ticks(360)
	var crab: Node3D = lab.robot
	var before: Dictionary = crab.get_motion_snapshot()
	_check(crab.variable_stance and crab.legs.size() == 3, "ordinary lab articulated")
	_key(KEY_7, true)
	await _ticks(2)
	var requested: Dictionary = crab.get_motion_snapshot()
	_check(is_zero_approx(requested.stance_target), "7 immediately selects wide")
	_check(absf(requested.stance_control - before.stance_control) <= 0.04, "selection does not snap physical actuator")
	_key(KEY_7, false)
	await _ticks(420)
	var wide: Dictionary = crab.get_motion_snapshot()
	_check(wide.support_margin_valid and wide.upright > 0.95, "wide preset native support")
	_check(wide.stance_angles.x < 0.32 and wide.stance_angles.y < 0.32 and wide.stance_angles.z < 0.32, "wide actual arms")
	await _tap(KEY_9)
	_check(is_equal_approx(crab.stance_target, 1.0), "9 selects narrow")
	await _ticks(420)
	var narrow: Dictionary = crab.get_motion_snapshot()
	_check(narrow.support_margin_valid and narrow.upright > 0.95, "narrow preset native support")
	_check(narrow.position.y - wide.position.y > 0.25, "actual higher chassis")
	_check(wide.footprint.length() - narrow.footprint.length() > 0.04, "narrower physical footprint")
	await _tap(KEY_8)
	_check(is_equal_approx(crab.stance_target, 0.5), "8 selects mid")
	await _ticks(420)
	var middle: Dictionary = crab.get_motion_snapshot()
	_check(middle.position.y > wide.position.y + 0.08 and middle.position.y < narrow.position.y - 0.08, "mid actual height between ends")
	# Fine adjustment remains available after a recall.
	_key(KEY_X, true)
	await _ticks(20)
	_key(KEY_X, false)
	await _ticks(2)
	_check(crab.stance_target > 0.6 and crab.stance_target < 0.8, "X fine-adjusts without changing saved preset")
	await _tap(KEY_8)
	_check(is_equal_approx(crab.stance_target, 0.5), "recall restores mid after fine adjustment")
	# Hold space charges wide. A preset cannot interrupt the existing charge.
	await _ticks(400)
	_key(KEY_SPACE, true)
	await _ticks(3)
	_check(crab.hop_charging, "ordinary space charges supported arms")
	await _tap(KEY_9)
	_check(crab.hop_charging and is_zero_approx(crab.stance_target), "preset cannot interrupt charge")
	# Deliberately cancel rather than trigger unrelated hop replay.
	crab.cancel_hop_charge()
	_key(KEY_SPACE, false)
	await _ticks(3)
	_check(not crab.hop_charging and crab.hop_count == 0, "cancel leaves zero released hops")
	# Echo and key-up alone may never issue a fresh stance.
	_key(KEY_7, true, true)
	await _ticks(3)
	_key(KEY_7, false)
	await _ticks(3)
	_check(is_equal_approx(crab.stance_target, 0.5), "echo/release ignored")
	await _tap(KEY_V)
	crab = lab.robot
	await _ticks(5)
	var fixed_target: float = crab.stance_target
	await _tap(KEY_9)
	_check(not crab.variable_stance and crab.legs.is_empty() and is_equal_approx(crab.stance_target, fixed_target), "fixed conventional model ignores presets")
	print("PRESET_METRIC ", JSON.stringify({"wide":wide.position.y, "middle":middle.position.y, "narrow":narrow.position.y, "wide_footprint":wide.footprint.length(), "narrow_footprint":narrow.footprint.length()}))
	print("PRESET_RESULT ", JSON.stringify({"checks":checks, "failures":failures}))
	quit(0 if failures.is_empty() else 1)

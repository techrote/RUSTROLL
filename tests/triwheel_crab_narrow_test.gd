extends SceneTree
## Physical open-roof slot: narrow stance versus wide stance and open floor.
const Crab = preload("res://robot/triwheel_crab.gd")
const Course = preload("res://robot/triwheel_crab_course.gd")
const Lab = preload("res://core/triwheel_crab_lab.tscn")
const Backend = preload("res://core/backend_probe.gd")
const DIST := Course.NARROW_DISTANCE
var checks := 0
var failed: Array[String] = []
func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, label: String) -> void:
	checks += 1
	print("NARROW ", "PASS " if ok else "FAIL ", label)
	if not ok: failed.append(label)

func _ticks(n: int) -> void:
	for i in n:
		await physics_frame

func _drive(crab: Node3D, posts: Array[StaticBody3D], ticks: int, stop_at_contact := false) -> Dictionary:
	var start: Vector3 = crab.core.global_position
	crab.set_drive_command(Vector3.BACK * 3.5, 0.0)
	var hits := 0
	var min_up := 1.0
	var supported := 0
	var max_torque := 0.0
	var max_side := 0.0
	var cleared := false
	var wheel_min_z := 0.0
	var clear_at := -1
	for i in ticks:
		await physics_frame
		var s: Dictionary = crab.get_motion_snapshot()
		min_up = minf(min_up, s.upright)
		max_side = maxf(max_side, absf(s.position.x))
		if s.support_margin_valid:
			supported += 1
		for j in 3:
			max_torque = maxf(max_torque, absf(s.torques[j]))
		var collided := false
		for wheel in crab.wheels:
			for post in posts:
				if wheel.get_colliding_bodies().has(post): collided = true
		wheel_min_z = INF
		for wheel in crab.wheels:
			wheel_min_z = minf(wheel_min_z, wheel.global_position.z)
		if wheel_min_z > DIST + Course.NARROW_LENGTH * 0.5 + Crab.RADIUS and absf(s.position.x) < Course.NARROW_WIDTH * 0.5 and not collided and not cleared:
			cleared = true
			clear_at = i+1
		if collided:
			hits += 1
			if stop_at_contact: break
	var s: Dictionary = crab.get_motion_snapshot()
	return {"z":s.position.z, "x":s.position.x, "dz":s.position.z-start.z,
		"hits":hits, "all_wheels_cleared":cleared, "clear_at":clear_at, "wheel_min_z":wheel_min_z, "support_ticks":supported, "min_upright":min_up,
		"max_motor_torque":max_torque, "max_side":max_side, "target":s.stance_target, "angles":str(s.stance_angles)}

func _case(target: float, slot: bool, recovery := false) -> Dictionary:
	var room := Node3D.new()
	root.add_child(room)
	var floor := StaticBody3D.new()
	room.add_child(floor)
	floor.position.y = -0.25
	var shape := BoxShape3D.new()
	shape.size = Vector3(30, 0.5, 30)
	var collision := CollisionShape3D.new()
	collision.shape = shape
	floor.add_child(collision)
	var posts: Array[StaticBody3D] = []
	if slot:
		var passage := Course.build_narrow_passage(room, false)
		posts.append(passage.get_node("Left"))
		posts.append(passage.get_node("Right"))
	var crab := Crab.new()
	crab.variable_stance = true
	crab.low_scrub = true
	crab.heading_assist = true
	room.add_child(crab)
	crab.set_drive_command(Vector3.ZERO, 0.0)
	crab.set_stance(target)
	await _ticks(300)
	var pre: Dictionary = crab.get_motion_snapshot()
	var first := await _drive(crab, posts, 240, recovery)
	var result := {"target":target, "slot":slot, "first":first,
		"initial_height":pre.position.y,"initial_angles":str(pre.stance_angles),"initial_span":str(pre.footprint)}
	if recovery:
		crab.set_drive_command(Vector3.FORWARD * 3.5, 0.0)
		await _ticks(100)
		result["backoff_z"] = crab.core.global_position.z
		crab.set_drive_command(Vector3.ZERO, 0.0)
		crab.set_stance(1.0)
		await _ticks(300)
		var after: Dictionary = crab.get_motion_snapshot()
		result["raised"] = {"z":after.position.z,"height":after.position.y,"angles":str(after.stance_angles)}
		result["recovery"] = await _drive(crab, posts, 360)
	print("NARROW_METRIC ", JSON.stringify(result))
	room.queue_free()
	await _ticks(3)
	return result

func _run() -> void:
	var b := Backend.inspect()
	print("RUSTROLL_BACKEND ", JSON.stringify(b))
	if not b.verified_rapier:
		quit(2)
		return
	var open_wide := await _case(0.0, false)
	var narrow := await _case(1.0, true)
	var wide := await _case(0.0, true)
	var early := await _case(0.0, true, true)
	var exit_z := DIST + Course.NARROW_LENGTH * 0.5 + 0.4
	_check(open_wide.first.z > exit_z, "wide clears matching open floor")
	_check(narrow.first.all_wheels_cleared and narrow.first.max_side < Course.NARROW_WIDTH * 0.5, "narrow/high clears the open roof slot")
	_check(not wide.first.all_wheels_cleared and wide.first.z < exit_z and wide.first.hits > 20, "wide/low physically blocked by side contacts")
	_check(early.first.hits == 1 and early.backoff_z < early.first.z - 0.2 and early.recovery.all_wheels_cleared, "same chassis backs away, narrows and fully passes")
	_check(narrow.first.min_upright >= 0.93 and wide.first.min_upright >= 0.93 and early.recovery.min_upright >= 0.93, "upright actual game bodies during all compared stages")
	_check(narrow.first.max_motor_torque <= Crab.MOTOR_LIMIT + 0.001 and wide.first.max_motor_torque <= Crab.MOTOR_LIMIT + 0.001, "ordinary bounded axle torque")
	var lab := Lab.instantiate()
	root.add_child(lab)
	await _ticks(5)
	_check(is_instance_valid(lab.get_node_or_null("ServiceClearance")) and lab.get_node_or_null("NarrowServicePassage") == null and lab.course_nodes.size() == 2 and lab.course_nodes[0].has_node("Grade"), "default lab retains original grade and low-beam track")
	var switch := InputEventKey.new()
	switch.physical_keycode = KEY_N
	switch.pressed = true
	lab._unhandled_key_input(switch)
	await _ticks(5)
	var fixture := lab.get_node_or_null("NarrowServicePassage")
	_check(is_instance_valid(fixture), "N track contains shared slot")
	if is_instance_valid(fixture):
		var left: StaticBody3D = fixture.get_node("Left")
		var right: StaticBody3D = fixture.get_node("Right")
		var lc: CollisionShape3D = left.get_child(0)
		var rc: CollisionShape3D = right.get_child(0)
		_check(is_equal_approx(right.position.x - left.position.x - lc.shape.size.x, Course.NARROW_WIDTH) and is_equal_approx(lc.shape.size.z, rc.shape.size.z), "exact playable collider opening")
		_check(is_equal_approx(fixture.rotation.y, Course.NARROW_ANGLE), "playable slot aligned with tested radial pair")
	_check(lab.telemetry.text.contains("narrow slot"), "HUD exposes the maneuver")
	var player: Node3D = lab.robot
	player.low_scrub = true
	player.heading_assist = true
	player.set_stance(1.0)
	player.set_drive_command(Vector3.ZERO, 0.0)
	await _ticks(300)
	# Same S input demand as ordinary play on the selected physical track.
	player.set_drive_command(Vector3.BACK * 3.5, 0.0)
	var route_clear := false
	var route_ticks := 0
	var max_route_side := 0.0
	if is_instance_valid(fixture):
		for i in 420:
			await physics_frame
			var local: Vector3 = fixture.to_local(player.core.global_position)
			var min_wheel_z := INF
			for wheel in player.wheels:
				min_wheel_z = minf(min_wheel_z, fixture.to_local(wheel.global_position).z)
			if local.z > Course.NARROW_DISTANCE - Course.NARROW_LENGTH * 0.5 and local.z < Course.NARROW_DISTANCE + Course.NARROW_LENGTH * 0.5:
				max_route_side = maxf(max_route_side, absf(local.x))
			if min_wheel_z > Course.NARROW_DISTANCE + Course.NARROW_LENGTH * 0.5 + Crab.RADIUS and absf(local.x) < Course.NARROW_WIDTH * 0.5:
				route_clear = true
				route_ticks = i + 1
				break
	print("NARROW_LAB_ROUTE ", JSON.stringify({"clear":route_clear,"ticks":route_ticks,"max_side_in_slot":max_route_side,"position":str(player.core.global_position)}))
	_check(route_clear and max_route_side < Course.NARROW_WIDTH * 0.5, "native playable lab S route clears all wheel centers")
	lab._unhandled_key_input(switch)
	await _ticks(5)
	_check(is_instance_valid(lab.get_node_or_null("ServiceClearance")) and lab.get_node_or_null("NarrowServicePassage") == null and lab.course_nodes.size() == 2 and lab.course_nodes[0].has_node("Grade") and lab.robot.low_scrub and lab.robot.heading_assist and lab.robot.variable_stance, "N returns to original track with preferences and ordinary fresh respawn")
	print("NARROW_RESULT ", JSON.stringify({"checks":checks,"failures":failed}))
	quit(0 if failed.is_empty() else 1)

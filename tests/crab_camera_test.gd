extends SceneTree
const LabScene = preload("res://core/triwheel_crab_lab.tscn")
var checks := 0
var failures := 0
func check(label: String, good: bool) -> void:
	checks += 1
	if not good:
		failures += 1
	print(("PASS " if good else "FAIL ") + label)
func button(index: MouseButton, down: bool) -> InputEventMouseButton:
	var e := InputEventMouseButton.new()
	e.button_index = index
	e.pressed = down
	return e
func motion(delta: Vector2) -> InputEventMouseMotion:
	var e := InputEventMouseMotion.new()
	e.relative = delta
	return e
func _initialize() -> void:
	call_deferred("run")
func run() -> void:
	var lab = LabScene.instantiate()
	root.add_child(lab)
	await process_frame
	check("actual Rapier backend", PhysicsServer3D.get_class().to_lower().contains("rapier"))
	check("stock exact starting offset", lab._view_offset() == Vector3(5, 5.8, 7))
	var initial := Vector3(lab._view_offset())
	lab._unhandled_input(motion(Vector2(100, 20)))
	check("unheld motion leaves stock view", lab._view_offset() == initial)
	lab._unhandled_input(button(MOUSE_BUTTON_RIGHT,true))
	lab._unhandled_input(motion(Vector2(400, 25)))
	check("held orbit moves azimuth, maintains distance", absf(lab._view_offset().length() - initial.length()) < 0.001 and lab._view_offset().distance_to(initial) > 5)
	lab._unhandled_input(motion(Vector2(0, 10000)))
	check("upper bound", is_equal_approx(lab.view_elevation, lab.MAX_ELEVATION))
	lab._unhandled_input(motion(Vector2(0, -20000)))
	check("lower bound", is_equal_approx(lab.view_elevation, lab.MIN_ELEVATION))
	lab._unhandled_input(button(MOUSE_BUTTON_RIGHT, false))
	var orbit := Vector3(lab._view_offset())
	lab._unhandled_input(motion(Vector2(100, 50)))
	check("button release stops orbit", lab._view_offset() == orbit)
	for i in 30:
		lab._unhandled_input(button(MOUSE_BUTTON_WHEEL_UP, true))
	check("close zoom bounded", is_equal_approx(lab.view_zoom, 0.55))
	for i in 40:
		lab._unhandled_input(button(MOUSE_BUTTON_WHEEL_DOWN, true))
	check("far zoom bounded", is_equal_approx(lab.view_zoom, 1.9))
	lab._unhandled_input(button(MOUSE_BUTTON_RIGHT, true))
	lab._notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT)
	check("focus loss releases drag", not lab.view_dragging)
	var actor = lab.robot
	for i in 100:
		await physics_frame
	var before: Vector3 = actor.core.global_position
	actor.set_motor_rates(Vector3(-9,9,0))
	for i in 140:
		await physics_frame
	lab._camera_follow(10.0)
	var moved: Vector3 = actor.core.global_position - before
	var view_error: float = (lab.camera.global_position - actor.core.global_position).distance_to(lab._view_offset())
	var look_dot: float = (-lab.camera.global_basis.z).dot((actor.core.global_position + Vector3.UP * 0.15 - lab.camera.global_position).normalized())
	check("native actor moved on physical wheel contact", moved.length() > 0.5 and int(actor.wheels[0].get_contact_count()) > 0)
	check("orbit follows moving native actor", view_error < 0.001 and look_dot > 0.999)
	var rates: Vector3 = actor.requested
	var reset := InputEventKey.new()
	reset.physical_keycode = KEY_F
	reset.pressed = true
	lab._unhandled_key_input(reset)
	lab._camera_follow(10.0)
	check("F restores exact stock chase offset", lab._view_offset() == initial and (lab.camera.global_position - actor.core.global_position).distance_to(initial) < 0.001)
	check("view reset leaves actor and demands alone", lab.robot == actor and actor.requested == rates)
	print("CAMERA_RECEIPT ", JSON.stringify({"movement":str(moved),"view_error":view_error,"look_dot":look_dot,"rates":str(rates),"checks":checks,"failures":failures}))
	quit(1 if failures else 0)

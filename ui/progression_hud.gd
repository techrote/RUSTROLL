extends Label
const ServiceNavigation = preload("res://ui/service_navigation.gd")
var session: Node
var service_focus_index := 0
var passport_mode := 0

func attach(progression: Node) -> void:
	session = progression
	position = Vector2(22, 120)
	add_theme_font_size_override("font_size", 18)
	add_theme_color_override("font_color", Color("#f3d398"))
	add_theme_color_override("font_shadow_color", Color("#171b1e"))
	add_theme_constant_override("shadow_offset_x", 2)
	add_theme_constant_override("shadow_offset_y", 2)

func _unhandled_key_input(event: InputEvent) -> void:
	if not is_instance_valid(session) or not event is InputEventKey or not event.pressed or event.echo or event.ctrl_pressed or event.alt_pressed or event.shift_pressed or event.meta_pressed:
		return
	if event.physical_keycode == KEY_P:
		service_focus_index = (service_focus_index + 1) % ServiceNavigation.MODES.size()
		get_viewport().set_input_as_handled()
	elif event.physical_keycode == KEY_F2:
		passport_mode = (passport_mode + 1) % 3
		get_viewport().set_input_as_handled()

func _process(_delta: float) -> void:
	if is_instance_valid(session):
		var mode: String = ServiceNavigation.MODES[service_focus_index]
		if passport_mode == 0:
			var descent: String = session.active_descent_text()
			# Keep the drive-critical information in view during a descent;
			# normal service/custody guidance returns as soon as the run clears.
			text = descent + "\nF2 PB passport" if not descent.is_empty() else session.display_text() + "\nP track [" + mode + "] • " + session.service_navigation_text(mode) + "\nF2 PB passport"
		else:
			text = session.passport_text(passport_mode==2) + "\nF2 "+("all assists" if passport_mode==1 else "return to yard HUD")

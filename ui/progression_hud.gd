extends Label
const ServiceNavigation = preload("res://ui/service_navigation.gd")
var session: Node
var service_focus_index := 0

func attach(progression: Node) -> void:
	session = progression
	position = Vector2(22, 120)
	add_theme_font_size_override("font_size", 18)
	add_theme_color_override("font_color", Color("#f3d398"))
	add_theme_color_override("font_shadow_color", Color("#171b1e"))
	add_theme_constant_override("shadow_offset_x", 2)
	add_theme_constant_override("shadow_offset_y", 2)

func _unhandled_key_input(event: InputEvent) -> void:
	if is_instance_valid(session) and event is InputEventKey and event.physical_keycode == KEY_P and event.pressed and not event.echo and not event.ctrl_pressed and not event.alt_pressed and not event.shift_pressed and not event.meta_pressed:
		service_focus_index = (service_focus_index + 1) % ServiceNavigation.MODES.size()
		get_viewport().set_input_as_handled()

func _process(_delta: float) -> void:
	if is_instance_valid(session):
		var mode: String = ServiceNavigation.MODES[service_focus_index]
		text = session.display_text() + "\nP track [" + mode + "] • " + session.service_navigation_text(mode)

extends Label
var session: Node
func attach(progression: Node) -> void:
	session = progression
	position = Vector2(22, 120)
	add_theme_font_size_override("font_size", 18)
	add_theme_color_override("font_color", Color("#f3d398"))
	add_theme_color_override("font_shadow_color", Color("#171b1e"))
	add_theme_constant_override("shadow_offset_x", 2)
	add_theme_constant_override("shadow_offset_y", 2)
func _process(_delta: float) -> void:
	if is_instance_valid(session):
		text = session.display_text()

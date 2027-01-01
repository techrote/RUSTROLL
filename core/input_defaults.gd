extends RefCounted
static func install() -> void:
	var keys := {"roll_forward": [KEY_W, KEY_UP], "roll_back": [KEY_S, KEY_DOWN],
		"roll_left": [KEY_A, KEY_LEFT], "roll_right": [KEY_D, KEY_RIGHT],
		"lean_left": [KEY_Q], "lean_right": [KEY_E], "hop": [KEY_SPACE],
		"brake": [KEY_SHIFT], "slide": [KEY_C], "deploy_skid": [KEY_V], "recover": [KEY_R],
		"overdrive": [KEY_H], "precision_drive": [KEY_T], "service_pivot": [KEY_G], "self_right": [KEY_Y],
		"air_pitch_up": [KEY_I], "air_pitch_down": [KEY_K],
		"camera_left": [KEY_Z], "camera_right": [KEY_X], "camera_center": [KEY_B], "camera_motion_toggle": [KEY_M]}
	for action: String in keys:
		if InputMap.has_action(action):
			continue
		InputMap.add_action(action)
		for code: int in keys[action]:
			var ev := InputEventKey.new()
			ev.physical_keycode = code
			InputMap.action_add_event(action, ev)
	# This initial keyboard mapping is authoritative only if no mapping exists.

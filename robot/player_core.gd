extends RigidBody3D
## Only this actual physical body may activate world route markers.
func is_player_core() -> bool:
	return is_in_group("rustroll_player_core") and is_instance_valid(get_parent()) and get_parent().is_active_player()

func get_motion_snapshot() -> Dictionary:
	return get_parent().get_motion_snapshot()

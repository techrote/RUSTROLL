extends RigidBody3D
## Only this actual physical body may activate world route markers.
func is_player_core() -> bool:
	return is_in_group("rustroll_player_core") and is_instance_valid(get_parent()) and get_parent().is_active_player()

func get_motion_snapshot() -> Dictionary:
	return get_parent().get_motion_snapshot()

# Track native local shape ownership, not a proximity guess or whole-core hit.
var contacted_shapes: Array[Object] = []

func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	contacted_shapes.clear()
	for i in state.get_contact_count():
		var owner_id := shape_find_owner(state.get_contact_local_shape(i))
		var owner := shape_owner_get_owner(owner_id)
		if is_instance_valid(owner) and owner not in contacted_shapes:
			contacted_shapes.append(owner)

func has_shape_contact(shape: CollisionShape3D) -> bool:
	return shape in contacted_shapes

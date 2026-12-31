extends Area3D
## World events only; progression decides eligibility/bank and deduplicates runs.
signal reached(marker_id: String, kind: String, snapshot: Dictionary)
var marker_id := ""
var kind := ""
var expected_player: RigidBody3D

func configure(id: String, marker_kind: String, size: Vector3) -> void:
	marker_id = id
	kind = marker_kind
	collision_layer = 0
	collision_mask = 2
	monitorable = false
	var box := BoxShape3D.new()
	box.size = size
	var volume := CollisionShape3D.new()
	volume.shape = box
	add_child(volume)
	body_entered.connect(_entered)

func _entered(body: Node3D) -> void:
	if body != expected_player or not is_instance_valid(expected_player):
		return
	if not body.is_in_group("rustroll_player_core") or not body.has_method("is_player_core") or not body.is_player_core():
		return
	reached.emit(marker_id, kind, body.get_motion_snapshot())

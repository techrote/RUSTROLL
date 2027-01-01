extends RefCounted
## Physical grade and landing in the isolated experimental game lab.
## Shared by the playable scene and native qualification.
const TOE_Z := 1.6
const RUN := 4.8
const WIDTH := 6.0
const GRADE := deg_to_rad(8.0)
const RISE := RUN * tan(GRADE)

static func build(parent: Node3D, visuals := true, reversed := false) -> Node3D:
	var course := Node3D.new()
	parent.add_child(course)
	course.rotate_y(PI if reversed else 0.0)
	var length := RUN / cos(GRADE)
	var thickness := 0.18
	var slab := BoxShape3D.new()
	slab.size = Vector3(WIDTH, thickness, length)
	# Top face starts on the flat floor and ends at exactly RISE.
	var basis := Basis(Vector3.RIGHT, -GRADE)
	var origin := Vector3(0, RISE * 0.5, TOE_Z + RUN * 0.5) - basis.y * thickness * 0.5
	_block(course, "Grade", slab, Transform3D(basis, origin), visuals, Color(0.32, 0.39, 0.35))
	var deck := BoxShape3D.new()
	deck.size = Vector3(WIDTH, RISE, 3.6)
	_block(course, "Landing", deck, Transform3D(Basis.IDENTITY, Vector3(0, RISE * 0.5, TOE_Z + RUN + 1.8)), visuals, Color(0.34, 0.29, 0.23))

	return course

static func _block(parent: Node3D, label: String, shape: BoxShape3D, pose: Transform3D, visuals: bool, color: Color) -> void:
	var body := StaticBody3D.new()
	body.name = label
	body.transform = pose
	parent.add_child(body)
	var collision := CollisionShape3D.new()
	collision.shape = shape
	body.add_child(collision)
	if visuals:
		var mesh := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = shape.size
		mesh.mesh = box
		var mat := StandardMaterial3D.new()
		mat.albedo_color = color
		mesh.material_override = mat
		body.add_child(mesh)
# A low-service passage at the flat opposite side of the grade: just
# physical game geometry, no scripted stance or teleport at the threshold.
const CLEARANCE_HEIGHT := 0.98
const CLEARANCE_Z := 2.5
const CLEARANCE_LENGTH := 0.85
const CLEARANCE_WIDTH := 6.0
const CLEARANCE_BEAM := 0.30

static func build_clearance(parent: Node3D, visuals := true) -> Node3D:
	var portal := Node3D.new()
	portal.name = "ServiceClearance"
	parent.add_child(portal)
	var beam := BoxShape3D.new()
	beam.size = Vector3(CLEARANCE_WIDTH + 2.0 * CLEARANCE_BEAM, CLEARANCE_BEAM, CLEARANCE_LENGTH)
	_block(portal, "ClearanceBeam", beam, Transform3D(Basis.IDENTITY,
		Vector3(0, CLEARANCE_HEIGHT + CLEARANCE_BEAM * 0.5, CLEARANCE_Z)), visuals, Color(0.62, 0.39, 0.10))
	for side in [-1.0, 1.0]:
		var post := BoxShape3D.new()
		post.size = Vector3(CLEARANCE_BEAM, CLEARANCE_HEIGHT, CLEARANCE_LENGTH)
		_block(portal, "LeftPost" if side < 0.0 else "RightPost", post, Transform3D(Basis.IDENTITY,
			Vector3(side * (CLEARANCE_WIDTH + CLEARANCE_BEAM) * 0.5, CLEARANCE_HEIGHT * 0.5, CLEARANCE_Z)), visuals, Color(0.31, 0.35, 0.32))
	return portal


# Open-roof service slot: the counterpart to the low overhead beam.
# The same game-only geometry is used by the playable lab and the native test.
const NARROW_WIDTH := 2.17
const NARROW_LENGTH := 3.0
const NARROW_HEIGHT := 1.45
const NARROW_POST := 1.15
const NARROW_DISTANCE := 2.5
const NARROW_ANGLE := 0.0

static func build_narrow_passage(parent: Node3D, visuals := true) -> Node3D:
	var passage := Node3D.new()
	passage.name = "NarrowServicePassage"
	passage.rotate_y(NARROW_ANGLE)
	parent.add_child(passage)
	for side in [-1.0, 1.0]:
		var post := BoxShape3D.new()
		post.size = Vector3(NARROW_POST, NARROW_HEIGHT, NARROW_LENGTH)
		_block(passage, "Left" if side < 0.0 else "Right", post, Transform3D(Basis.IDENTITY,
			Vector3(side * (NARROW_WIDTH + NARROW_POST) * 0.5, NARROW_HEIGHT * 0.5, NARROW_DISTANCE)), visuals, Color(0.39, 0.33, 0.20))
	return passage

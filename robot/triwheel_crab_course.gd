extends RefCounted
## Physical grade and landing in the isolated experimental game lab.
## Shared by the playable scene and native qualification.
const TOE_Z := 1.6
const RUN := 4.8
const WIDTH := 6.0
const GRADE := deg_to_rad(8.0)
const RISE := RUN * tan(GRADE)

static func build(parent: Node3D, visuals := true, reversed := false) -> void:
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
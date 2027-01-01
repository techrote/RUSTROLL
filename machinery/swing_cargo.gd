extends Node3D
## In-world suspended cargo cage. Gravity and a native pin constraint supply
## all return motion; collision does not trigger animation or score.
const PIVOT_HEIGHT := 3.9
const CAGE_HEIGHT := 1.12
const CAGE_WIDTH := 2.6
const ROPE_LENGTH := 2.90
var anchor: StaticBody3D
var cargo: RigidBody3D
var pin: PinJoint3D

func _material(color: Color, metal: float) -> StandardMaterial3D:
	var result := StandardMaterial3D.new()
	result.albedo_color = color
	result.metallic = metal
	result.roughness = .8
	return result

func _box(parent: Node3D, pos: Vector3, size: Vector3, mat: Material) -> void:
	var visual := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	visual.mesh = mesh
	visual.material_override = mat
	visual.position = pos
	parent.add_child(visual)

func _ready() -> void:
	var iron := _material(Color("#424945"),.65)
	var rust := _material(Color("#9a5e35"),.55)
	var stripe := _material(Color("#e3b04e"),.2)
	anchor = StaticBody3D.new()
	anchor.name = "CargoAnchor"
	anchor.position.y = PIVOT_HEIGHT
	anchor.collision_layer = 0
	anchor.collision_mask = 0
	add_child(anchor)
	_box(anchor,Vector3.ZERO,Vector3(.4,.35,.6),iron)
	cargo = RigidBody3D.new()
	cargo.name = "SuspendedCargo"
	cargo.position.y = PIVOT_HEIGHT-ROPE_LENGTH
	cargo.mass = 12.
	cargo.angular_damp = 1.15
	cargo.linear_damp = .12
	cargo.collision_layer = 1
	cargo.collision_mask = 2|4
	cargo.contact_monitor = true
	cargo.max_contacts_reported = 16
	add_child(cargo)
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(CAGE_WIDTH,CAGE_HEIGHT,.78)
	col.shape = shape
	cargo.add_child(col)
	_box(cargo,Vector3.ZERO,shape.size,rust)
	for x in [-1.1,-.55,0.,.55,1.1]:
		_box(cargo,Vector3(x,0,.405),Vector3(.11,CAGE_HEIGHT,.055),iron)
		_box(cargo,Vector3(x,0,-.405),Vector3(.11,CAGE_HEIGHT,.055),iron)
	_box(cargo,Vector3(0,.47,0),Vector3(CAGE_WIDTH,.18,.84),stripe)
	_box(cargo,Vector3(0,-.47,0),Vector3(CAGE_WIDTH,.18,.84),stripe)
	# The visual link attaches to the same native constraint, with a collision-
	# free rod so only the low scrap cage affects the travel corridor.
	_box(cargo,Vector3(0,ROPE_LENGTH*.5,0),Vector3(.13,ROPE_LENGTH,.13),iron)
	pin = PinJoint3D.new()
	pin.name = "CargoPin"
	pin.position.y = PIVOT_HEIGHT
	add_child(pin)
	pin.node_a = pin.get_path_to(anchor)
	pin.node_b = pin.get_path_to(cargo)
	pin.exclude_nodes_from_collision = true

func displacement() -> float:
	var rest := global_position + Vector3.UP*(PIVOT_HEIGHT-ROPE_LENGTH)
	var d := cargo.global_position-rest
	return Vector2(d.x,d.z).length()

extends Node3D
## Passive fictional service shutter. The native hinge carries the leaf;
## only contact opens it. Its bounded angular spring closes an unloaded leaf.
## No rider detection, transform writes, progression gate, or score.
const LEAF_LENGTH := 6.1
const MAX_SWING := 1.48
const SPRING_RATE := 10.0
const DAMPING := 5.0
const MAX_TORQUE := 16.0
var anchor: StaticBody3D
var leaf: RigidBody3D
var pivot: HingeJoint3D

func _mat(c: Color, glow := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color=c
	m.metallic=.62
	m.roughness=.8
	if glow>0:
		m.emission_enabled=true
		m.emission=c
		m.emission_energy_multiplier=glow
	return m

func _box(parent: Node3D, centre: Vector3, size: Vector3, material: Material) -> void:
	var mesh:=BoxMesh.new()
	mesh.size=size
	var node:=MeshInstance3D.new()
	node.mesh=mesh
	node.position=centre
	node.material_override=material
	parent.add_child(node)

func _ready() -> void:
	var iron:=_mat(Color("#414847"))
	var rust:=_mat(Color("#835d44"))
	var amber:=_mat(Color("#efbf66"),.42)
	anchor=StaticBody3D.new()
	anchor.name="ShutterPost"
	anchor.collision_layer=0
	anchor.collision_mask=0
	add_child(anchor)
	_box(anchor,Vector3(0,.42,0),Vector3(.46,2.6,.46),iron)
	_box(anchor,Vector3(0,0,0),Vector3(.78,.48,.78),rust)
	_box(anchor,Vector3(0,.87,0),Vector3(.6,.17,.6),amber)
	leaf=RigidBody3D.new()
	leaf.name="ServiceShutterLeaf"
	leaf.mass=5.0
	leaf.position=Vector3(0,0,LEAF_LENGTH*.5)
	leaf.gravity_scale=0.0
	leaf.angular_damp=.18
	leaf.can_sleep=false
	leaf.collision_layer=1
	leaf.collision_mask=2|4
	leaf.contact_monitor=true
	leaf.max_contacts_reported=12
	var material:=PhysicsMaterial.new()
	material.friction=.25
	leaf.physics_material_override=material
	add_child(leaf)
	var shape:=BoxShape3D.new()
	shape.size=Vector3(.23,1.30,LEAF_LENGTH)
	var col:=CollisionShape3D.new()
	col.shape=shape
	leaf.add_child(col)
	_box(leaf,Vector3.ZERO,shape.size,iron)
	for z in [-2.7,-1.8,-.9,0.,.9,1.8,2.7]:
		_box(leaf,Vector3(0,.37,z),Vector3(.36,.20,.53),amber)
		_box(leaf,Vector3(0,-.34,z),Vector3(.28,.19,.73),rust)
	_box(leaf,Vector3(0,0,LEAF_LENGTH*.5-.10),Vector3(.44,1.30,.20),rust)
	pivot=HingeJoint3D.new()
	pivot.name="ServiceShutterHinge"
	# Godot's local hinge Z becomes its world Y direction.
	pivot.rotation.x=-PI*.5
	add_child(pivot)
	pivot.node_a=pivot.get_path_to(anchor)
	pivot.node_b=pivot.get_path_to(leaf)
	pivot.exclude_nodes_from_collision=true
	pivot.set_flag(HingeJoint3D.FLAG_USE_LIMIT,true)
	pivot.set_param(HingeJoint3D.PARAM_LIMIT_LOWER,-MAX_SWING)
	pivot.set_param(HingeJoint3D.PARAM_LIMIT_UPPER,MAX_SWING)
	pivot.set_flag(HingeJoint3D.FLAG_ENABLE_MOTOR,false)

func swing() -> float:
	var direction:=leaf.global_basis.z
	return atan2(direction.x,direction.z)

func _physics_process(_delta: float) -> void:
	leaf.apply_torque(Vector3(0,clampf(-swing()*SPRING_RATE-leaf.angular_velocity.y*DAMPING,-MAX_TORQUE,MAX_TORQUE),0))
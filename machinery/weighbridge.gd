extends Node3D
## A real constrained dynamic weighbridge. Contact load tilts its native
## rigid deck; a bounded restoring actuator models the game's spring.
## There is no rider sensing, transform driving or scoring.
const LENGTH := 8.0
const WIDTH := 5.8
const HEIGHT := .36
const MAX_TILT := .17
const SPRING_RATE := 3600.0
const DAMPING := 620.0
const TORQUE_LIMIT := 1450.0
var deck: RigidBody3D
var axle: HingeJoint3D
var anchor: StaticBody3D
var spring_torque := 0.0

func _mat(color: Color, metal: float, glow := 0.0) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.metallic = metal
	mat.roughness = .82
	if glow > 0.0:
		mat.emission_enabled = true
		mat.emission = color
		mat.emission_energy_multiplier = glow
	return mat

func _box(parent: Node3D,pos: Vector3,size: Vector3,mat: Material) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var inst := MeshInstance3D.new()
	inst.mesh = mesh
	inst.material_override = mat
	inst.position = pos
	parent.add_child(inst)
	return inst

func _ready() -> void:
	var iron := _mat(Color("#434540"),.65)
	var rust := _mat(Color("#936344"),.62)
	var brass := _mat(Color("#e2bd7a"),.28,.35)
	var green := _mat(Color("#a7be9d"),.30,.43)
	anchor = StaticBody3D.new()
	anchor.name = "PivotAnchor"
	anchor.collision_layer = 0
	anchor.collision_mask = 0
	add_child(anchor)
	# Pedestals outside the travel lane, with a visible horizontal trunnion.
	for y_sign in [-1.0,1.0]:
		_box(anchor,Vector3(0,-.4,y_sign*3.15),Vector3(.62,1.3,.65),iron)
		_box(anchor,Vector3(0,0,y_sign*3.15),Vector3(1.1,.9,.55),rust)
	_box(anchor,Vector3(0,-.12,0),Vector3(.28,.28,6.6),rust)
	deck = RigidBody3D.new()
	deck.name = "WeighDeck"
	deck.mass = 65.0
	deck.angular_damp = .3
	deck.can_sleep = false
	deck.collision_layer = 1
	deck.collision_mask = 2|4
	deck.contact_monitor = true
	deck.max_contacts_reported = 24
	var grip := PhysicsMaterial.new()
	grip.friction = .85
	grip.rough = true
	deck.physics_material_override = grip
	add_child(deck)
	var shape := BoxShape3D.new()
	shape.size=Vector3(LENGTH,HEIGHT,WIDTH)
	var col := CollisionShape3D.new()
	col.shape=shape
	deck.add_child(col)
	_box(deck,Vector3.ZERO,shape.size,iron)
	for x in range(-7,8):
		_box(deck,Vector3(float(x)*.48,HEIGHT*.5+.015,0),Vector3(.065,.023,WIDTH-.46),rust)
	# Central pivot and warm test zones ride the same physical deck.
	_box(deck,Vector3(0,HEIGHT*.5+.02,0),Vector3(.22,.035,WIDTH-.25),green)
	for sign in [-1.0,1.0]:
		_box(deck,Vector3(sign*2.65,HEIGHT*.5+.02,0),Vector3(.28,.035,WIDTH-.3),brass)
		_box(deck,Vector3(0,HEIGHT*.5+.02,sign*(WIDTH*.5-.17)),Vector3(LENGTH-.25,.034,.16),brass)
	axle = HingeJoint3D.new()
	axle.name = "WeighAxle"
	add_child(axle)
	axle.node_a = axle.get_path_to(anchor)
	axle.node_b = axle.get_path_to(deck)
	axle.exclude_nodes_from_collision = true
	axle.set_flag(HingeJoint3D.FLAG_USE_LIMIT,true)
	axle.set_param(HingeJoint3D.PARAM_LIMIT_LOWER,-MAX_TILT)
	axle.set_param(HingeJoint3D.PARAM_LIMIT_UPPER,MAX_TILT)
	axle.set_flag(HingeJoint3D.FLAG_ENABLE_MOTOR,false)

func measured_tilt() -> float:
	var axis := deck.global_basis.x
	return atan2(axis.y,axis.x)

func _physics_process(_delta: float) -> void:
	# Restoring moment uses only actual deck orientation/angular velocity.
	spring_torque = clampf(-measured_tilt()*SPRING_RATE-deck.angular_velocity.z*DAMPING,-TORQUE_LIMIT,TORQUE_LIMIT)
	deck.apply_torque(Vector3(0,0,spring_torque))

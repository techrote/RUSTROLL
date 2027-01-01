extends Node3D
## A fictional manually displaced scrap shuttle on a passive guide.
## Dynamic collision and one free translation only; there is no powered
## movement, ride sensor, automatic reset, score or transform driver.
const SPAN := 4.8
const HALF_TRAVEL := 5.0
var cart: RigidBody3D

func _mat(color: Color, metallic: float, glow: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.metallic = metallic
	m.roughness = .8
	if glow > 0.0:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = glow
	return m

func _box(parent: Node3D, pos: Vector3, size: Vector3, mat: Material) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	var inst := MeshInstance3D.new()
	inst.mesh = mesh
	inst.material_override = mat
	inst.position = pos
	parent.add_child(inst)

func _shape(parent: CollisionObject3D, size: Vector3) -> void:
	var shape := BoxShape3D.new()
	shape.size = size
	var col := CollisionShape3D.new()
	col.shape = shape
	parent.add_child(col)

func _ready() -> void:
	var iron := _mat(Color("#444940"), .7)
	var rust := _mat(Color("#a56c41"), .52)
	var amber := _mat(Color("#e9b75a"), .32, .45)
	var green := _mat(Color("#a9bb96"), .25, .35)
	# The guide carries the shuttle above the floor. Rapier constrains its
	# vertical, longitudinal and angular coordinates; player contacts alone
	# produce transverse displacement, limited by collidable guide buffers.
	cart = RigidBody3D.new()
	cart.name = "ScrapShuttle"
	cart.position.y = .70
	cart.mass = 5.5
	cart.gravity_scale = 0.0
	cart.linear_damp = 1.7
	cart.axis_lock_linear_y = true
	cart.axis_lock_linear_z = true
	cart.axis_lock_angular_x = true
	cart.axis_lock_angular_y = true
	cart.axis_lock_angular_z = true
	cart.can_sleep = false
	cart.collision_layer = 1
	cart.collision_mask = 1 | 2 | 4
	cart.contact_monitor = true
	cart.max_contacts_reported = 12
	add_child(cart)
	_shape(cart, Vector3(SPAN,1.10,1.20))
	_box(cart, Vector3.ZERO, Vector3(SPAN,1.10,1.20), rust)
	_box(cart, Vector3(0,.58,0), Vector3(SPAN-.20,.10,1.28), iron)
	for x in [-1.48,0.0,1.48]:
		_box(cart,Vector3(x,.34,.63),Vector3(.29,.24,.07),amber)
		_box(cart,Vector3(x,.34,-.63),Vector3(.29,.24,.07),amber)
	for x in [-1.9,1.9]:
		_box(cart,Vector3(x,-.48,0),Vector3(.48,.17,1.38),iron)
	for side in [-1.0,1.0]:
		var stop := StaticBody3D.new()
		stop.name = "ShuttleGuideStop"
		stop.position = Vector3(side*(HALF_TRAVEL+SPAN*.5+.17),.70,0)
		stop.collision_layer = 1
		stop.collision_mask = 0
		add_child(stop)
		_shape(stop, Vector3(.34,1.12,1.62))
		_box(stop,Vector3.ZERO,Vector3(.34,1.12,1.62),iron)
		_box(stop,Vector3(0,.59,0),Vector3(.45,.09,1.68),amber)
	for z in [-.65,.65]:
		_box(self,Vector3(0,.075,z),Vector3(15.25,.14,.14),iron)
	for x in [-5.0,0.0,5.0]:
		_box(self,Vector3(x,.025,1.5),Vector3(.15,.04,1.3),green if absf(x)>0.1 else amber)

func displacement() -> float:
	return cart.position.x

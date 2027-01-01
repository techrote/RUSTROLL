extends Node3D
## Independent idle rollers pivot on actual native axes. A rolling robot
## transfers contact impulses into their spin; no motor or scripted motion.
const RADIUS := .45
const WIDTH := 5.8
const PITCH := .9
var rollers: Array[RigidBody3D] = []
var hinges: Array[HingeJoint3D] = []
var anchors: Array[StaticBody3D] = []

func _mat(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color=color
	m.metallic=.6
	m.roughness=.79
	return m

func _box(parent:Node3D,pos:Vector3,size:Vector3,mat:Material) -> void:
	var mesh:=BoxMesh.new()
	mesh.size=size
	var v:=MeshInstance3D.new()
	v.mesh=mesh
	v.position=pos
	v.material_override=mat
	parent.add_child(v)

func _ready() -> void:
	var iron:=_mat(Color("#414944"))
	var rust:=_mat(Color("#96633e"))
	var amber:=_mat(Color("#e3b04e"))
	for i in range(3):
		var centre:=Vector3(0,-RADIUS,(i-1)*PITCH)
		var anchor:=StaticBody3D.new()
		anchor.name="RollerBearing%d"%i
		anchor.position=centre
		anchor.collision_layer=0
		anchor.collision_mask=0
		add_child(anchor)
		anchors.append(anchor)
		for side in [-1.,1.]:
			_box(anchor,Vector3(side*3.04,-.22,0),Vector3(.32,.95,.67),iron)
		var roller:=RigidBody3D.new()
		roller.name="BridgeRoller%d"%i
		roller.position=centre
		roller.rotation.z=PI/2.
		roller.mass=18.
		roller.angular_damp=.65
		roller.linear_damp=.3
		roller.can_sleep=false
		roller.collision_layer=1
		roller.collision_mask=2|4
		roller.contact_monitor=true
		roller.max_contacts_reported=12
		var grip:=PhysicsMaterial.new()
		grip.friction=.88
		grip.rough=true
		roller.physics_material_override=grip
		add_child(roller)
		rollers.append(roller)
		var shape:=CylinderShape3D.new()
		shape.radius=RADIUS
		shape.height=WIDTH
		var collider:=CollisionShape3D.new()
		collider.shape=shape
		roller.add_child(collider)
		var mesh:=CylinderMesh.new()
		mesh.top_radius=RADIUS
		mesh.bottom_radius=RADIUS
		mesh.height=WIDTH
		mesh.radial_segments=48
		var visual:=MeshInstance3D.new()
		visual.mesh=mesh
		visual.material_override=rust
		roller.add_child(visual)
		# The stripe spins with the physical body and signals rotation.
		for a in [0.,PI/2.,PI,3.*PI/2.]:
			var stripe:=MeshInstance3D.new()
			var b:=BoxMesh.new()
			b.size=Vector3(.055,WIDTH-.25,.024)
			stripe.mesh=b
			stripe.position=Vector3(sin(a)*(RADIUS-.001),0,cos(a)*(RADIUS-.001))
			stripe.rotation.y=a
			stripe.material_override=amber
			roller.add_child(stripe)
		var axle:=HingeJoint3D.new()
		axle.name="RollerAxle%d"%i
		axle.position=centre
		axle.rotation.y=PI/2.
		add_child(axle)
		axle.node_a=axle.get_path_to(anchor)
		axle.node_b=axle.get_path_to(roller)
		axle.exclude_nodes_from_collision=true
		axle.set_flag(HingeJoint3D.FLAG_USE_LIMIT,false)
		axle.set_flag(HingeJoint3D.FLAG_ENABLE_MOTOR,false)
		hinges.append(axle)

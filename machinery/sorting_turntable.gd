extends StaticBody3D
## Virtual sorting table with native rotational contact velocity on a disk.
## Collision never changes pose; rotating tread is the visual witness of
## the same angular field, not a scripted rider transform.
const RADIUS := 5.8
const HEIGHT := .44
const RATE := .42
var progression: Node
var tread: Node3D
var indicator: StandardMaterial3D
var powered := false

func _mat(color: Color, metal: float, glow := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.metallic = metal
	m.roughness = .84
	if glow > 0:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = glow
	return m

func _box(parent: Node3D, pos: Vector3, size: Vector3, mat: Material) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var visual := MeshInstance3D.new()
	visual.mesh = mesh
	visual.position = pos
	visual.material_override = mat
	parent.add_child(visual)
	return visual

func _ready() -> void:
	collision_layer = 1
	collision_mask = 0
	var grip := PhysicsMaterial.new()
	grip.friction = .95
	grip.rough = true
	physics_material_override = grip
	var collision := CollisionShape3D.new()
	var cylinder := CylinderShape3D.new()
	cylinder.radius = RADIUS
	cylinder.height = HEIGHT
	collision.shape = cylinder
	add_child(collision)
	var disk := CylinderMesh.new()
	disk.top_radius = RADIUS
	disk.bottom_radius = RADIUS
	disk.height = HEIGHT
	disk.radial_segments = 64
	var visual := MeshInstance3D.new()
	visual.mesh = disk
	visual.material_override = _mat(Color("#605f51"),.65)
	add_child(visual)
	tread = Node3D.new()
	tread.name = "RotatingTread"
	add_child(tread)
	var copper := _mat(Color("#ad7850"),.66)
	var chalk := _mat(Color("#ddd0a2"),.2)
	for i in 12:
		var arm := Node3D.new()
		arm.rotation.y = TAU * float(i)/12.0
		tread.add_child(arm)
		_box(arm,Vector3(0,HEIGHT*.5+.015,3.3),Vector3(.16,.025,4.25),copper)
		_box(arm,Vector3(.40,HEIGHT*.5+.017,4.8),Vector3(.76,.028,.14),chalk).rotation.y = .62
		_box(arm,Vector3(-.40,HEIGHT*.5+.017,4.8),Vector3(.76,.028,.14),chalk).rotation.y = -.62
	# Fixed lamp at the centre: the hub remains visually readable but flat.
	indicator = _mat(Color("#bf843e"),.2,1.0)
	_box(self,Vector3(0,HEIGHT*.5+.02,0),Vector3(.76,.035,.76),indicator)

func bind_session(session: Node) -> void:
	progression = session

func _physics_process(delta: float) -> void:
	var active: bool = is_instance_valid(progression) and not progression.data.completed.is_empty()
	if active != powered:
		powered = active
		constant_angular_velocity = Vector3.UP * RATE if powered else Vector3.ZERO
		var color := Color("#9fbf8f") if powered else Color("#bf843e")
		indicator.albedo_color = color
		indicator.emission = color
	if powered:
		tread.rotate_y(RATE * delta)

func status_text() -> String:
	return "Sorting turntable powered — use the annular deck to transfer to the side service exit." if powered else "Sorting turntable parked until the first legitimate descent is banked."

extends Node3D
## Counterweight bypass: native moving gate and real approach/occupancy areas.
## Only the bound player's core requests opening; loose stock protects closure.
const TRAVEL := 3.7
const SPEED := 2.5
const SHUT_DELAY := 0.85
var player_core: RigidBody3D
var door: AnimatableBody3D
var approach: Area3D
var sweep: Area3D
var indicator: StandardMaterial3D
var hold_time: float = 0.0
var travel: float = 0.0
var opening_count: int = 0
var requested: bool = false

func _material(c: Color, metal: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.metallic = metal
	m.roughness = .82
	return m

func _block(parent: Node3D, centre: Vector3, size: Vector3, mat: StandardMaterial3D) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	var visual := MeshInstance3D.new()
	visual.mesh = mesh
	visual.material_override = mat
	visual.position = centre
	parent.add_child(visual)

func _area(id: String, size: Vector3, at: Vector3, mask: int) -> Area3D:
	var a := Area3D.new()
	a.name = id
	a.position = at
	a.collision_layer = 0
	a.collision_mask = mask
	a.monitorable = false
	var shape := BoxShape3D.new()
	shape.size = size
	var col := CollisionShape3D.new()
	col.shape = shape
	a.add_child(col)
	add_child(a)
	return a

func _ready() -> void:
	door = AnimatableBody3D.new()
	door.name = "InspectionGatePanel"
	door.sync_to_physics = true
	door.collision_layer = 1
	door.collision_mask = 0
	add_child(door)
	var steel := _material(Color("#56636a"),.67)
	var rust := _material(Color("#945538"),.5)
	var panel_size := Vector3(.30,3.05,6.5)
	var panel_centre := Vector3(0,1.525,0)
	_block(door,panel_centre,panel_size,steel)
	var shape := BoxShape3D.new()
	shape.size = panel_size
	var col := CollisionShape3D.new()
	col.shape = shape
	col.position = panel_centre
	door.add_child(col)
	for edge in [-1.0,1.0]:
		_block(door, Vector3(edge*.17,.7,0),Vector3(.055,.35,6.35),rust)
		_block(door, Vector3(edge*.17,2.5,0),Vector3(.055,.3,6.35),rust)
	for z in [-3.37,3.37]:
		_block(self,Vector3(0,3.5,z),Vector3(.75,7.0,.55),rust)
		_block(self,Vector3(0,3.5,z*.90),Vector3(.42,5.4,.18),steel)
	_block(self,Vector3(0,6.95,0),Vector3(.95,.45,7.15),rust)
	indicator = _material(Color("#e3b04e"),.1)
	indicator.emission_enabled = true
	indicator.emission_energy_multiplier = 1.1
	for x in [-.34,.34]:
		_block(self,Vector3(x,3.42,0),Vector3(.16,.25,1.5),indicator)
	# Both approaches request the same native barrier. Protect the sweep
	# against core, wheel and loose salvage contact while it is moving.
	approach = _area("PlayerApproach",Vector3(10.4,3.2,6.25),Vector3(0,1.6,0),2)
	sweep = _area("GateClearance",Vector3(5.2,7.4,7.2),Vector3(0,3.7,0),2|4|8)

func bind_player(core: RigidBody3D) -> void:
	player_core = core

func _physics_process(delta: float) -> void:
	var active: bool = is_instance_valid(player_core) and player_core.is_in_group("rustroll_player_core") and player_core.has_method("is_player_core") and player_core.is_player_core()
	requested = active and player_core in approach.get_overlapping_bodies()
	if requested:
		if travel < .001 and hold_time <= .0:
			opening_count += 1
		hold_time = SHUT_DELAY
	else:
		hold_time = maxf(0.0,hold_time-delta)
	var occupied := not sweep.get_overlapping_bodies().is_empty()
	# An occupied sweep protects a door that has already opened; it never
	# grants authorization while closed. During descent reverse instead of
	# lowering the collider onto a wheel or loose part.
	var opening := requested or hold_time > 0.0 or (travel > 0.0 and occupied)
	travel = move_toward(travel,TRAVEL if opening else 0.0,SPEED*delta)
	door.position.y = travel
	var color := Color("#9fb39a") if travel >= TRAVEL-.001 else (Color("#d8974a") if travel > .001 else Color("#a54838"))
	indicator.albedo_color = color
	indicator.emission = color

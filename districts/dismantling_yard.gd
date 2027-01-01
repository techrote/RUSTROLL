extends Node3D
## Editable procedural district. Deck coordinates represent TOP surfaces.
## No position driving, teleports, scoring, or simulated grind claims.
const Marker = preload("res://world/route_marker.gd")
const FreightLift = preload("res://machinery/freight_lift.gd")
const CraneBridge = preload("res://machinery/crane_bridge.gd")
const SortingTurntable = preload("res://machinery/sorting_turntable.gd")
const Weighbridge = preload("res://machinery/weighbridge.gd")
const InspectionGate = preload("res://machinery/inspection_gate.gd")
const ScrapShuttle = preload("res://machinery/scrap_shuttle.gd")
const BankedLink = preload("res://world/banked_link.gd")
const ServiceShutter = preload("res://machinery/service_shutter.gd")
signal marker_reached(marker_id: String, kind: String, snapshot: Dictionary)
const DISTRICT_ID := "dismantling_yard"
const START := Vector3(0, 0.95, 4)
var markers: Dictionary = {}
var surfaces: Dictionary = {}
var palette: Dictionary = {}
var freight_lift: AnimatableBody3D
var crane_bridge: AnimatableBody3D
var maintenance_belts: Dictionary = {}
var sorting_turntable: StaticBody3D
var weighbridge: Node3D
var inspection_gate: Node3D
var scrap_shuttle: Node3D
var reclaimer_drum: RigidBody3D
var banked_link: Node3D
var service_shutter: Node3D

func _ready() -> void:
	_make_palette()
	_build()

func bind_player(core: RigidBody3D) -> void:
	for marker in markers.values():
		marker.expected_player = core
	inspection_gate.bind_player(core)

func bind_shortcut(robot: Node3D, progression: Node) -> void:
	freight_lift.bind_session(robot, progression)
	crane_bridge.bind_session(robot, progression)
	sorting_turntable.bind_session(progression)

func _mat(color: Color, metal: float, glow: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.metallic = metal
	m.roughness = 0.83
	if glow > 0.0:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = glow
	return m

func _make_palette() -> void:
	palette = {
		"deck": _mat(Color("#676159"), 0.47),
		"grate": _mat(Color("#807d72"), 0.68),
		"chalk": _mat(Color("#c2bb9a"), 0.20),
		"iron": _mat(Color("#303633"), 0.65),
		"rust": _mat(Color("#86502e"), 0.48),
		"copper": _mat(Color("#536a5a"), 0.55),
		"rail": _mat(Color("#a79b72"), 0.70),
		"amber": _mat(Color("#e3b04e"), 0.10, 0.85),
		"green": _mat(Color("#9fb39a"), 0.10, 0.60),
	}

func _box(parent: Node3D, pos: Vector3, size: Vector3, material: String) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var visual := MeshInstance3D.new()
	visual.mesh = mesh
	visual.material_override = palette[material]
	visual.position = pos
	parent.add_child(visual)
	return visual

func _solid(id: String, pose: Transform3D, size: Vector3, material: String) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = id
	body.transform = pose
	body.collision_layer = 1
	body.collision_mask = 0
	add_child(body)
	_box(body, Vector3.ZERO, size, material)
	var shape := BoxShape3D.new()
	shape.size = size
	var col := CollisionShape3D.new()
	col.shape = shape
	body.add_child(col)
	return body

func _deck(id: String, a: Vector3, b: Vector3, width: float, material: String, edges := true) -> StaticBody3D:
	var z := (b - a).normalized()
	var x := Vector3.UP.cross(z).normalized()
	var y := z.cross(x).normalized()
	var basis := Basis(x, y, z)
	var length := a.distance_to(b)
	var body := _solid(id, Transform3D(basis, (a + b) * 0.5 - y * 0.22),
		Vector3(width, 0.44, length + 0.11), material)
	surfaces[id] = {"a": a, "b": b, "width": width, "body": body}
	if edges:
		for side in [-1.0, 1.0]:
			_box(body, Vector3(side * (width * 0.5 - 0.20), 0.224, 0), Vector3(0.24, 0.025, length), "chalk")
			_box(body, Vector3(side * (width * 0.5 - 0.13), -0.12, 0), Vector3(0.30, 0.36, length), "rust")
		for step in range(1, int(length)):
			var offset := -length * 0.5 + float(step)
			_box(body, Vector3(0, 0.223, offset), Vector3(width - 1.0, 0.012, 0.04), "iron")
	return body

func _marker(id: String, kind: String, pos: Vector3, size: Vector3) -> void:
	var area := Marker.new()
	area.name = id
	area.position = pos
	area.configure(id, kind, size)
	area.reached.connect(func(marker_id: String, marker_kind: String, snapshot: Dictionary):
		marker_reached.emit(marker_id, marker_kind, snapshot))
	add_child(area)
	markers[id] = area
	# Actual posts and lamps above each route boundary, not floating HUD geometry.
	for side in [-1.0, 1.0]:
		var post := pos + Vector3(side * (size.x * 0.5 + 0.15), 0.1, 0)
		_box(self, post, Vector3(0.22, 2.7, 0.25), "iron")
		_box(self, post + Vector3(0, 1.47, 0), Vector3(0.44, 0.27, 0.33), "amber" if kind == "summit" else "green")

func _tower(x: float, z: float, y: float, height: float, width: float) -> void:
	# Original braced steel structure, visual only outside playable route.
	for dx in [-1.0, 1.0]:
		for dz in [-1.0, 1.0]:
			_box(self, Vector3(x + dx * width * 0.5, y + height * 0.5, z + dz * 1.7), Vector3(0.35, height, 0.35), "iron")
	for i in range(1, int(height / 2.0) + 1):
		var level := y + minf(float(i) * 2.0, height)
		_box(self, Vector3(x, level, z - 1.7), Vector3(width + 0.35, 0.25, 0.30), "rust")
		_box(self, Vector3(x, level, z + 1.7), Vector3(width + 0.35, 0.25, 0.30), "rust")
		var brace := _box(self, Vector3(x, level - 1.0, z + 1.7), Vector3(sqrt(width * width + 4.0), 0.12, 0.18), "rust")
		brace.rotation.z = atan2(2.0, width) * (1 if i % 2 == 0 else -1)
	_box(self, Vector3(x, y + height + 0.25, z), Vector3(width + 1.0, 0.5, 4.4), "deck")

func _drum(pos: Vector3, radius: float, height: float) -> void:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = 20
	var body := StaticBody3D.new()
	body.position = pos
	body.collision_layer = 1
	body.collision_mask = 0
	add_child(body)
	var visual := MeshInstance3D.new()
	visual.mesh = mesh
	visual.material_override = palette.copper
	body.add_child(visual)
	var shape := CylinderShape3D.new()
	shape.radius = radius
	shape.height = height
	var col := CollisionShape3D.new()
	col.shape = shape
	body.add_child(col)
	for h in [-0.4, 0.4]:
		var band := CylinderMesh.new()
		band.top_radius = radius + 0.025
		band.bottom_radius = radius + 0.025
		band.height = 0.13
		band.radial_segments = 20
		var ring := MeshInstance3D.new()
		ring.mesh = band
		ring.material_override = palette.rust
		ring.position.y = height * h
		body.add_child(ring)

func _build() -> void:
	# Opening maintenance apron, three connected physical climb sections with rest pads.
	_deck("opening", Vector3(0, 0, 10), Vector3(0, 0, -4), 9, "deck")
	_deck("climb_a", Vector3(0, 0, -4), Vector3(0, 1.15, -17), 6, "grate")
	_deck("rest_a", Vector3(0, 1.15, -17), Vector3(0, 1.15, -21), 7, "deck")
	_deck("climb_b", Vector3(0, 1.15, -21), Vector3(0, 2.4, -35), 6, "grate")
	_deck("rest_b", Vector3(0, 2.4, -35), Vector3(0, 2.4, -40), 8, "deck")
	_deck("climb_c", Vector3(0, 2.4, -40), Vector3(0, 3.15, -49), 7, "grate")
	_deck("summit", Vector3(0, 3.15, -49), Vector3(0, 3.15, -60), 21, "deck")
	# The outer foundry bypass leaves the first landing, winds around the drums,
	# and rejoins the summit from the west. Flat turn pads overlap adjoining
	# deck ends; their top surfaces are collidable, not marker-driven movement.
	_deck("foundry_spur", Vector3(-2.5, 1.15, -19), Vector3(-12.3, 1.65, -28), 4.8, "rust")
	_deck("foundry_lower_turn", Vector3(-13.1, 1.65, -27.8), Vector3(-13.1, 1.65, -31.0), 6.9, "deck")
	_deck("foundry_grate", Vector3(-13.1, 1.65, -31.0), Vector3(-13.1, 3.15, -44.0), 6.5, "grate")
	_deck("foundry_upper_turn", Vector3(-13.1, 3.15, -43.9), Vector3(-13.1, 3.15, -49.8), 6.9, "deck")
	_deck("foundry_return", Vector3(-12.3, 3.15, -47), Vector3(-5.8, 3.15, -52), 4.8, "rust")
	# Outer low catch and reverse-grade access to the existing catch apron.
	_deck("foundry_catch", Vector3(-14.7, -1.9, -16), Vector3(-14.7, -1.9, -48), 5.4, "iron", false)
	_deck("foundry_catch_link", Vector3(-14.7, -1.9, -15), Vector3(-9.0, -1.9, -15), 5.0, "deck", false)
	_solid("foundry_catch_curb", Transform3D(Basis.IDENTITY, Vector3(-17.3,-1.45,-32)), Vector3(0.3,0.9,32), "rust")
	for z in [-23.0, -33.0, -38.0, -46.0]:
		_box(self, Vector3(-15.1, 0.0, z), Vector3(0.5, 4.0, 0.54), "iron")
		_box(self, Vector3(-15.1, 2.0, z), Vector3(0.6, 0.4, 2.8), "rust")
	_marker("yard_foundry_turn", "station", Vector3(-12.3, 2.4, -32.0), Vector3(4.5, 2.4, 2.0))
	# Dedicated east-side freight shuttle, outside old climb and chutes.
	# West-facing boarding mouths connect the opening and summit landings.
	_deck("freight_lower_dock", Vector3(3.0, 0, -5), Vector3(10.5, 0, -5), 6.0, "deck")
	_deck("freight_upper_dock", Vector3(2.0, 3.15, -49), Vector3(10.5, 3.15, -49), 8.0, "deck")
	freight_lift = FreightLift.new()
	freight_lift.name = "FreightShuttle"
	add_child(freight_lift)
	# Paired guide trusses below the moving deck. No collider in its travel lane.
	for z in range(-46, -7, 6):
		var h := 1.0 + (-float(z) - 5.0) / 44.0 * 3.15
		for x in [12.0, 17.0]:
			_box(self, Vector3(x, -2.0 + h * 0.5, z), Vector3(0.45,h,0.5), "iron")
			_box(self, Vector3(x, -2.0+h,z), Vector3(0.4,0.25,6.1), "rust")
	# Wide gentle scrap chute down the west line; a physical narrow rail alongside.
	_deck("west_chute_a", Vector3(-3.3, 3.15, -60), Vector3(-3.3, 1.65, -78), 8.0, "grate")
	_deck("west_transfer", Vector3(-3.3, 1.65, -78), Vector3(-3.3, 1.65, -82), 8.0, "deck")
	_deck("west_chute_b", Vector3(-3.3, 1.65, -82), Vector3(-3.3, 0, -101), 8.0, "deck")
	# East line is steeper, has an angled transition and a broad coasting shelf.
	_deck("east_chute_a", Vector3(6.1, 3.15, -60), Vector3(7.4, 1.32, -72), 9.0, "rust")
	_deck("east_transfer", Vector3(7.4, 1.32, -72), Vector3(7.4, 1.32, -83), 9.0, "grate")
	_deck("east_chute_b", Vector3(7.4, 1.32, -83), Vector3(6.1, 0, -101), 9.0, "rust")
	_deck("finish", Vector3(0, 0, -101), Vector3(0, 0, -115), 22, "deck")
	# The original east lane now has a readable, banked outer strip. It tapers
	# to its original level at summit and finish instead of adding a hard wall.
	var banks=preload("res://world/chute_banks.gd").new()
	banks.name="EastChuteBanks"
	banks.deck_material=palette.rust
	banks.stripe_material=palette.amber
	add_child(banks)
	# Sorting Gallery: a complete ground-level return from the finish, outside
	# the chute catch. Geometrically continuous ramps, wide flat turning pads,
	# and two freight tunnels make the progression loop possible without reset.
	_deck("gallery_finish_link", Vector3(-7, 0, -110), Vector3(-23, 0, -110), 9, "deck")
	_deck("gallery_south_turn", Vector3(-23, 0, -114), Vector3(-23, 0, -103), 10, "deck")
	_deck("gallery_south_ramp", Vector3(-23, 0, -103), Vector3(-23, 1.05, -88), 8, "rust")
	# A rolling cut-through beyond both existing exit markers, not a new
	# descent/credit gate. Its endpoint matches the actual south-rise height.
	# The broad old turn remains available for slower, deliberate departures.
	_deck("finish_diagonal", Vector3(-8,0,-105.5), Vector3(-23,.455,-96.5), 5.8, "grate")
	var finish_sign_group:=Node3D.new()
	finish_sign_group.name="FinishDiagonalWayfinding"
	add_child(finish_sign_group)
	var finish_stencil=preload("res://world/yard_wayfinding.gd")
	for entry in [["DiagonalEntry",.22,"GALLERY / CUT THROUGH"],["DiagonalMerge",.72,"BRAKE / TURN NORTH"]]:
		var sign=finish_stencil.new()
		sign.name=entry[0]
		finish_sign_group.add_child(sign)
		sign.configure(entry[0],"finish_diagonal",surfaces["finish_diagonal"],entry[1],0.,true,entry[2],Color("#b5e0b3"))
	_deck("gallery_sorting", Vector3(-23, 1.05, -88), Vector3(-23, 1.05, -66), 9, "grate")
	_deck("gallery_north_ramp", Vector3(-23, 1.05, -66), Vector3(-23, -0.65, -48), 8, "rust")
	_deck("gallery_low_tunnel", Vector3(-23, -0.65, -48), Vector3(-23, -0.65, -24), 9, "iron")
	_deck("gallery_home_ramp", Vector3(-23, -0.65, -24), Vector3(-23, 0, -10), 8, "grate")
	_deck("gallery_north_turn", Vector3(-23, 0, -10), Vector3(-23, 0, 7), 10, "deck")
	_deck("gallery_home_link", Vector3(-23, 0, 4), Vector3(-2, 0, 4), 9, "deck")
	# Low outer curbs contain a miss; interior machinery is physically solid
	# but the centre driving lane is kept clear.
	for z in [-96.0, -78.0, -57.0, -36.0, -16.0]:
		_solid("gallery_outer_curb", Transform3D(Basis.IDENTITY, Vector3(-27.5, 0.35, z)), Vector3(0.35, 2.0, 12), "iron")
	for z in [-83.0, -73.0, -43.0, -30.0]:
		var deck_y := 1.05 if z < -66 else -0.65
		for x in [-26.5, -19.5]:
			_solid("gallery_sorting_bin", Transform3D(Basis.IDENTITY, Vector3(x, deck_y+1.0, z)), Vector3(1.25, 2.0, 2.5), "copper")
			_box(self, Vector3(x,deck_y+2.05,z), Vector3(1.4,0.12,2.7), "rust")
		_box(self, Vector3(-23,deck_y+3.1,z), Vector3(8.0,0.5,0.6), "iron")
		_box(self, Vector3(-23,deck_y+2.82,z), Vector3(2.5,0.12,0.35), "amber")
		var gallery_light := OmniLight3D.new()
		gallery_light.light_color = Color("#e2a76c") if z < -66 else Color("#a4b8a7")
		gallery_light.light_energy = 1.0
		gallery_light.omni_range = 9
		gallery_light.position = Vector3(-23,deck_y+2.6,z)
		add_child(gallery_light)
	_marker("yard_gallery_sorting", "station", Vector3(-23, 2.05, -77), Vector3(4.5, 2.4, 2.0))
	_marker("yard_gallery_tunnel", "station", Vector3(-23, 0.35, -37), Vector3(4.5, 2.4, 2.0))
	var rail := _deck("west_rail", Vector3(-6.1, 3.6, -61), Vector3(-6.1, 2.17, -78), 0.75, "rail", false)
	rail.add_to_group("rustroll_grind_surface")
	rail.set_meta("surface_id", "yard_west_rail")
	_deck("rail_entry", Vector3(-6.1, 3.15, -57), Vector3(-6.1, 3.6, -61), 1.15, "rail", false)
	_deck("rail_exit", Vector3(-6.1, 2.17, -78), Vector3(-6.1, 1.65, -82), 1.15, "rail", false)
	# Real low catch apron to recover falls/loose parts. Physical return incline to start.
	_deck("catch_apron", Vector3(0, -1.9, -115), Vector3(0, -1.9, -13), 24, "iron", false)
	_deck("catch_return", Vector3(8.5, -1.9, -13), Vector3(8.5, 0, 8), 5.0, "deck")
	_deck("catch_connect", Vector3(8.5, 0, 8), Vector3(4.0, 0, 8), 4.0, "deck")
	# Low actual curbs on catch shelf, not an invisible barrier or deletion volume.
	_solid("catch_west_wall", Transform3D(Basis.IDENTITY, Vector3(-12, -1.45, -66.5)), Vector3(0.3, 0.9, 97), "rust")
	# Green recovery mouth at the low south end. Retain both old curb spans
	# exactly outside this one connected, physical escape lane.
	_solid("catch_east_wall", Transform3D(Basis.IDENTITY, Vector3(12, -1.45, -109.35)), Vector3(0.3, 0.9, 11.3), "rust")
	_solid("catch_east_wall_north", Transform3D(Basis.IDENTITY, Vector3(12, -1.45, -54.35)), Vector3(0.3, 0.9, 82.7), "rust")
	_deck("catch_east_escape", Vector3(11.8,-1.9,-100), Vector3(20.0,.35,-87.36), 4.0,"grate")
	_deck("catch_east_escape_merge", Vector3(20.0,.35,-87.36), Vector3(22.15,.35,-84.05), 4.0,"deck",false)
	_marker("yard_entry", "entry", Vector3(0, 1.0, -2), Vector3(6, 2.4, 1.5))
	_marker("yard_rest_a", "station", Vector3(0, 2.15, -19), Vector3(5.0, 2.4, 3))
	_marker("yard_summit", "summit", Vector3(0, 4.15, -53), Vector3(17, 2.4, 2.0))
	_marker("yard_west_entry", "route_entry", Vector3(-3.3, 4.02, -62), Vector3(7.7, 2.4, 2.0))
	_marker("yard_east_entry", "route_entry", Vector3(6.35, 3.85, -62), Vector3(8.7, 2.4, 2.0))
	_marker("yard_west_exit", "exit", Vector3(-3.3, 1.0, -103), Vector3(7.7, 2.4, 2.0))
	_marker("yard_east_exit", "exit", Vector3(6.1, 1.0, -103), Vector3(8.7, 2.4, 2.0))
	for z in [-12.0, -28.0, -44.0, -68.0, -90.0, -109.0]:
		_tower(-15.2, z, -2.1, 10.0 if z > -50 else 7.0, 3.7)
		_tower(15.5, z + 2.0, -2.1, 7.0 if z > -50 else 9.0, 4.1)
	for z in [-8.0, -30.0, -42.0]:
		_drum(Vector3(-8.7, 0.15, z), 1.5, 4.1)
		_drum(Vector3(8.5, 0.1, z - 4.0), 1.2, 4.0)
	for z in [-15, -31, -46, -65, -84, -110]:
		_box(self, Vector3(0, 9.0, z), Vector3(26, 0.45, 0.65), "iron")
		_box(self, Vector3(0, 8.7, z), Vector3(3.2, 0.15, 0.4), "amber")
		var light := OmniLight3D.new()
		light.light_color = Color("#ffd398")
		light.light_energy = 1.2
		light.omni_range = 12
		light.position = Vector3(0, 8.2, z)
		add_child(light)

	_build_crane_graveyard()
	_build_rustwash_drain()
	_build_spillrail()
	_build_maintenance_belts()
	_build_sorting_turntable()
	_build_weighbridge()
	_build_inspection_bypass()
	_build_countergrade_traverse()
	_build_scrap_transfer_court()
	_build_reclaimer_roller()
	_build_banked_link()
	_build_service_shutter_alley()
	_build_bellows_return()
	_build_swing_cargo_bay()
	_build_roller_bridge()
	_build_solvent_wash()
	_build_transfer_gap()
	_build_kiln_chicane()
	_build_route_wayfinding()

func _build_crane_graveyard() -> void:
	# Alternate east return: a suspended scrapyard of crane gantries and a
	# visibly incomplete bridge. Existing west gallery remains the free route.
	_deck("crane_finish_link", Vector3(7,0,-110), Vector3(25,0,-110), 9, "deck")
	_deck("crane_south_turn", Vector3(25,0,-114), Vector3(25,0,-102), 10, "deck")
	_deck("crane_lower_rise", Vector3(25,0,-102), Vector3(25,0.35,-89), 8, "rust")
	_deck("crane_control", Vector3(25,0.35,-89), Vector3(25,0.35,-83), 8, "deck")
	# 10m open gap: only the actual rotating 10.4m deck can close it.
	crane_bridge = CraneBridge.new()
	crane_bridge.name = "CraneSwingGantry"
	crane_bridge.transform = Transform3D(Basis(Vector3.UP,PI*0.5), CraneBridge.CENTRE)
	add_child(crane_bridge)
	_deck("crane_receive", Vector3(25,0.35,-73), Vector3(25,0.35,-67), 8, "deck")
	_deck("crane_rack_rise", Vector3(25,0.35,-67), Vector3(25,1.45,-52), 8, "grate")
	_deck("crane_rack", Vector3(25,1.45,-52), Vector3(25,1.45,-37), 8, "rust")
	_deck("crane_rack_fall", Vector3(25,1.45,-37), Vector3(25,0,-18), 8, "grate")
	_deck("crane_home_turn", Vector3(25,0,-18), Vector3(25,0,8), 10, "deck")
	_deck("crane_home_link", Vector3(25,0,4), Vector3(4.45,0,4), 8, "deck")
	# Catch deck and ramps below open gantry; actual recovery surface, not deletion.
	_deck("crane_gap_catch", Vector3(25,-1.75,-89), Vector3(25,-1.75,-67), 12, "iron",false)
	_deck("crane_gap_escape", Vector3(30,-1.75,-67), Vector3(30,1.45,-52), 3.5, "rust",false)
	_deck("crane_gap_escape_link", Vector3(30,1.45,-52), Vector3(28,1.45,-52), 3.5, "deck",false)
	# Solid rack/buffer silhouettes deliberately outside swing envelope and wheel lane.
	for z in [-105.0,-57.0,-45.0,-30.0,-12.0]:
		var y := 1.45 if z>=-52 and z<=-37 else (0.6 if z>=-37 and z<-18 else 0.0)
		for x in [21.4,28.6]:
			_solid("crane_rack_buffer", Transform3D(Basis.IDENTITY,Vector3(x,y+0.72,z)),Vector3(0.58,1.44,3.0),"rust")
			_box(self, Vector3(x,y+3.6,z), Vector3(0.44,7.2,0.55),"iron")
		_box(self, Vector3(25,y+6.8,z),Vector3(8.1,0.65,0.65),"iron")
		_box(self, Vector3(25,y+6.45,z),Vector3(2.3,0.19,0.42),"amber")
		var light := OmniLight3D.new()
		light.light_color = Color("#ded49c") if z<-45 else Color("#adc4a2")
		light.omni_range = 8.0
		light.light_energy = 1.0
		light.position = Vector3(25,y+6.1,z)
		add_child(light)
	# Lower support pivot and paired clearance flags at the approach.
	_box(self,Vector3(25,-1.00,-78),Vector3(1.05,1.7,1.05),"rust")
	for x in [21.8,28.2]:
		_solid("crane_stop_post", Transform3D(Basis.IDENTITY,Vector3(x,0.9,-87.5)),Vector3(0.26,1.1,0.54),"iron")
		_box(self,Vector3(x,1.65,-87.5),Vector3(0.42,0.24,0.4),"amber")
	_marker("yard_crane_control", "station", Vector3(25,1.35,-87.5),Vector3(4.5,2.4,2.0))
	_marker("yard_crane_rack", "station", Vector3(25,2.45,-45),Vector3(4.5,2.4,2.0))

func _build_rustwash_drain() -> void:
	# An optional physical loop from the east Crane Rack. The raised spillway
	# gives a distinct hop line while the grated chute stays navigable on wheels.
	# The branch is a practice route, not a forged third score ledger entry.
	_deck("rustwash_spur", Vector3(28.7,1.45,-49.5), Vector3(40,2.7,-49.5), 4.8, "rust")
	_deck("rustwash_perch_link", Vector3(40,2.7,-49.5), Vector3(51,2.7,-49.5), 6.2, "deck")
	_deck("rustwash_perch", Vector3(46,2.7,-53), Vector3(46,2.7,-43.5), 12.0, "deck")
	_deck("rustwash_grate_chute", Vector3(43.5,2.7,-43.5), Vector3(43.5,1.6,-30), 6.1, "grate")
	# A 0.4m raised sill is optional, not an invisible rail lock or script.
	_deck("rustwash_hop_sill", Vector3(49,3.1,-43.5), Vector3(49,3.1,-38), 4.0, "rust")
	_deck("rustwash_high_chute", Vector3(49,3.1,-38), Vector3(49,1.6,-30), 4.0, "rust")
	_deck("rustwash_transfer", Vector3(46,1.6,-30), Vector3(46,1.6,-24), 12.0, "deck")
	_deck("rustwash_lower_chute", Vector3(46,1.6,-24), Vector3(46,0,-8), 14.0, "grate")
	_deck("rustwash_turn", Vector3(46,0,-8), Vector3(46,0,8), 14.0, "deck")
	_deck("rustwash_home_link", Vector3(46,0,4), Vector3(28.7,0,4), 8.0, "deck")
	# A real low catch shelf alongside the two upper chutes; not a scored exit.
	_deck("rustwash_catch", Vector3(46,-1.7,-44), Vector3(46,-1.7,-20), 15.0, "iron",false)
	_deck("rustwash_catch_escape", Vector3(52,-1.7,-20), Vector3(52,0,-6), 4.0, "deck",false)
	_deck("rustwash_catch_link", Vector3(52,0,-6), Vector3(49,0,-6), 4.0, "deck",false)
	for z in [-40.0,-33.0,-22.0,-11.0]:
		var y := 1.6 if z < -24.0 else 0.6
		# Solid channel edge on the west of the grate; east catch remains open.
		_solid("rustwash_guide",Transform3D(Basis.IDENTITY,Vector3(40.85 if z < -24 else 39.2,y+0.52,z)),Vector3(0.35,1.0,3.0),"rust")
		_box(self,Vector3(39.5,y+1.8,z),Vector3(1.6,6.2,0.6),"iron")
		_box(self,Vector3(52.7,y+1.8,z),Vector3(1.1,6.2,0.6),"iron")
		_box(self,Vector3(46,y+5.0,z),Vector3(13.4,0.55,0.65),"iron")
		_box(self,Vector3(43.5,y+4.64,z),Vector3(2.8,0.18,0.42),"green")
		_box(self,Vector3(49,y+4.64,z),Vector3(1.5,0.18,0.42),"amber")
		var lamp := OmniLight3D.new()
		lamp.light_color = Color("#a0bda6") if z < -25.0 else Color("#d7ae82")
		lamp.light_energy = 1.25
		lamp.omni_range = 10.0
		lamp.position = Vector3(46,y+4.5,z)
		add_child(lamp)
	# Contrasting stripes on actual surfaces: amber for raised skill line,
	# green for lower through-flow. Tank/drum forms sit outside the road.
	for x in [43.5,49.0]:
		for z in [-47.0,-45.0]:
			_box(self,Vector3(x,2.724,z),Vector3(2.5,0.03,0.18),"green" if x<45.0 else "amber")
	_drum(Vector3(54.6,0,-30),1.6,6.0)
	_drum(Vector3(54.6,0,-38),1.6,5.3)
	_marker("yard_rustwash_perch","station",Vector3(46,3.7,-49.5),Vector3(11,2.3,2.0))
	_marker("yard_rustwash_transfer","station",Vector3(46,2.6,-27),Vector3(11,2.5,2.0))
	_marker("yard_rustwash_turn","station",Vector3(46,1.0,-2),Vector3(10,2.4,2.0))

# The maintenance apron has a separate unscored conveyor workshop beyond the
# spawn's rear edge. StaticBody3D surface velocity is applied by the physics
# contact solver: the deck never changes pose, and there is no player script
# applying velocity, attraction or a hidden movement override.
func _build_maintenance_belts() -> void:
	_deck("belt_approach", Vector3(0,0,10), Vector3(0,0,12), 9.0, "deck")
	_deck("belt_turnaround", Vector3(0,0,25), Vector3(0,0,30), 9.0, "deck")
	for side in [-1.0, 1.0]:
		var lane := "belt_inbound" if side < 0.0 else "belt_outbound"
		var lane_x: float = side * 2.2
		var belt := _deck(lane, Vector3(lane_x,0,12), Vector3(lane_x,0,25), 4.25, "iron", false)
		var grip := PhysicsMaterial.new()
		grip.friction = 0.95
		grip.rough = true
		belt.physics_material_override = grip
		belt.constant_linear_velocity = Vector3(0,0,side*2.4)
		maintenance_belts[lane] = belt
		# Ribbed metal conveyor visual, shallow tread strips on the real deck.
		# Fixed arrows give direction without falsely animating a moving collider.
		for i in range(0, 23):
			var offset := -6.05 + i*0.55
			_box(belt, Vector3(0,0.226,offset), Vector3(3.78,0.018,0.11), "grate")
		for offset in [-4.5,0.0,4.5]:
			for arm in [-1.0,1.0]:
				var chevron := _box(belt, Vector3(arm*0.51,0.243,offset-side*0.34),
					Vector3(1.18,0.027,0.21), "green" if side < 0.0 else "amber")
				chevron.rotation.y = side*arm*0.57
		for edge in [-1.0,1.0]:
			_box(belt, Vector3(edge*2.01,0.222,0), Vector3(0.16,0.03,12.9), "rust")
		# Two low physical outer gear housings leave the useful width of the
		# actual deck free. The inner seam deliberately has no barrier.
		var machine_x: float = side * 4.7
		for z in [14.0,23.0]:
			_solid("belt_motor_housing", Transform3D(Basis.IDENTITY,Vector3(machine_x,0.52,z)),
				Vector3(0.62,1.04,1.55),"copper")
			_box(self, Vector3(machine_x,1.08,z),Vector3(0.62,0.14,1.4),"green" if side<0.0 else "amber")
	for z in [12.0,25.0]:
		for x in [-5.1,5.1]:
			_box(self,Vector3(x,2.2,z),Vector3(0.43,4.4,0.55),"rust")
		_box(self,Vector3(0,4.4,z),Vector3(10.6,0.46,0.58),"iron")
		_box(self,Vector3(0,4.11,z),Vector3(3.6,0.14,0.37),"amber")
		var lamp := OmniLight3D.new()
		lamp.light_color = Color("#edbd82")
		lamp.light_energy = 1.1
		lamp.omni_range = 8.0
		lamp.position = Vector3(0,4.0,z)
		add_child(lamp)


# The rear maintenance platform now leads to a powered circular sorting
# table and a side service road. All travel is via actual connected ground.
# First bank powers the rotational contact field; the parked disk still
# supports manually driven travel, so no new progression gate can softlock.
func _build_sorting_turntable() -> void:
	_deck("turntable_approach",Vector3(0,0,30),Vector3(0,0,32),6.0,"grate")
	sorting_turntable = SortingTurntable.new()
	sorting_turntable.name = "SortingTurntable"
	sorting_turntable.position = Vector3(0,-.22,36.7)
	add_child(sorting_turntable)
	_deck("turntable_side_exit",Vector3(4.5,.05,36.7),Vector3(12,.05,36.7),8.0,"deck")
	_deck("turntable_service_pad",Vector3(12,.05,40),Vector3(12,.05,32),7.0,"grate")
	_deck("turntable_return",Vector3(12,.05,32),Vector3(12,0,27),6.0,"rust")
	_deck("turntable_return_link",Vector3(12,0,27),Vector3(3.8,0,27),5.4,"deck")
	# Retain the physical edge buffers but open the return portal.
	for z in [32.9,40.5]:
		_solid("turntable_buffer",Transform3D(Basis.IDENTITY,Vector3(14.9,.57,z)),Vector3(.38,1.14,2.1),"rust")
		_box(self,Vector3(14.9,1.22,z),Vector3(.48,.17,1.9),"amber")
	_drum(Vector3(-6.8,0,36.7),.85,2.7)
	_drum(Vector3(12,0,41.7),1.05,2.8)
	for x in [-6.7,6.7]:
		_box(self,Vector3(x,2.75,36.7),Vector3(.46,5.5,.62),"iron")
	_box(self,Vector3(0,5.2,36.7),Vector3(13.8,.55,.65),"rust")
	_box(self,Vector3(0,4.83,36.7),Vector3(4.1,.19,.42),"amber")
	var lamp := OmniLight3D.new()
	lamp.light_color = Color("#dfb97f")
	lamp.light_energy = 1.3
	lamp.omni_range = 12
	lamp.position = Vector3(0,4.7,36.7)
	add_child(lamp)


# A separate unscored machine spur from the service-return road. The deck
# physically yields under the wheel; its native axle and limited spring
# keep the slope bounded. A catch road beneath is optional recovery.
func _build_weighbridge() -> void:
	_deck("weigh_approach",Vector3(12,0,27),Vector3(18.18,.75,27),6.0,"grate")
	weighbridge = Weighbridge.new()
	weighbridge.name = "Weighbridge"
	weighbridge.position = Vector3(22,.57,27)
	add_child(weighbridge)
	# Lower receiver meets the loaded (downward) east end; the return
	# road carries riders back rather than forcing a wrong-way high step.
	_deck("weigh_exit",Vector3(25.5,.30,27),Vector3(32,0,27),6.0,"rust")
	for x in [14.2,15.5,16.8]:
		_box(self,Vector3(x,(x-12)/6.18*.75+.025,27),Vector3(.18,.035,2.2),"green")
	# Broad turn terraces allow rolling turns instead of precarious in-place pivots.
	_deck("weigh_far_pad",Vector3(32,0,23),Vector3(32,0,31),12.0,"deck")
	# A separate ground-level catch return, outside the moving deck centre.
	_deck("weigh_catch",Vector3(18,-1.15,27),Vector3(26,-1.15,27),8.0,"iron",false)
	_deck("weigh_escape",Vector3(26,-1.15,30.7),Vector3(32,0,30.7),4.0,"deck",false)
	_deck("weigh_service_return",Vector3(32,0,31),Vector3(32,0,40.4),12.0,"grate")
	_deck("weigh_return_clear",Vector3(32,0,36.7),Vector3(15.5,.05,36.7),5.8,"deck")
	for x in [17.4,26.6]:
		for z in [23.45,30.55]:
			_box(self,Vector3(x,2.45,z),Vector3(.46,4.9,.55),"iron")
		_box(self,Vector3(x,4.85,27),Vector3(.58,.5,7.6),"rust")
		_box(self,Vector3(x,4.46,27),Vector3(.35,.16,3.4),"amber")
		var lamp := OmniLight3D.new()
		lamp.light_color = Color("#d7b27d")
		lamp.light_energy = 1.1
		lamp.omni_range = 8.0
		lamp.position=Vector3(x,4.25,27)
		add_child(lamp)

# A high east-side spillrail offers a deliberate grind departure into a
# lower receiver, or a continuous narrow rail to the common return.
# No new score gates; the lower road and catch remain physically walkable.
func _build_spillrail() -> void:
	_deck("spillrail_perch_link",Vector3(51,2.7,-49.5),Vector3(59,2.7,-49.5),6.2,"deck")
	_deck("spillrail_launch",Vector3(59,2.7,-53),Vector3(59,2.7,-43),6.4,"grate")
	var lead := _deck("spillrail_feed",Vector3(59,2.7,-43),Vector3(59,2.522727,-37),2.25,"rail",false)
	lead.add_to_group("rustroll_grind_surface")
	lead.set_meta("surface_id","yard_spillrail_main")
	var rail := _deck("spillrail_main",Vector3(59,2.522727,-37),Vector3(59,2.05,-21),1.20,"rail",false)
	rail.add_to_group("rustroll_grind_surface")
	rail.set_meta("surface_id","yard_spillrail_main")
	_deck("spillrail_runout",Vector3(59,2.05,-21),Vector3(59,.85,-10),3.5,"rust")
	# Receiver is intentionally below the rail, not a flush invisible ramp.
	# At x60.1 its inner lip is outside the narrow contact edge.
	_deck("spillrail_receiver",Vector3(63.3,1.15,-42),Vector3(63.3,1.15,-21),6.4,"grate")
	_deck("spillrail_receiver_fall",Vector3(63.3,1.15,-21),Vector3(63.3,.85,-10),6.4,"rust")
	_deck("spillrail_merge",Vector3(61,.85,-10),Vector3(61,.85,-5),10.0,"deck")
	_deck("spillrail_return",Vector3(61,.85,-5),Vector3(61,0,4),9.0,"grate")
	# Wide grade-level turning terrace: an ordinary rolling bend rejoins the old
	# turn without expecting a stopped wheel to pivot on a single contact.
	_deck("spillrail_home",Vector3(67,0,6),Vector3(50,0,6),15.0,"deck")
	# Low rear curb and material-striped recovery pad: the floor is native
	# solid throughout, with its old westward portal left fully open.
	_solid("spillrail_terrace_curb",Transform3D(Basis.IDENTITY,Vector3(60,.26,13.20)),Vector3(13.0,.52,.38),"rust")
	for x in [52.2,54.2,56.2,58.2,60.2,62.2,64.2,66.2]:
		_box(self,Vector3(x,.025,12.25),Vector3(.85,.035,.32),"amber")
	for x in [58.8,61.0,63.2]:
		_box(self,Vector3(x,.026,7.0),Vector3(.14,.03,2.3),"green")
	# An unscored physical low catch below a botched departure.
	_deck("spillrail_catch",Vector3(59,-.35,-43),Vector3(59,-.35,-10),11.4,"iron",false)
	_deck("spillrail_escape",Vector3(56.1,-.35,-10),Vector3(56.1,.85,-5),3.8,"rust",false)
	# Rail trunnions and channel walls make the departure window readable.
	# Keep the rail-to-receiver gap clear of decorative or physical blockers.
	for z in [-40.0,-34.0,-28.0,-22.0]:
		var y: float = 2.7-(z+43.0)*.65/22.0
		_box(self,Vector3(59,(y-.44-.35)*.5-.35,z),Vector3(.64,y-.44+.35,.85),"iron")
		_box(self,Vector3(59,y-.51,z),Vector3(1.15,.17,.73),"rust")
		_box(self,Vector3(60.38,1.18,z),Vector3(.33,.045,.76),"green")
		_box(self,Vector3(66.36,1.18,z),Vector3(.28,.05,.9),"amber")
		_solid("spillrail_outer_buffer",Transform3D(Basis.IDENTITY,Vector3(66.75,1.65,z)),Vector3(.35,1.0,3.1),"rust")
		_box(self,Vector3(56.1,2.6,z),Vector3(.55,5.9,.63),"iron")
		_box(self,Vector3(67.1,2.6,z),Vector3(.55,5.9,.63),"iron")
		_box(self,Vector3(61.6,5.38,z),Vector3(11.6,.64,.65),"rust")
		_box(self,Vector3(63.3,5.0,z),Vector3(2.9,.15,.42),"green")
		var lamp := OmniLight3D.new()
		lamp.light_color=Color("#d2dcad")
		lamp.light_energy=1.05
		lamp.omni_range=9.0
		lamp.position=Vector3(63.3,4.8,z)
		add_child(lamp)
	# Entry amber and receiver green are actual authored choices, not a
	# HUD-only route; the east receiver continues down into the old turn.
	for z in [-46.5,-44.5]:
		_box(self,Vector3(59,2.724,z),Vector3(2.0,.03,.17),"amber")

# A through-road linking the weighbridge receiver to Rustwash's ground-level
# home platform. The old service return stays open. The inspection gate
# blocks a closed passage with a native collider, and opens for either
# direction with a visible clearance lamp.
func _build_inspection_bypass() -> void:
	_deck("inspection_road",Vector3(32,0,27),Vector3(46,0,27),7.1,"grate")
	_deck("inspection_corner",Vector3(46,0,31),Vector3(46,0,23),10.0,"deck")
	_deck("inspection_north",Vector3(46,0,23),Vector3(46,0,8),7.5,"rust")
	inspection_gate = InspectionGate.new()
	inspection_gate.name = "InspectionGate"
	inspection_gate.position = Vector3(39.8,0,27)
	add_child(inspection_gate)
	for x in [34.0,36.0,43.6]:
		_box(self,Vector3(x,.025,27),Vector3(.18,.03,4.8),"amber")
	for z in [20.0,16.0,12.0,9.4]:
		_box(self,Vector3(46,.026,z),Vector3(3.3,.03,.15),"green")
	for z in [21.0,13.0]:
		for x in [41.75,50.25]:
			_box(self,Vector3(x,2.3,z),Vector3(.45,4.6,.66),"iron")
			_solid("inspection_edge",Transform3D(Basis.IDENTITY,Vector3(x,.38,z)),Vector3(.38,.76,3.1),"rust")
		_box(self,Vector3(46,4.6,z),Vector3(8.9,.5,.63),"rust")
		_box(self,Vector3(46,4.26,z),Vector3(2.85,.16,.36),"green")
		var lamp := OmniLight3D.new()
		lamp.light_color=Color("#c3dba0")
		lamp.light_energy=1.0
		lamp.omni_range=8.5
		lamp.position=Vector3(46,4.1,z)
		add_child(lamp)
	_drum(Vector3(52,0,19),1.1,3.5)
	_drum(Vector3(52,0,14),1.0,2.7)

# Upper service traverse: an optional raised climb and gravity return around
# the spillrail terrace curb. Both connections are native terrain, no scores.
func _build_countergrade_traverse() -> void:
	_deck("countergrade_approach",Vector3(48,0,27),Vector3(64,1.8,27),6.2,"rust")
	_deck("countergrade_crest",Vector3(64,1.8,27),Vector3(72,1.8,27),9.4,"deck")
	_deck("countergrade_descent",Vector3(70,1.8,24),Vector3(70,0,9),6.4,"grate")
	_deck("countergrade_landing",Vector3(70,0,10),Vector3(70,0,2.5),10.0,"deck")
	_deck("countergrade_home_link",Vector3(70,0,7),Vector3(63.5,0,7),8.8,"rust")
	# Striped native grade and crest make both changes of plane readable.
	for x in [52.0,56.0,60.0]:
		_box(self,Vector3(x,(x-48)*1.8/16.0+.035,27),Vector3(.20,.025,3.4),"amber")
	for z in [21.0,17.0,13.5]:
		var h: float = (z-9.0)*1.8/15.0
		_box(self,Vector3(70,h+.036,z),Vector3(3.8,.025,.17),"green")
		# Full-height framing is placed outside the usable deck envelope.
		for x in [66.45,73.55]:
			_box(self,Vector3(x,h+1.0,z),Vector3(.40,5.0,.48),"iron")
			_box(self,Vector3(x,h-.64,z),Vector3(.65,1.6,.70),"rust")
		_box(self,Vector3(70,h+3.55,z),Vector3(7.5,.45,.60),"rust")
		var lamp := OmniLight3D.new()
		lamp.light_color=Color("#c3dba0")
		lamp.light_energy=1.15
		lamp.omni_range=8.0
		lamp.position=Vector3(70,h+3.25,z)
		add_child(lamp)
	# Physical outside curbs, absent across the two turning mouths.
	_solid("countergrade_crest_guard",Transform3D(Basis.IDENTITY,Vector3(68,2.06,31.35)),Vector3(7.8,.52,.34),"rust")
	_solid("countergrade_landing_guard",Transform3D(Basis.IDENTITY,Vector3(74.85,.25,7)),Vector3(.32,.5,3.6),"rust")
	_drum(Vector3(75,0,19),1.05,3.4)

# Scrap transfer court: a manual transverse shuttle obstructs the central
# line until displaced by actual contact. The broad side docks remain
# traversable and a separate ground-level west road reconnects to the
# existing weighbridge service road; no route or progression gates change.
func _build_scrap_transfer_court() -> void:
	_deck("scrap_court_entry",Vector3(46,0,30.9),Vector3(46,0,39),8.4,"rust")
	_deck("scrap_court",Vector3(46,0,39),Vector3(46,0,53),20.0,"deck")
	_deck("scrap_court_exit",Vector3(46,0,53),Vector3(46,0,62),8.0,"grate")
	_deck("scrap_upper_turn",Vector3(46,0,59),Vector3(46,0,67),13.0,"deck")
	_deck("scrap_return_link",Vector3(46,0,63),Vector3(32,0,63),8.0,"rust")
	_deck("scrap_return_turn",Vector3(32,0,67),Vector3(32,0,58),11.0,"deck")
	_deck("scrap_return",Vector3(32,0,58),Vector3(32,0,40.3),7.0,"grate")
	scrap_shuttle = ScrapShuttle.new()
	scrap_shuttle.name = "ManualScrapShuttle"
	scrap_shuttle.position = Vector3(46,0,48.5)
	add_child(scrap_shuttle)
	# Mark the transverse movement bay and the through line on the actual
	# deck. Only the metal edge guards are collidable, outside the openings.
	for z in [41.0,44.0,54.5,58.0]:
		_box(self,Vector3(46,.025,z),Vector3(3.0,.032,.15),"green")
	for x in [40.0,42.5,49.5,52.0]:
		_box(self,Vector3(x,.025,46.3),Vector3(.18,.03,2.5),"amber")
	for x in [36.25,55.75]:
		_solid("scrap_court_buffer",Transform3D(Basis.IDENTITY,Vector3(x,.30,45.0)),Vector3(.28,.6,11.0),"rust")
	for z in [41.0,52.0]:
		for x in [35.5,56.5]:
			_box(self,Vector3(x,2.85,z),Vector3(.56,5.7,.58),"iron")
		_box(self,Vector3(46,5.65,z),Vector3(21.5,.65,.70),"rust")
		_box(self,Vector3(46,5.25,z),Vector3(4.5,.16,.41),"amber" if z<50 else "green")
		var lamp := OmniLight3D.new()
		lamp.light_color=Color("#d8b48d") if z<50 else Color("#c2d9ad")
		lamp.light_energy=1.2
		lamp.omni_range=13.0
		lamp.position=Vector3(46,5.0,z)
		add_child(lamp)
	_drum(Vector3(58,0,42),1.2,4.0)
	_drum(Vector3(58,0,51),1.0,3.2)
	_marker("yard_scrap_court", "station", Vector3(46,1.0,42.0), Vector3(8,2.4,2.0))

# Reclaimer roller drop: actual loose cylindrical stock enters gravity chute.
# Unlike the guided transfer shuttle, the drum turns and travels freely.
func _build_reclaimer_roller() -> void:
	_deck("reclaimer_feed",Vector3(48,0,63),Vector3(63,0,63),8.0,"grate")
	_deck("reclaimer_fall",Vector3(63,0,63),Vector3(75,-1.5,63),8.0,"rust")
	_deck("reclaimer_bottom",Vector3(75,-1.5,63),Vector3(81,-1.5,63),8.0,"deck")
	_deck("reclaimer_return_turn",Vector3(79,-1.5,63),Vector3(79,-1.5,54),10.0,"deck")
	_deck("reclaimer_return",Vector3(74,-1.5,56),Vector3(59,0,56),9.0,"grate")
	_deck("reclaimer_join",Vector3(59,0,56),Vector3(48,0,56),9.0,"rust")
	reclaimer_drum = RigidBody3D.new()
	reclaimer_drum.name = "ReclaimerDrum"
	reclaimer_drum.mass = 2.0
	reclaimer_drum.position = Vector3(59,0.57,63)
	reclaimer_drum.rotation.x = PI/2.0
	reclaimer_drum.collision_layer = 1
	reclaimer_drum.collision_mask = 1 | 2 | 4
	reclaimer_drum.contact_monitor = true
	reclaimer_drum.max_contacts_reported = 12
	reclaimer_drum.linear_damp = .12
	reclaimer_drum.angular_damp = .15
	var pm := PhysicsMaterial.new()
	pm.friction = .85
	pm.bounce = .02
	reclaimer_drum.physics_material_override = pm
	add_child(reclaimer_drum)
	var shape := CylinderShape3D.new()
	shape.radius = .56
	shape.height = 1.65
	var col := CollisionShape3D.new()
	col.shape = shape
	reclaimer_drum.add_child(col)
	var mesh := CylinderMesh.new()
	mesh.top_radius = .56
	mesh.bottom_radius = .56
	mesh.height = 1.65
	var visual := MeshInstance3D.new()
	visual.mesh = mesh
	visual.material_override = palette.rust
	reclaimer_drum.add_child(visual)
	for y in [-.69,.69]:
		var ring := CylinderMesh.new()
		ring.top_radius=.56
		ring.bottom_radius=.56
		ring.height=.18
		var vi := MeshInstance3D.new()
		vi.mesh=ring
		vi.position.y=y
		vi.material_override=palette.iron
		reclaimer_drum.add_child(vi)
	_box(reclaimer_drum,Vector3(0,0,.55),Vector3(.40,1.48,.025),"amber")
	# Low containment bumper at the bottom; adjacent return mouth is open.
	_solid("reclaimer_end_stop",Transform3D(Basis.IDENTITY,Vector3(81,-1.1,63)),Vector3(.4,.8,7.7),"iron")
	for x in [64.,68.,72.,76.]:
		var h: float=-minf((x-63.)/12.,1.)*1.5
		_box(self,Vector3(x,h+.032,63),Vector3(.17,.03,3.4),"amber")
		for z in [58.9,67.1]:
			_box(self,Vector3(x,h+2.,z),Vector3(.42,4.,.52),"rust")
		_box(self,Vector3(x,h+4.,63),Vector3(.5,.46,8.7),"iron")
		var lamp:=OmniLight3D.new()
		lamp.position=Vector3(x,h+3.65,63)
		lamp.light_color=Color("#d7bb85")
		lamp.light_energy=1.
		lamp.omni_range=8.
		add_child(lamp)


# A continuous cambered collector descent connects the Countergrade crest
# to the Reclaimer catch without another scripted shuttle or score gate.
func _build_banked_link() -> void:
	banked_link = BankedLink.new()
	banked_link.name = "BankedCollectorLink"
	banked_link.surface_material = palette.grate
	banked_link.edge_material = palette.amber
	banked_link.under_material = palette.rust
	add_child(banked_link)


# A new west service alley avoids the conveyor table's main approach.
# A suspended, manually pushed leaf is an actual native passive barrier.
# The broad return bends onto the old sorting table from the north.
func _build_service_shutter_alley() -> void:
	_deck("shutter_approach",Vector3(-3.8,0,27),Vector3(-12,0,27),7.2,"rust")
	_deck("shutter_through",Vector3(-12,0,27),Vector3(-18,0,27),7.2,"deck")
	_deck("shutter_outer_turn",Vector3(-18,0,23.5),Vector3(-18,0,33.2),13.8,"deck")
	_deck("shutter_outer_lane",Vector3(-18,0,33),Vector3(-18,.05,41.8),12.8,"grate")
	_deck("shutter_north_turn",Vector3(-18,.05,37.8),Vector3(-18,.05,45.0),13.8,"deck")
	_deck("shutter_north_link",Vector3(-18,.05,41.8),Vector3(-3.5,.05,40.2),6.0,"rust")
	service_shutter=ServiceShutter.new()
	service_shutter.name="PassiveServiceShutter"
	service_shutter.position=Vector3(-12,.82,23.65)
	add_child(service_shutter)
	# Paint the leaf's moving envelope and introduce a visual overhead door
	# frame; fixed posts are beyond the usable lane.
	for x in [-10.5,-13.5,-16.4]:
		_box(self,Vector3(x,.024,27),Vector3(.16,.032,3.5),"amber")
	for z in [22.9,31.1]:
		_solid("shutter_guide_post",Transform3D(Basis.IDENTITY,Vector3(-12,1.1,z)),Vector3(.48,2.2,.48),"iron")
		_box(self,Vector3(-12,2.2,z),Vector3(.68,.25,.68),"amber")
	_box(self,Vector3(-12,4.0,27),Vector3(.56,.54,8.7),"rust")
	_box(self,Vector3(-12,3.64,27),Vector3(.35,.16,3.0),"amber")
	for x in [-15.,-11.,-7.]:
		_box(self,Vector3(x,.075,41.8-(x+18.)*1.6/14.5),Vector3(.18,.03,2.5),"green")
	var lamp:=OmniLight3D.new()
	lamp.position=Vector3(-12,3.4,27)
	lamp.light_color=Color("#e2b881")
	lamp.light_energy=1.25
	lamp.omni_range=9.0
	add_child(lamp)
	var outlet:=OmniLight3D.new()
	outlet.position=Vector3(-10,3.1,41.2)
	outlet.light_color=Color("#a6bd9c")
	outlet.light_energy=1.1
	outlet.omni_range=11.
	add_child(outlet)


# Bellows Return: a compact choice from the shutter outer terrace back to the
# original west gallery home. Alternating real grades negotiate an old
# accordion duct, rather than gate/score triggers or driven chassis motion.
func _build_bellows_return() -> void:
	_deck("bellows_apron",Vector3(-18,0,23.5),Vector3(-18,0,21.5),7.4,"deck")
	_deck("bellows_climb",Vector3(-18,0,21.5),Vector3(-18,.72,17.2),7.4,"rust")
	_deck("bellows_crown",Vector3(-18,.72,17.2),Vector3(-18,.72,15.6),7.4,"grate")
	_deck("bellows_dip",Vector3(-18,.72,15.6),Vector3(-18,-.42,10.7),7.4,"rust")
	_deck("bellows_escape",Vector3(-18,-.42,10.7),Vector3(-18,0,8.5),7.4,"grate")
	# Lower catch for a missed edge; its return ramp joins the west end of the
	# old home platform, without crossing the new driving line.
	_deck("bellows_catch",Vector3(-18,-1.65,22.5),Vector3(-18,-1.65,10.0),16.8,"iron",false)
	_deck("bellows_catch_turn",Vector3(-25.1,-1.65,22.5),Vector3(-25.1,-1.65,17.0),5.0,"deck",false)
	_deck("bellows_catch_rise",Vector3(-25.1,-1.65,17.0),Vector3(-25.1,0,7.0),5.1,"rust",false)
	# Distinguish climbing/crown sections from the green downslope outlet.
	# Braced accordion frames shelter the actual road but never obscure its
	# support edges with decorative collision.
	for section in ["bellows_climb","bellows_crown","bellows_dip","bellows_escape"]:
		var data:Dictionary=surfaces[section]
		var body:StaticBody3D=data.body
		var length:float=data.a.distance_to(data.b)
		var hue:String="amber" if section in ["bellows_climb","bellows_crown"] else "green"
		for side in [-1.0,1.0]:
			_box(body,Vector3(side*2.74,.237,0),Vector3(.16,.035,length),"amber" if hue=="amber" else "green")
			_box(body,Vector3(side*3.68,-.42,0),Vector3(.30,.90,length),"iron")
		_box(body,Vector3(0,.24,0),Vector3(2.45,.035,.25),hue)
	for z in [20.4,16.4,12.3,9.3]:
		var height:float=3.9 if z<15 else 4.65
		for side in [-1.0,1.0]:
			var x:float=-18+side*4.06
			_box(self,Vector3(x,(height-1.65)*.5,z),Vector3(.34,height+1.65,.58),"rust")
			_box(self,Vector3(x,height-.22,z),Vector3(.55,.46,.66),"iron")
		_box(self,Vector3(-18,height,z),Vector3(8.6,.45,.58),"iron")
		_box(self,Vector3(-18,height-.28,z),Vector3(2.8,.14,.36),"amber" if z>15 else "green")
		var lamp:=OmniLight3D.new()
		lamp.position=Vector3(-18,height-.50,z)
		lamp.light_color=Color("#e4b47d") if z>15 else Color("#b0d4a7")
		lamp.light_energy=1.15
		lamp.omni_range=7.5
		add_child(lamp)

	# World-space direction boards on the actual mouths. They do not act as
	# marker triggers and are visible from the normal follow-camera approach.
	for board in [
		["BellowsEntryBoard","BELLOWS RETURN",Vector3(-18,4.68,20.4),Color("#f1d39b")],
		["BellowsExitBoard","WEST GALLERY",Vector3(-18,3.94,9.3),Color("#c2e2b6")],
	]:
		var label:=Label3D.new()
		label.name=board[0]
		label.text=board[1]
		label.position=board[2]
		label.modulate=board[3]
		label.outline_modulate=Color("#1e2221")
		label.font_size=48
		label.outline_size=8
		label.pixel_size=.008
		label.billboard=BaseMaterial3D.BILLBOARD_ENABLED
		add_child(label)


# Swing Cargo Bay: parallel inspection lane beside the west sorting gallery.
# A suspended scrap cage is moved only by native contact and gravity.
func _build_swing_cargo_bay() -> void:
	_deck("swing_cargo_entry", Vector3(-27,1.05,-87), Vector3(-37,1.05,-87), 7.0, "grate")
	_deck("swing_cargo_lane", Vector3(-37,1.05,-90), Vector3(-37,1.05,-65), 8.0, "deck")
	_deck("swing_cargo_exit", Vector3(-37,1.05,-68), Vector3(-27,1.05,-68), 7.0, "grate")
	var machine := preload("res://machinery/swing_cargo.gd").new()
	machine.name = "SwingCargo"
	machine.position = Vector3(-37,1.05,-79)
	add_child(machine)
	for z in [-85.,-82.,-76.,-73.]:
		_box(self,Vector3(-37,1.077,z),Vector3(3.8,.025,.18),"amber" if z<-79 else "green")
	for x in [-41.25,-32.75]:
		_box(self,Vector3(x,3.25,-79),Vector3(.5,4.4,.58),"iron")
	_box(self,Vector3(-37,5.25,-79),Vector3(9,.45,.7),"rust")
	var label := Label3D.new()
	label.name = "SwingCargoSign"
	label.text = "SWING CARGO / KEEP CLEAR"
	label.position = Vector3(-37,5.68,-79)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size = 48
	label.pixel_size = .009
	label.modulate = Color("#f1d39b")
	add_child(label)
	var lamp := OmniLight3D.new()
	lamp.position = Vector3(-37,4.8,-79)
	lamp.light_color = Color("#e4b47d")
	lamp.light_energy = 1.4
	lamp.omni_range = 10.
	add_child(lamp)

# Roller Bridge: optional west gallery low tunnel spur. The three independent
# native axle-mounted rollers create a kinetic support surface, not a
# conveyor velocity override. The original gallery remains clear.
func _build_roller_bridge() -> void:
	_deck("roller_bridge_entry",Vector3(-26.6,-.65,-45.7),Vector3(-37,-.65,-45.7),4.8,"grate")
	_deck("roller_bridge_approach",Vector3(-37,-.65,-46.5),Vector3(-37,-.65,-38.0),6.0,"deck")
	_deck("roller_bridge_receive",Vector3(-37,-.65,-35.2),Vector3(-37,-.65,-25.6),6.0,"grate")
	_deck("roller_bridge_exit",Vector3(-37,-.65,-26),Vector3(-26.6,-.65,-26),5.0,"rust")
	_deck("roller_bridge_catch",Vector3(-41,-3.8,-40),Vector3(-41,-3.8,-33),19.0,"iron",false)
	# A lower turning pocket and broad, independent grade get the wheel
	# back to the receiving deck without a reset. Keep the return outside
	# the upper deck footprint until its elevation matches.
	_deck("roller_bridge_escape",Vector3(-45.5,-3.83,-33),Vector3(-45.5,-.65,-16),8.0,"deck",false)
	_deck("roller_bridge_upper_turn",Vector3(-45.5,-.65,-16),Vector3(-45.5,-.65,-10),8.4,"deck",false)
	_deck("roller_bridge_escape_join",Vector3(-45.5,-.65,-12),Vector3(-37,-.65,-12),6.0,"deck",false)
	_deck("roller_bridge_east_turn",Vector3(-37,-.65,-13.8),Vector3(-37,-.65,-8.5),8.3,"deck",false)
	_deck("roller_bridge_escape_return",Vector3(-37,-.65,-12),Vector3(-37,-.65,-26),5.5,"deck",false)
	for section in ["roller_bridge_escape","roller_bridge_escape_join","roller_bridge_escape_return"]:
		var sign = preload("res://world/yard_wayfinding.gd").new()
		sign.name = section + "_arrow"
		add_child(sign)
		sign.configure(section,section,surfaces[section],.45,0.,true,"H OVERDRIVE / CLIMB" if section == "roller_bridge_escape" else "GALLERY / HOME",Color("#b5e0b3"))
	# Physical rails run along only the outward edges of the escape.
	# The low catch entry and upper turn exit are intentionally open.
	_solid("roller_escape_outer_rail",Transform3D(surfaces["roller_bridge_escape"].body.basis, Vector3(-49.62,-1.81,-24.5)),Vector3(.24,.82,17.0),"rust")
	_solid("roller_escape_upper_bumper",Transform3D(Basis.IDENTITY,Vector3(-45.5,-.23,-9.9)),Vector3(8.4,.84,.23),"iron")
	var bridge := preload("res://machinery/roller_bridge.gd").new()
	bridge.name="RollerBridge"
	bridge.position=Vector3(-37,-.65,-36.6)
	add_child(bridge)
	for z in [-38.8,-34.6]:
		_box(self,Vector3(-37,-.626,z),Vector3(3.4,.032,.22),"amber")
	for x in [-40.4,-33.6]:
		_box(self,Vector3(x,.8,-36.6),Vector3(.38,3.1,.55),"iron")
	_box(self,Vector3(-37,2.3,-36.6),Vector3(7.5,.38,.62),"rust")
	var label := Label3D.new()
	label.name="RollerBridgeSign"
	label.text="FREE ROLLERS / CROSS WITH MOMENTUM"
	label.position=Vector3(-37,2.78,-38.2)
	label.billboard=BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size=44
	label.pixel_size=.009
	label.modulate=Color("#f1d39b")
	add_child(label)
	var lamp:=OmniLight3D.new()
	lamp.position=Vector3(-37,2.0,-36.6)
	lamp.light_color=Color("#e4b47d")
	lamp.omni_range=8.
	lamp.light_energy=1.25
	add_child(lamp)


# Solvent Wash: an optional west-side traction practice route connected to
# the original gallery home and rear service alley. Both lanes share level
# geometry and ordinary approach/return pads. Only their native contact
# material differs; there is no tyre mode, movement override or score gate.
func _build_solvent_wash() -> void:
	_deck("wash_gallery_link",Vector3(-26.6,0,3.3),Vector3(-42,0,3.3),5.4,"grate")
	_deck("wash_entry_pad",Vector3(-45.7,0,5),Vector3(-33.3,0,5),4.0,"deck")
	for x in [-43.,-36.]:
		var wet:bool=x < -40.
		var id:String="wash_slick" if wet else "wash_dry"
		var deck:=_deck(id,Vector3(x,0,7),Vector3(x,0,25),5.0,"copper" if wet else "grate",false)
		var grip:=PhysicsMaterial.new()
		grip.friction=.04 if wet else .95
		grip.rough=true
		deck.physics_material_override=grip
		for z in [-7.5,-4.5,-1.5,1.5,4.5,7.5]:
			_box(deck,Vector3(0,.226,z),Vector3(4.1,.018,.15),"amber" if wet else "green")
		# Solid outer edge only; the end pads permit lane choices and return.
		var side:float=-1.0 if wet else 1.0
		_solid(id+"_outer_buffer",Transform3D(Basis.IDENTITY,Vector3(x+side*2.47,.29,16)),Vector3(.24,.58,17.7),"iron")
	_deck("wash_exit_pad",Vector3(-45.7,0,27),Vector3(-33.3,0,27),4.0,"deck")
	_deck("wash_service_link",Vector3(-36,0,27),Vector3(-24.25,0,27),5.4,"rust")
	# Lower continuous catch beneath the narrow separator; its grade runs
	# outboard to the upper exit, without crossing either driving lane.
	_deck("wash_separator_catch",Vector3(-39.5,-3.3,7),Vector3(-39.5,-3.3,25),12.0,"iron",false)
	_deck("wash_catch_link",Vector3(-39.5,-3.3,24),Vector3(-49,-3.3,24),5.0,"iron",false)
	_deck("wash_escape_grade",Vector3(-49,-3.3,24),Vector3(-49,0,42),5.0,"rust",false)
	_deck("wash_escape_landing",Vector3(-49,0,42),Vector3(-49,0,44.6),5.0,"deck",false)
	_deck("wash_escape_turn",Vector3(-49,0,44.6),Vector3(-43,0,44.6),5.2,"deck",false)
	_deck("wash_escape_join",Vector3(-43,0,44.6),Vector3(-43,0,28.7),4.8,"grate",false)
	for z in [8.0,16.0,24.0]:
		for x in [-46.2,-32.8]:
			_box(self,Vector3(x,2.1,z),Vector3(.36,4.2,.48),"rust")
		_box(self,Vector3(-39.5,4.21,z),Vector3(13.9,.43,.55),"iron")
		for x in [-43.,-36.]:
			_box(self,Vector3(x,3.95,z),Vector3(2.8,.13,.29),"amber" if x < -40. else "green")
			var lamp:=OmniLight3D.new()
			lamp.position=Vector3(x,3.72,z)
			lamp.light_color=Color("#d4ad73") if x < -40. else Color("#c6dcb0")
			lamp.light_energy=1.
			lamp.omni_range=7.5
			add_child(lamp)
	var stencil = preload("res://world/yard_wayfinding.gd")
	for lane in [["WashSlick","wash_slick",Color("#edba58"),"SOLVENT / LOW GRIP"],["WashDry","wash_dry",Color("#b5e0b3"),"DRY BYPASS / RETURN"]]:
		var sign=stencil.new()
		sign.name=lane[0]
		add_child(sign)
		sign.configure(lane[0],lane[1],surfaces[lane[1]],.15,0.,true,lane[3],lane[2])

# Transfer Gap: a short committed jump links the Wash entry to the
# existing roller return junction, with an independent lower escape.
# The void is real, not a teleport, scorer or jump-trigger.
func _build_transfer_gap() -> void:
	_deck("transfer_gap_runup",Vector3(-37,0,.60),Vector3(-37,0,-3.50),5.5,"rust")
	_deck("transfer_gap_receiver",Vector3(-37,-.65,-6.25),Vector3(-37,-.65,-8.50),5.5,"grate")
	_deck("transfer_gap_catch",Vector3(-37,-3.6,0),Vector3(-37,-3.6,-14),9.0,"iron",false)
	_deck("transfer_gap_lower_link",Vector3(-37,-3.6,-10),Vector3(-51,-3.6,-10),8.0,"iron",false)
	_deck("transfer_gap_lower_turn",Vector3(-51,-3.6,-14),Vector3(-51,-3.6,-10),6.8,"deck",false)
	_deck("transfer_gap_escape",Vector3(-51,-3.6,-10),Vector3(-51,0,5),5.2,"rust",false)
	_deck("transfer_gap_upper_landing",Vector3(-51,0,5),Vector3(-51,0,9.8),6.8,"deck",false)
	_deck("transfer_gap_turn",Vector3(-51,0,6.9),Vector3(-45.7,0,6.9),4.2,"grate",false)
	# Amber take-off and green receiver remain well clear of the wheel.
	for z in [-1.25,-2.55,-3.30]:
		_box(self,Vector3(-37,.026,z),Vector3(4.4,.024,.17),"amber")
	for z in [-7.05,-8.12]:
		_box(self,Vector3(-37,-.624,z),Vector3(4.4,.024,.17),"green")
	for side in [-1.,1.]:
		_box(self,Vector3(-37+side*2.95,2.2,-2.4),Vector3(.34,4.4,.46),"iron")
		_box(self,Vector3(-37+side*2.95,1.85,-7.9),Vector3(.34,4.4,.46),"iron")
	_box(self,Vector3(-37,4.4,-2.4),Vector3(6.3,.43,.53),"rust")
	_box(self,Vector3(-37,4.0,-7.9),Vector3(6.3,.43,.53),"rust")
	var stencil=preload("res://world/yard_wayfinding.gd")
	for spec in [["TransferGapLaunch","transfer_gap_runup",.17,true,"HOP / TRANSFER GAP",Color("#edba58")],["TransferGapReturn","transfer_gap_receiver",.52,true,"ROLLER JUNCTION",Color("#b5e0b3")],["TransferGapCatch","transfer_gap_catch",.38,true,"CATCH / ESCAPE",Color("#b5e0b3")],["TransferGapLowerLink","transfer_gap_lower_link",.25,true,"RETURN RAMP",Color("#b5e0b3")],["TransferGapEscape","transfer_gap_escape",.20,true,"H OVERDRIVE / WASH",Color("#b5e0b3")],["TransferGapUpper","transfer_gap_turn",.36,true,"WASH ENTRY",Color("#b5e0b3")]]:
		var sign=stencil.new()
		sign.name=spec[0]
		add_child(sign)
		sign.configure(spec[0],spec[1],surfaces[spec[1]],spec[2],0.,spec[3],spec[4],spec[5])
	for p in [Vector3(-37,3.95,-2.4),Vector3(-37,3.52,-7.9)]:
		var lamp:=OmniLight3D.new()
		lamp.position=p
		lamp.light_color=Color("#e4b47d") if p.z>-4 else Color("#c2d9b0")
		lamp.light_energy=1.1
		lamp.omni_range=8.
		add_child(lamp)


# Kiln Chicane: a compact covered slalom linking the raised countergrade road
# to the existing Spillrail home apron. The alternating
# walls are actual colliders. Both the old road and open bypass remain intact.
func _build_kiln_chicane() -> void:
	_deck("kiln_entry_lip",Vector3(56,.9,25.2),Vector3(56,.9,23.98),5.0,"grate")
	_deck("kiln_entry",Vector3(56,.9,23.98),Vector3(56,0,21.98),5.0,"grate")
	_deck("kiln_slalom",Vector3(56,0,22.8),Vector3(56,0,11),10.6,"rust",false)
	# A visibly raised narrow crest crosses the retained Spillrail terrace
	# curb. The old curb still closes all other portions of that edge.
	_deck("kiln_curb_rise",Vector3(54.4,0,16.9),Vector3(54.4,.66,13.8),2.70,"grate")
	_deck("kiln_curb_crest",Vector3(54.4,.66,13.8),Vector3(54.4,.66,12.6),2.70,"deck")
	_deck("kiln_curb_down",Vector3(54.4,.66,12.6),Vector3(54.4,0,9.5),3.60,"grate")
	# Alternate open passages through two fixed barriers.
	_solid("kiln_west_baffle",Transform3D(Basis.IDENTITY,Vector3(53.75,.67,20.65)),Vector3(5.7,1.34,.52),"iron")
	_solid("kiln_east_baffle",Transform3D(Basis.IDENTITY,Vector3(58.50,.67,15.05)),Vector3(5.2,1.34,.52),"iron")
	for x in [50.82,61.18]:
		_solid("kiln_guard_"+str(x),Transform3D(Basis.IDENTITY,Vector3(x,.43,16.70)),Vector3(.24,.86,8.55),"iron")
	# The sign and colored edges expose the alternating openings before entry.
	for z in [20.65,15.05]:
		var left:bool=z>18.
		var x:float=58.8 if left else 54.4
		for t in [-.65,0.,.65]:
			if left:
				_box(self,Vector3(x+t,.018,z),Vector3(.43,.024,1.45),"green")
			else:
				_box(surfaces.kiln_curb_rise.body,Vector3(t,.224,0),Vector3(.43,.024,1.45),"green")
		_box(self,Vector3(53.75 if left else 58.5,1.37,z),Vector3(5.65 if left else 5.15,.05,.30),"amber")
		for side in [-1.,1.]:
			_box(self,Vector3(56.+side*5.47,2.12,z),Vector3(.27,4.24,.47),"rust")
		_box(self,Vector3(56,4.24,z),Vector3(11.18,.36,.55),"iron")
		var lamp:=OmniLight3D.new()
		lamp.position=Vector3(x,3.82,z)
		lamp.light_color=Color("#c2d9b0")
		lamp.light_energy=1.05
		lamp.omni_range=7.0
		add_child(lamp)
	var stencil=preload("res://world/yard_wayfinding.gd")
	for spec in [["KilnEntry","kiln_entry_lip",.34,true,"KILN / SLALOM",Color("#edba58")],["KilnCrest","kiln_curb_rise",.18,true,"H OVERDRIVE / CREST",Color("#edba58")],["KilnHome","kiln_curb_down",.64,true,"SPILLRAIL / HOME",Color("#b5e0b3")]]:
		var sign=stencil.new()
		sign.name=spec[0]
		add_child(sign)
		sign.configure(spec[0],spec[1],surfaces[spec[1]],spec[2],0.,spec[3],spec[4],spec[5])


# Repeated visual language at decision points: yellow climb/skill,
# cool green clear return, copper warm descent. Each arrow follows the
# existing native deck slope and never adds an interaction or collider.
func _build_route_wayfinding() -> void:
	var script = preload("res://world/yard_wayfinding.gd")
	var amber := Color("#edba58")
	var green := Color("#b5e0b3")
	var copper := Color("#ee9958")
	var entries := [
		["ClimbStart","opening",.52,0.,true,"SUMMIT / CLIMB",amber],
		["FoundrySpur","foundry_spur",.44,0.,true,"FOUNDRY / CLIMB",amber],
		["MainClimb","climb_b",.22,0.,true,"SUMMIT",amber],
		["WestDescent","west_chute_a",.18,0.,true,"WEST CHUTE / RAIL",amber],
		["EastDescent","east_chute_a",.28,0.,true,"EAST CHUTE / FAST",copper],
		["WestReturn","gallery_finish_link",.58,0.,true,"FREE RETURN / GALLERY",green],
		["EastReturn","crane_finish_link",.58,0.,true,"CRANE RETURN",green],
		["CatchEastEscape","catch_east_escape",.40,0.,true,"RECOVERY / CRANE",green],
		["GalleryHome","gallery_north_ramp",.28,0.,true,"GALLERY / HOME",green],
		["CraneHome","crane_rack_fall",.32,0.,true,"CRANE / HOME",green],
		["ShutterChoice","shutter_approach",.48,0.,true,"SERVICE ALLEY",amber],
		["BeltChoice","belt_approach",.50,0.,true,"MAINTENANCE BELTS",amber],
		["InspectionChoice","inspection_road",.50,0.,true,"INSPECTION BYPASS",green],
		["CountergradeChoice","countergrade_approach",.25,0.,true,"COUNTERGRADE",amber],
		["ScrapChoice","scrap_court_entry",.45,0.,true,"SCRAP COURT",green],
		["ReclaimerChoice","reclaimer_feed",.36,0.,true,"RECLAIMER",copper],
		["BellowsChoice","bellows_climb",.42,0.,true,"BELLOWS / HOME",amber],
		["SwingChoice","swing_cargo_entry",.52,0.,true,"SWING CARGO",amber],
	]
	var group := Node3D.new()
	group.name = "YardWayfinding"
	add_child(group)
	for entry in entries:
		var sign = script.new()
		sign.name = entry[0]
		group.add_child(sign)
		sign.configure(entry[0],entry[1],surfaces[entry[1]],entry[2],entry[3],entry[4],entry[5],entry[6])

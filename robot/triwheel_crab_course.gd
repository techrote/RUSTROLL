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

# Optional continuation of the original narrow slot, not a new actor control.
# A deliberate wide changing bay separates the two native obstructions.
# The same robot can earn a small climb and roll down into a safe apron.
const EXCHANGE_BEAM_Z := 9.2
const EXCHANGE_TOE := 11.0
const EXCHANGE_CREST_A := 14.5
const EXCHANGE_CREST_B := 16.2
const EXCHANGE_END := 19.7
const EXCHANGE_RISE := 0.40

static func _exchange_segment(parent:Node3D,label:String,z0:float,y0:float,z1:float,y1:float,visuals:bool,color:Color)->void:
	var angle:=atan2(y1-y0,z1-z0)
	var basis:=Basis(Vector3.RIGHT,-angle)
	var thickness:=0.18
	var slab:=BoxShape3D.new()
	slab.size=Vector3(6.0,thickness,Vector2(z1-z0,y1-y0).length()+0.04)
	var top:=Vector3(0,(y0+y1)*0.5,(z0+z1)*0.5)
	_block(parent,label,slab,Transform3D(basis,top-basis.y*thickness*0.5),visuals,color)

static func _exchange_cue(parent:Node3D,z:float,y:float,text:String,hue:Color)->void:
	var cue:=Label3D.new()
	cue.text=text
	cue.position=Vector3(3.7,y+1.55,z)
	cue.modulate=hue
	cue.font_size=58
	cue.pixel_size=0.009
	cue.outline_size=10
	cue.billboard=BaseMaterial3D.BILLBOARD_ENABLED
	parent.add_child(cue)
	for side in [-1.0,1.0]:
		var lamp:=MeshInstance3D.new()
		var box:=BoxMesh.new()
		box.size=Vector3(0.55,0.018,0.38)
		lamp.mesh=box
		lamp.position=Vector3(side*2.65,y+0.012,z)
		var mat:=StandardMaterial3D.new()
		mat.albedo_color=hue
		mat.emission_enabled=true
		mat.emission=hue
		mat.emission_energy_multiplier=0.7
		lamp.material_override=mat
		parent.add_child(lamp)

static func build_stance_exchange(parent:Node3D,visuals:=true)->Node3D:
	var exchange:=Node3D.new()
	exchange.name="StanceExchange"
	parent.add_child(exchange)
	var roof:=build_clearance(exchange,visuals)
	roof.position.z=EXCHANGE_BEAM_Z-CLEARANCE_Z
	# Continuous ground-level catcher beyond the original 32m lab slab.
	var base:=BoxShape3D.new()
	base.size=Vector3(9.0,0.5,8.5)
	_block(exchange,"ReturnApron",base,Transform3D(Basis.IDENTITY,Vector3(0,-0.25,18.75)),visuals,Color(0.27,0.34,0.32))
	_exchange_segment(exchange,"ExchangeRise",EXCHANGE_TOE,0.0,EXCHANGE_CREST_A,EXCHANGE_RISE,visuals,Color(0.42,0.40,0.29))
	_exchange_segment(exchange,"ExchangeCrest",EXCHANGE_CREST_A,EXCHANGE_RISE,EXCHANGE_CREST_B,EXCHANGE_RISE,visuals,Color(0.27,0.42,0.36))
	_exchange_segment(exchange,"ExchangeDescent",EXCHANGE_CREST_B,EXCHANGE_RISE,EXCHANGE_END,0.0,visuals,Color(0.46,0.30,0.23))
	if visuals:
		_exchange_cue(exchange,5.8,0.0,"CHANGE BAY / 7 WIDE",Color(0.75,0.89,0.66))
		_exchange_cue(exchange,10.5,0.0,"CREST / ROLL THROUGH",Color(0.89,0.68,0.38))
		_exchange_cue(exchange,20.3,0.0,"EXCHANGE / RETURN",Color(0.75,0.89,0.66))
	return exchange

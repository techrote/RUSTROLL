extends Node3D
## Diegetic, visual-only route stencil. Deck points are derived from authored
## top surfaces, rather than independent map coordinates that can drift.
const ARROW_DEPTH := .84
const ARROW_WIDTH := .68
const INK_OFFSET := .028

var route_id: String
var deck_id: String
var forward: Vector3
var anchor: Vector3
var board: Label3D
var arrow: MeshInstance3D

func configure(id: String, deck: String, surface: Dictionary, fraction: float,
		lateral: float, towards_b: bool, title: String, hue: Color) -> void:
	route_id = id
	deck_id = deck
	var a: Vector3 = surface.a
	var b: Vector3 = surface.b
	var across := Vector3.UP.cross((b-a).normalized()).normalized()
	var normal := (b-a).normalized().cross(across).normalized()
	forward = (b-a).normalized() if towards_b else (a-b).normalized()
	anchor = a.lerp(b,fraction) + across*lateral
	# Local +Z is the actual direction of travel. The mesh lies just above
	# the same pitched surface as the wheel, not a world-flat floating decal.
	transform = Transform3D(Basis(normal.cross(forward),normal,forward),anchor)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = hue
	mat.emission_enabled = true
	mat.emission = hue
	mat.emission_energy_multiplier = .35
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	arrow = MeshInstance3D.new()
	arrow.name = "PaintedArrow"
	var strips: Array[Vector3] = [
		Vector3(-.17,INK_OFFSET,-ARROW_DEPTH), Vector3(.17,INK_OFFSET,-ARROW_DEPTH),
		Vector3(.17,INK_OFFSET,.03), Vector3(-.17,INK_OFFSET,.03),
		Vector3(-ARROW_WIDTH,INK_OFFSET,.03),Vector3(ARROW_WIDTH,INK_OFFSET,.03),
		Vector3(0,INK_OFFSET,ARROW_DEPTH),
	]
	var mesh := ArrayMesh.new()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array(strips)
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0,1,2,0,2,3,4,5,6])
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	arrow.mesh = mesh
	arrow.material_override = mat
	arrow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(arrow)
	board = Label3D.new()
	board.name = "RouteBoard"
	board.text = title
	board.font_size = 52
	board.outline_size = 10
	board.outline_modulate = Color("#191e20")
	board.pixel_size = .010
	board.modulate = hue
	board.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	# Sign height and distance are modest: visible ahead of a rolling robot,
	# no collision, no camera HUD target and no visibility through walls.
	board.position = Vector3(0,2.7,1.0)
	add_child(board)

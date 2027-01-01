extends Node3D
## Native cambered collector road: fixed triangles and convex wedges share
## their exact vertices, with no movement override or score hooks.
const CENTRES := [
	Vector3(71, 1.8, 27), Vector3(76, 1.8, 27),
	Vector3(80, 1.72, 28.0), Vector3(83.2, 1.52, 30.6),
	Vector3(85.4, 1.20, 34.6), Vector3(86, .85, 39.0),
	Vector3(87.0, .44, 43.6), Vector3(88.0, -.04, 48.1),
	Vector3(88.1, -.58, 51.8), Vector3(87.7, -1.05, 54.8),
	Vector3(85.5, -1.5, 57.0), Vector3(82.9, -1.5, 57.0),
]
const BANKS := [0., 0., 7., 11., 12., 5., 0., 5., 10., 8., 0., 0.]
const HALF_WIDTH := 3.25
const THICKNESS := .36
var surface_material: Material
var edge_material: Material
var under_material: Material
var sections: Array[StaticBody3D] = []

func _ring(section: int) -> Array[Vector3]:
	var a: Vector3 = CENTRES[maxi(section-1,0)]
	var b: Vector3 = CENTRES[mini(section+1,CENTRES.size()-1)]
	var t := (b-a).normalized()
	var across := Vector3.UP.cross(t).normalized()
	across = across.rotated(t, deg_to_rad(BANKS[section]))
	var c: Vector3 = CENTRES[section]
	var result: Array[Vector3] = [c-across*HALF_WIDTH,c+across*HALF_WIDTH]
	return result

func _mesh(parent: Node3D, name_: String, vertices: Array[Vector3], material: Material) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(0,vertices.size(),3):
		var a := vertices[i]
		var b := vertices[i+1]
		var c := vertices[i+2]
		var normal := (c-a).cross(b-a).normalized()
		for v in [a,b,c]:
			st.set_normal(normal)
			st.add_vertex(v)
	var node := MeshInstance3D.new()
	node.name = name_
	node.mesh = st.commit()
	node.material_override = material
	parent.add_child(node)

func _tri_prism(body: StaticBody3D, a:Vector3,b:Vector3,c:Vector3) -> void:
	var shape := ConvexPolygonShape3D.new()
	var d := Vector3.DOWN*THICKNESS
	shape.points = PackedVector3Array([a,b,c,a+d,b+d,c+d])
	var col := CollisionShape3D.new()
	col.shape = shape
	body.add_child(col)

func _strip(parent:Node3D,a:Array[Vector3],b:Array[Vector3],lo:float,hi:float) -> void:
	var up := Vector3.UP*.019
	var l := a[0].lerp(a[1],lo)+up
	var r := a[0].lerp(a[1],hi)+up
	var q := b[0].lerp(b[1],lo)+up
	var s := b[0].lerp(b[1],hi)+up
	_mesh(parent,"BankStripe",[l,r,q,r,s,q],edge_material)

func _ready() -> void:
	for i in range(CENTRES.size()-1):
		var a := _ring(i)
		var b := _ring(i+1)
		var l := a[0]
		var r := a[1]
		var q := b[0]
		var s := b[1]
		var body := StaticBody3D.new()
		body.name = "BankedSpan%02d" % i
		body.collision_layer=1
		body.collision_mask=0
		add_child(body)
		sections.append(body)
		_tri_prism(body,l,r,q)
		_tri_prism(body,r,s,q)
		_mesh(body,"Road",[l,r,q,r,s,q],surface_material)
		_strip(body,a,b,.06,.105)
		_strip(body,a,b,.895,.94)
		var d := Vector3.DOWN*THICKNESS
		_mesh(body,"LeftFascia",[l,q,l+d,q,q+d,l+d],under_material)
		_mesh(body,"RightFascia",[r,r+d,s,s,r+d,s+d],under_material)
		# Exposed truss supports visually identify the suspended road.
		if i % 2 == 0 and i>0 and i<CENTRES.size()-3:
			var p := (r+s)*.5
			var pillar := MeshInstance3D.new()
			var mesh := BoxMesh.new()
			var h := maxf(.55,p.y+1.8)
			mesh.size=Vector3(.38,h,.46)
			pillar.mesh=mesh
			pillar.material_override=under_material
			pillar.position=p-Vector3.UP*(h*.5+THICKNESS)
			body.add_child(pillar)

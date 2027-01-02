extends Node3D
## A visible tapered physical camber on the original east chute perimeter.
## Inner lane, route gates, west rail and lower catch remain unchanged.
const CENTRES := [
	Vector3(6.1,3.15,-60),Vector3(6.533333,2.54,-64),
	Vector3(7.4,1.32,-72),Vector3(7.4,1.32,-83),
	Vector3(6.388889,.293333,-97),Vector3(6.1,0,-101),
]
const RISE := [0.,.95,1.10,1.10,.62,0.]
const INNER := 2.32
const MID := 3.53
const OUTER := 4.39
const THICKNESS := .20
var deck_material:Material
var stripe_material:Material
var sections:Array[StaticBody3D]=[]
func _ring(i:int)->Array[Vector3]:
	var a:Vector3=CENTRES[maxi(i-1,0)]
	var b:Vector3=CENTRES[mini(i+1,CENTRES.size()-1)]
	var outward:Vector3=-Vector3.UP.cross((b-a).normalized()).normalized()
	var centre:Vector3=CENTRES[i]
	# A continuous slope, directly over the outer strip of the existing
	# solid chute. The seam is 12mm above its native flat deck.
	return [centre+outward*INNER+Vector3.UP*.012,centre+outward*MID+Vector3.UP*(RISE[i]*.31+.012),centre+outward*OUTER+Vector3.UP*(RISE[i]+.012)]
func _mesh(parent:Node3D,name_:String,vertices:Array[Vector3],material:Material)->void:
	var st:=SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(0,vertices.size(),3):
		var a:=vertices[i];var b:=vertices[i+1];var c:=vertices[i+2]
		var normal:Vector3=(c-a).cross(b-a).normalized()
		if normal.y<0:
			var temp:=b;b=c;c=temp
			normal=-normal
		for v in [a,b,c]:
			st.set_normal(normal);st.add_vertex(v)
	var node:=MeshInstance3D.new()
	node.name=name_;node.mesh=st.commit();node.material_override=material
	parent.add_child(node)
func _prism(body:StaticBody3D,a:Vector3,b:Vector3,c:Vector3)->void:
	var s:=ConvexPolygonShape3D.new()
	var d:=Vector3.DOWN*THICKNESS
	s.points=PackedVector3Array([a,b,c,a+d,b+d,c+d])
	var col:=CollisionShape3D.new()
	col.shape=s;body.add_child(col)
func _ready()->void:
	for i in CENTRES.size()-1:
		var a:=_ring(i);var b:=_ring(i+1)
		var body:=StaticBody3D.new()
		body.name="EastBankSpan%02d"%i
		body.collision_layer=1;body.collision_mask=0
		add_child(body);sections.append(body)
		for j in 2:
			_prism(body,a[j],a[j+1],b[j])
			_prism(body,a[j+1],b[j+1],b[j])
			_mesh(body,"CamberRoad%d"%j,[a[j],a[j+1],b[j],a[j+1],b[j+1],b[j]],deck_material)
		var up:=Vector3.UP*.022
		var l:=a[1].lerp(a[2],.72)+up;var r:=a[1].lerp(a[2],.86)+up
		var q:=b[1].lerp(b[2],.72)+up;var s:=b[1].lerp(b[2],.86)+up
		_mesh(body,"OuterStripe",[l,r,q,r,s,q],stripe_material)

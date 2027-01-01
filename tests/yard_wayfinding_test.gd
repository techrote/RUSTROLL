extends SceneTree
const Yard = preload("res://districts/dismantling_yard.tscn")
var failures: Array[String] = []
var checks := 0
func _initialize() -> void:
	call_deferred("_run")
func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures.append(label)
		print("WAYFIND FAIL ",label)
func _run() -> void:
	print("WAYFIND_BACKEND ",JSON.stringify(preload("res://core/backend_probe.gd").inspect()))
	var yard := Yard.instantiate()
	root.add_child(yard)
	for i in 5:
		await physics_frame
	var signs := yard.get_node("YardWayfinding")
	_check(signs.get_child_count()==17,"seventeen explicit decision-point stencils")
	var ids := {}
	for sign in signs.get_children():
		var data: Dictionary = yard.surfaces[sign.deck_id]
		var a:Vector3=data.a
		var b:Vector3=data.b
		_check(not ids.has(sign.route_id),"unique route "+sign.route_id)
		ids[sign.route_id]=true
		_check(sign.global_basis.z.dot((b-a).normalized())>.999,"arrow faces destination "+sign.route_id)
		_check(absf(sign.global_basis.y.dot((b-a).normalized()))<.001,"stencil tangent to deck "+sign.route_id)
		var verts:PackedVector3Array=sign.arrow.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		_check(verts.size()==7 and verts[6].z>verts[0].z and absf(verts[6].x)<.01,"physical arrow tip "+sign.route_id)
		_check(sign.board.text.length()>0 and sign.board.no_depth_test==false,"readable occlusion-respecting board "+sign.route_id)
		_check(sign.find_children("*","CollisionObject3D",true,false).is_empty(),"visual-only signage "+sign.route_id)
		var hit:Dictionary=yard.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(sign.anchor+Vector3.UP*.3,sign.anchor-Vector3.UP*.18,1))
		_check(not hit.is_empty() and hit.position.distance_to(sign.anchor)<.08,"actual native support beneath sign "+sign.route_id)
	print("WAYFIND_RESULT ",JSON.stringify({"checks":checks,"failures":failures,"signs":signs.get_child_count()}))
	quit(0 if failures.is_empty() else 1)

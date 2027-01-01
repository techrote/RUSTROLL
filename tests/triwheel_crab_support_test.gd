extends SceneTree
## Measured game contact support: independent flat, wall and no-ground cases.
const Crab=preload("res://robot/triwheel_crab.gd")
const Lab=preload("res://core/triwheel_crab_lab.tscn")
const Backend=preload("res://core/backend_probe.gd")
var failures:Array[String]=[]
var checks:=0
func _initialize()->void:
	call_deferred("_run")
func _check(ok:bool,label:String)->void:
	checks+=1
	print("SUPPORT ","PASS " if ok else "FAIL ",label)
	if not ok: failures.append(label)
func _ticks(n:int)->void:
	for i in n: await physics_frame
func _block(room:Node3D,pos:Vector3,size:Vector3)->StaticBody3D:
	var body:=StaticBody3D.new()
	room.add_child(body)
	body.position=pos
	var shape:=BoxShape3D.new()
	shape.size=size
	var coll:=CollisionShape3D.new()
	coll.shape=shape
	body.add_child(coll)
	return body
func _measure(crab:Node3D)->Dictionary:
	var valid:=0
	var margin:=0.0
	var side:=0
	for i in 60:
		await physics_frame
		var s:Dictionary=crab.get_motion_snapshot()
		if s.support_margin_valid:
			valid+=1
			margin+=s.support_margin
		side+=s.side_contacts.x+s.side_contacts.y+s.side_contacts.z
	return {"valid":valid,"margin":margin/maxf(1,valid),"side":side}
func _flat(target:float)->Dictionary:
	var room:=Node3D.new()
	root.add_child(room)
	_block(room,Vector3(0,-0.25,0),Vector3(40,0.5,40))
	var crab:=Crab.new()
	crab.variable_stance=true
	room.add_child(crab)
	crab.set_stance(target)
	crab.set_drive_command(Vector3.ZERO,0)
	await _ticks(420)
	var out:=await _measure(crab)
	var s:Dictionary=crab.get_motion_snapshot()
	_check(s.support_contacts.x>0 and s.support_contacts.y>0 and s.support_contacts.z>0,"every wheel has actual supporting floor contact")
	_check(s.support_points.size()==3 and s.support_margin_valid and s.support_margin>0,"actual triangle is valid and projected mass inside")
	_check(absf(s.support_points[0].y)<0.01 and absf(s.support_points[1].y)<0.01 and absf(s.support_points[2].y)<0.01,"support points lie on actual floor")
	_check(out.valid>=59 and out.side==0,"flat floor gives stable support and no side contacts")
	_check(crab.begin_hop_charge(),"stable stationary stance can charge")
	crab.cancel_hop_charge()
	room.queue_free()
	await _ticks(3)
	return out
func _wall()->Dictionary:
	var room:=Node3D.new()
	root.add_child(room)
	_block(room,Vector3(0,-0.25,0),Vector3(40,0.5,40))
	var wall:=_block(room,Vector3(0,1,2.4),Vector3(8,2,0.4))
	var crab:=Crab.new()
	crab.variable_stance=true
	crab.low_scrub=true
	crab.heading_assist=true
	room.add_child(crab)
	crab.set_stance(0)
	crab.set_drive_command(Vector3.ZERO,0)
	await _ticks(420)
	crab.set_drive_command(Vector3.BACK*3.5,0)
	var side_frames:=0
	var wall_frames:=0
	var accounting_frames:=0
	for i in 240:
		await physics_frame
		var s:Dictionary=crab.get_motion_snapshot()
		if crab.wheels.any(func(wheel):return wheel.get_colliding_bodies().has(wall)):
			wall_frames+=1
			if s.side_contacts.x+s.side_contacts.y+s.side_contacts.z>0:
				side_frames+=1
			if s.support_contacts.x+s.support_contacts.y+s.support_contacts.z+s.side_contacts.x+s.side_contacts.y+s.side_contacts.z>0:
				accounting_frames+=1
	_check(wall_frames>10 and side_frames>10 and accounting_frames>10,"real wall contacts produce separately classified side contacts")
	room.queue_free()
	await _ticks(3)
	return {"wall_frames":wall_frames,"side_frames":side_frames,"accounting_frames":accounting_frames}
# Synthetic contact-only counterexample: no ground and no gravity in this
# isolated fixture, three native vertical walls contact the tyre sides at
# spawn. No direct state or controller output is mocked.
func _side_only()->Dictionary:
	var room:=Node3D.new()
	root.add_child(room)
	var crab:=Crab.new()
	crab.variable_stance=true
	room.add_child(crab)
	crab.core.gravity_scale=0.0
	for wheel in crab.wheels: wheel.gravity_scale=0.0
	for leg in crab.legs: leg.gravity_scale=0.0
	for r in crab.radial:
		var wall:=_block(room,r*1.27+Vector3.UP*0.5,Vector3(1.0,1.0,0.22))
		wall.rotation.y=atan2(r.x,r.z)
	crab.set_drive_command(Vector3.ZERO,0)
	var qualifying:=0
	var refused:=0
	for i in 30:
		await physics_frame
		var s:Dictionary=crab.get_motion_snapshot()
		if s.wheel_contacts[0]>0 and s.wheel_contacts[1]>0 and s.wheel_contacts[2]>0 and s.upright>=0.95 and s.velocity.length()<=0.8:
			qualifying+=1
			if s.support_contacts==Vector3i.ZERO and not s.support_margin_valid and not crab.begin_hop_charge():
				refused+=1
	_check(qualifying>0 and refused==qualifying,"side-only native contacts satisfy old count gate but never admit charge")
	room.queue_free()
	await _ticks(3)
	return {"old_contact_gate_ticks":qualifying,"new_refused_ticks":refused}
func _run()->void:
	var backend:=Backend.inspect()
	print("RUSTROLL_BACKEND ",JSON.stringify(backend))
	if not backend.verified_rapier: quit(2);return
	var wide:=await _flat(0.0)
	var narrow:=await _flat(1.0)
	_check(wide.margin>narrow.margin+0.08,"wide stance has greater measured static margin")
	var wall:=await _wall()
	var side_only:=await _side_only()
	var air:=Crab.new()
	air.variable_stance=true
	air.position.y=8
	root.add_child(air)
	await _ticks(4)
	var s:Dictionary=air.get_motion_snapshot()
	_check(not s.support_margin_valid and s.support_points.is_empty() and s.support_contacts==Vector3i.ZERO,"actual unsupported airborne body has no fabricated margin")
	_check(not air.begin_hop_charge(),"unsupported body refuses charge")
	air.queue_free()
	await _ticks(3)
	var lab:=Lab.instantiate()
	root.add_child(lab)
	await _ticks(60)
	_check(lab.telemetry.text.contains("stance margin") and lab.telemetry.text.contains("static proxy"),"normal lab HUD displays support margin")
	var key:=InputEventKey.new()
	key.physical_keycode=KEY_G
	key.pressed=true
	lab._unhandled_key_input(key)
	await _ticks(4)
	_check(lab.support_overlay_enabled and lab.support_mesh.get_surface_count()==1 and lab.telemetry.text.contains("G view support [ON]"),"ordinary G input enables the physical support drawing")
	lab._unhandled_key_input(key)
	await _ticks(4)
	_check(not lab.support_overlay_enabled and lab.support_mesh.get_surface_count()==0 and lab.telemetry.text.contains("G view support [OFF]"),"G disables and clears drawing")
	print("SUPPORT_METRIC ",JSON.stringify({"wide":wide,"narrow":narrow,"wall":wall,"side_only":side_only}))
	print("SUPPORT_RESULT ",JSON.stringify({"checks":checks,"failures":failures}))
	quit(0 if failures.is_empty() else 1)

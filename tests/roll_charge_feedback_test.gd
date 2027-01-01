extends SceneTree
## Native game fixture. The meter is geometry/material only; compare a
## matched actor with its entire visual meter hidden, using existing input.
const Backend=preload("res://core/backend_probe.gd")
const Robot=preload("res://robot/roll_robot.tscn")
var checks:=0
var failures:=0
func _initialize()->void: call_deferred("_run")
func _check(ok:bool,label:String)->void:
	checks+=1
	print("CHARGE_METER ","PASS " if ok else "FAIL ",label)
	if not ok: failures+=1
func _wait(n:int)->void:
	for i in n: await physics_frame
func _floor()->void:
	var body:=StaticBody3D.new()
	body.name="MeterFloor"
	body.position=Vector3(0,-.25,0)
	var col:=CollisionShape3D.new()
	var shape:=BoxShape3D.new()
	shape.size=Vector3(12,.5,8)
	col.shape=shape
	body.add_child(col)
	root.add_child(body)
func _actor(x:float,visible_meter:bool)->Node3D:
	var actor:=Robot.instantiate()
	actor.position=Vector3(x,.95,0)
	root.add_child(actor)
	actor.charge_feedback.visible=visible_meter
	actor.set_drive_input(0,0,0,false,true)
	return actor
func _charge_pair(a:Node3D,b:Node3D,held:bool)->void:
	a.set_drive_input(0,0,0,held,true)
	b.set_drive_input(0,0,0,held,true)
func _accurate(actor:Node3D)->bool:
	var meter:Node3D=actor.charge_feedback
	if not is_equal_approx(meter.last_charge,actor.charge) or meter.panels.size()!=4:
		return false
	for cells in meter.panels:
		if cells.size()!=4: return false
		for i in 4:
			var ratio:=clampf(actor.charge*4-i,0.,1.)
			var c:MeshInstance3D=cells[i]
			if c.visible!=(ratio>1e-5) or absf(c.scale.x-maxf(.001,ratio))>1e-5:
				return false
			var left:float=c.position.x-c.scale.x*.115*.5
			if ratio>.001 and absf(left-((i-1.5)*.145-.115*.5))>1e-5: return false
	return true
func _visual_only(n:Node)->bool:
	if n is CollisionObject3D or n is CollisionShape3D: return false
	for c in n.get_children():
		if not _visual_only(c): return false
	return true
func _run()->void:
	var backend:=Backend.inspect()
	print("CHARGE_METER_BACKEND ",JSON.stringify(backend))
	if not backend.verified_rapier: quit(2); return
	_floor()
	var a:=_actor(-2,true)
	var b:=_actor(2,false)
	await _wait(100)
	var m:Node3D=a.charge_feedback
	_check(a.grounded and b.grounded and _accurate(a) and a.charge==0.,"idle supported actor has dark four-sided meter")
	_check(m.get_parent()==a.core and _visual_only(m) and a.core.mass==10. and a.wheel.mass==24.,"all feedback nodes are noncolliding decoration of unchanged game bodies")
	_check(m.panels[0][0].mesh==m.panels[3][3].mesh,"shared cell mesh rather than unique heavy visuals")
	_charge_pair(a,b,true)
	await _wait(8)
	var short:float=a.charge
	_check(short>.1 and short<.3 and _accurate(a) and m.panels[0][0].visible and not m.panels[0][1].visible,"actual short held charge fills only part of first spatial cell")
	await _wait(15)
	var medium:float=a.charge
	_check(medium>.5 and medium<.8 and _accurate(a) and m.panels[0][1].visible and m.panels[0][2].visible and not m.panels[0][3].visible,"actual mid charge shows two full plus partial next cell")
	await _wait(25)
	_check(a.charge==1. and _accurate(a) and m.panels[0][3].visible and m.panels[0][0].material_override==m._full,"actual full charge lights all four cells and distinct full material")
	_check(is_equal_approx(a.charge,b.charge),"hidden meter receives same physically supported native charge")
	var ay:float=a.wheel.global_position.y
	var by:float=b.wheel.global_position.y
	_charge_pair(a,b,false)
	await _wait(3)
	_check(a.hops==1 and b.hops==1 and _accurate(a) and a.charge==0. and not m.panels[0][0].visible,"real release darkens cells immediately; genuine hop")
	_check(absf(a.last_hop_impulse-b.last_hop_impulse)<.001,"hidden and visible visual meter match applied gameplay impulse")
	var apex_a:=ay
	var apex_b:=by
	var witnessed_air:=false
	_charge_pair(a,b,true)
	for i in 28:
		await physics_frame
		apex_a=maxf(apex_a,a.wheel.global_position.y)
		apex_b=maxf(apex_b,b.wheel.global_position.y)
		if not a.grounded and a.wheel.get_contact_count()==0:
			witnessed_air=true
			if not _accurate(a) or a.charge!=0.: failures+=1; break
	_charge_pair(a,b,false)
	_check(witnessed_air and failures==0,"actual airborne held charge cannot light stale meter")
	_check(absf((apex_a-ay)-(apex_b-by))<.015 and apex_a-ay>.35,"visible and hidden meter share native airborne trajectory")
	await _wait(65)
	_charge_pair(a,b,true)
	await _wait(12)
	_check(a.charge>.15 and _accurate(a),"actual landed support can recharge brightly")
	_charge_pair(a,b,false)
	a.spawn_at(Transform3D(Basis.IDENTITY,Vector3(-2,.95,0)))
	_check(a.recover_pending and m.last_charge==0. and not m.panels[2][0].visible,"pending explicit game recovery clears visual before deferred reset")
	await _wait(3)
	_check(a.charge==0. and _accurate(a),"post-recovery gauge matches real reset charge")
	print("CHARGE_METER_RESULT ",JSON.stringify({"checks":checks,"failures":failures,"short":short,"medium":medium,"height_visible":apex_a-ay,"height_hidden":apex_b-by,"impulse":b.last_hop_impulse}))
	quit(1 if failures else 0)


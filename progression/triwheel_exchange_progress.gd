extends RefCounted
## Optional in-memory achievement for the native articulated tripod lab.
## Reads ordinary supported movement and real course contacts; no score,
## persistent save, controller, world transform or physics mutation.
const Course=preload("res://robot/triwheel_crab_course.gd")
const Crab=preload("res://robot/triwheel_crab.gd")
var phase:="DISABLED"
var actor_id:=0
var last_frame:=-1
var slot_ticks:=0
var bay_ticks:=0
var roof_ticks:=0
var rise_ticks:=0
var crest_ticks:=0
var descent_ticks:=0
func bind(actor:Node3D,enabled:bool)->void:
	actor_id=actor.get_instance_id() if is_instance_valid(actor) else 0
	phase="DISABLED" if not enabled else ("SLOT" if actor_id!=0 and actor.variable_stance else "FIXED")
	last_frame=-1
	slot_ticks=0;bay_ticks=0;roof_ticks=0;rise_ticks=0;crest_ticks=0;descent_ticks=0
func _three_supported(s:Dictionary)->bool:
	var supports:Vector3i=s.support_contacts
	return s.support_margin_valid and supports.x>0 and supports.y>0 and supports.z>0 and s.upright>.8
func _wheel_on(actor:Node3D,s:Dictionary,name:String)->bool:
	var supports:Vector3i=s.support_contacts
	for i in actor.wheels.size():
		if supports[i]<=0:continue
		# Pair the actual collider identity with the normal of this same
		# contact, not a side collision plus unrelated support elsewhere.
		var state:=PhysicsServer3D.body_get_direct_state(actor.wheels[i].get_rid())
		if state==null:continue
		for j in state.get_contact_count():
			if state.get_contact_local_normal(j).dot(Vector3.UP)<Crab.SUPPORT_MIN_UP:continue
			var body:=state.get_contact_collider_object(j) as StaticBody3D
			if is_instance_valid(body) and str(body.name)==name:return true
	return false
func sample(actor:Node3D,frame:int)->void:
	if phase in ["DISABLED","FIXED","INVALID","COMPLETE"]:return
	if not is_instance_valid(actor) or actor.get_instance_id()!=actor_id or not actor.variable_stance or actor.manual:
		phase="INVALID";return
	if frame==last_frame:return
	last_frame=frame
	var s:Dictionary=actor.get_motion_snapshot()
	var p:Vector3=s.position
	var v:Vector3=s.velocity
	var a:Vector3=s.stance_angles
	if not p.is_finite() or not v.is_finite() or not a.is_finite():
		phase="INVALID";return
	if not _three_supported(s):return
	var min_z:=INF
	for wheel in actor.wheels:min_z=minf(min_z,wheel.global_position.z)
	var narrow:=minf(a.x,minf(a.y,a.z))>=deg_to_rad(28.)
	var wide:=maxf(a.x,maxf(a.y,a.z))<=deg_to_rad(22.)
	var advancing:=v.z>.08
	match phase:
		"SLOT":
			if narrow and advancing and absf(p.x)<1.05 and p.z>=Course.NARROW_DISTANCE-Course.NARROW_LENGTH*.5 and p.z<=Course.NARROW_DISTANCE+Course.NARROW_LENGTH*.5:
				slot_ticks+=1
			if narrow and advancing and slot_ticks>=12 and absf(p.x)<1.8 and min_z>Course.NARROW_DISTANCE+Course.NARROW_LENGTH*.5+Crab.RADIUS:
				phase="BAY"
		"BAY":
			if wide and p.y<.76 and absf(p.x)<2.5 and min_z>Course.NARROW_DISTANCE+Course.NARROW_LENGTH*.5 and p.z>4.6 and p.z<Course.EXCHANGE_BEAM_Z-.6:
				bay_ticks+=1
			else:
				bay_ticks=0
			if bay_ticks>=8:phase="ROOF"
		"ROOF":
			var hit_beam:=false
			for body in actor.core.get_colliding_bodies():
				hit_beam=hit_beam or (is_instance_valid(body) and str(body.name)=="ClearanceBeam")
			if hit_beam:roof_ticks=0
			if wide and advancing and not hit_beam and absf(p.x)<2.5 and absf(p.z-Course.EXCHANGE_BEAM_Z)<.7:
				roof_ticks+=1
			if wide and advancing and not hit_beam and roof_ticks>=8 and absf(p.x)<2.5 and min_z>Course.EXCHANGE_BEAM_Z+Course.CLEARANCE_LENGTH*.5+Crab.RADIUS:
				phase="RISE"
		"RISE":
			if advancing and _wheel_on(actor,s,"ExchangeRise"):rise_ticks+=1
			if rise_ticks>=12:phase="CREST"
		"CREST":
			if advancing and _wheel_on(actor,s,"ExchangeCrest"):crest_ticks+=1
			if crest_ticks>=10:phase="DESCENT"
		"DESCENT":
			if advancing and _wheel_on(actor,s,"ExchangeDescent"):descent_ticks+=1
			if advancing and descent_ticks>=15 and min_z>Course.EXCHANGE_END and p.z>20.5 and absf(p.x)<3.0:
				phase="COMPLETE"
func snapshot()->Dictionary:
	return {"phase":phase,"slot_ticks":slot_ticks,"bay_ticks":bay_ticks,"roof_ticks":roof_ticks,"rise_ticks":rise_ticks,"crest_ticks":crest_ticks,"descent_ticks":descent_ticks}
func hint()->String:
	match phase:
		"SLOT":return "EXCHANGE 1/5 | 9 narrow/high, then S through the slot"
		"BAY":return "EXCHANGE 2/5 | Stop in the change bay; 7 wide/low"
		"ROOF":return "EXCHANGE 3/5 | S under the low beam, wheels clear"
		"RISE","CREST":return "EXCHANGE 4/5 | Roll up the rise and across the crest"
		"DESCENT":return "EXCHANGE 5/5 | Descend and clear the return apron"
		"COMPLETE":return "EXCHANGE COMPLETE | All five stations earned. N twice to retry"
		"FIXED":return "EXCHANGE | Articulated tripod required (V)"
		"INVALID":return "EXCHANGE | Fresh articulated attempt required (N twice)"
	return ""

extends SceneTree
const Lab=preload("res://core/triwheel_crab_lab.tscn")
const Course=preload("res://robot/triwheel_crab_course.gd")
const Crab=preload("res://robot/triwheel_crab.gd")
var checks:=0
var failed:=0
func _initialize()->void:run.call_deferred()
func check(ok:bool,label:String)->void:
	checks+=1;failed+=int(not ok);print(("PASS " if ok else "FAIL ")+label)
func ticks(n:int)->void:
	for i in n:await physics_frame
func key(code:Key,pressed:bool)->void:
	var e:=InputEventKey.new();e.physical_keycode=code;e.pressed=pressed;Input.parse_input_event(e);Input.flush_buffered_events()
func tap(code:Key)->void:
	key(code,true);await ticks(2);key(code,false);await ticks(2)
func phase(r:Node3D,beam:StaticBody3D,limit:int,target:float,stop_on_beam:=false)->Dictionary:
	var start:Vector3=r.core.global_position
	var minup:=1.0;var contact_ticks:=0;var hits:=0;var max_y:=start.y;var max_side:=0.0;var c:=0;var grade:=0;var descent:=0;var max_torque:=0.0
	key(KEY_S,true)
	for i in limit:
		await physics_frame;c=i+1
		var m:Dictionary=r.get_motion_snapshot()
		minup=minf(minup,m.upright);max_y=maxf(max_y,m.position.y);max_side=maxf(max_side,absf(m.position.x));contact_ticks+=int(m.support_margin_valid)
		for j in 3:max_torque=maxf(max_torque,absf(m.torques[j]))
		hits+=int(r.core.get_colliding_bodies().has(beam))
		for wheel in r.wheels:
			for body in wheel.get_colliding_bodies():
				if is_instance_valid(body):
					grade+=int(str(body.name)=="ExchangeRise" or str(body.name)=="ExchangeCrest")
					descent+=int(str(body.name)=="ExchangeDescent")
		if i%90==0:print("TRACE ",i," ",m.position," stance ",m.stance_target," ",m.upright)
		if stop_on_beam and hits>30:break
		if m.position.z>target:break
	key(KEY_S,false);await ticks(75)
	var m:Dictionary=r.get_motion_snapshot()
	var wheel_min_z:=INF
	for wheel in r.wheels:wheel_min_z=minf(wheel_min_z,wheel.global_position.z)
	return {"wheel_min_z":wheel_min_z,"start":str(start),"end":str(m.position),"z":m.position.z,"y":m.position.y,"x":m.position.x,"max_y":max_y,"minup":minup,"support":contact_ticks,"hits":hits,"ticks":c,"grade":grade,"descent":descent,"max_side":max_side,"max_torque":max_torque}
func exchange(lab:Node3D)->Dictionary:
	return lab.exchange_snapshot() if lab.has_method("exchange_snapshot") else {"phase":"ABSENT"}
func run()->void:
	check(PhysicsServer3D.get_class()=="RapierPhysicsServer3D","actual pinned Rapier")
	check(change_scene_to_file("res://core/triwheel_crab_lab.tscn")==OK,"normal lab scene");await scene_changed;await ticks(110)
	var lab=current_scene
	check(lab.get_node_or_null("StanceExchange")==null and lab.course_nodes.size()==2,"default original track unchanged")
	await tap(KEY_N);await ticks(120)
	var r:Node3D=lab.robot;var rid=r.core.get_rid()
	check(lab.narrow_course and is_instance_valid(lab.get_node_or_null("NarrowServicePassage")) and is_instance_valid(lab.get_node_or_null("StanceExchange")) and not r.manual and lab.telemetry.text.contains("change bay (7)") and lab.telemetry.text.contains("STANCE EXCHANGE"),"ordinary N opens connected exchange world and instructions")
	check(exchange(lab).phase=="SLOT" and lab.telemetry.text.contains("EXCHANGE 1/5"),"fresh optional objective visibly starts at slot")
	var beam:StaticBody3D=lab.get_node("StanceExchange/ServiceClearance/ClearanceBeam")
	await tap(KEY_T);await tap(KEY_H);await tap(KEY_9);await ticks(320)
	var first:=await phase(r,beam,400,6.0)
	print("FIRST ",JSON.stringify(first))
	check(first.z>5.8 and first.z<7.0 and first.wheel_min_z>Course.NARROW_DISTANCE+Course.NARROW_LENGTH*.5+Crab.RADIUS and first.minup>.9 and r.get_motion_snapshot().stance_target==1.0,"ordinary narrow stance clears initial slot into change bay")
	print("GOAL FIRST ",JSON.stringify(exchange(lab)))
	check(exchange(lab).phase=="BAY" and lab.telemetry.text.contains("EXCHANGE 2/5"),"native supported narrow slot earns change bay")
	var wrong:=await phase(r,beam,220,12.0,true)
	print("WRONG ",JSON.stringify(wrong))
	check(wrong.hits>20 and wrong.z<Course.EXCHANGE_BEAM_Z-.4,"same narrow/high actor physically stopped at low beam")
	check(exchange(lab).phase=="BAY" and not lab.telemetry.text.contains("EXCHANGE COMPLETE"),"wrong high stance cannot earn beam or completion")
	# Back away with ordinary W, then widen in the bay without reset.
	key(KEY_W,true);await ticks(100);key(KEY_W,false);await ticks(90)
	var backoff:Vector3=r.core.global_position
	print("BACK ",backoff)
	await tap(KEY_7);await ticks(320)
	var low:Vector3=r.core.global_position
	check(low.y<.75 and low.z>4.6 and low.z<Course.EXCHANGE_BEAM_Z-.6,"same actor widens/lowers outside roof")
	check(exchange(lab).phase=="ROOF" and lab.telemetry.text.contains("EXCHANGE 3/5"),"actual wide change in bay earns roof guidance")
	var good:=await phase(r,beam,850,20.65)
	print("FINAL ",JSON.stringify(good))
	check(good.z>20.5 and good.wheel_min_z>Course.EXCHANGE_END and good.hits==0 and good.grade>20 and good.descent>20 and good.max_y>low.y+.26 and good.y<low.y+.18 and good.minup>.8,"low stance clears roof, rises and descends actual connected grade")
	check(rid==r.core.get_rid() and not r.manual and good.max_torque<=Crab.MOTOR_LIMIT+.001 and absf(good.x)<2.5,"same ordinary physical actor and bounded drive")
	print("GOAL FINAL ",JSON.stringify(exchange(lab)))
	var receipt:=exchange(lab)
	check(receipt.phase=="COMPLETE" and receipt.get("slot_ticks",0)>=12 and receipt.get("roof_ticks",0)>=8 and receipt.get("rise_ticks",0)>=12 and receipt.get("crest_ticks",0)>=10 and receipt.get("descent_ticks",0)>=15 and lab.telemetry.text.contains("EXCHANGE COMPLETE"),"same ordinary actor earns actual ordered five-station completion")
	await tap(KEY_N);await ticks(80)
	check(lab.get_node_or_null("StanceExchange")==null and lab.course_nodes.size()==2 and not lab.narrow_course and lab.course_nodes[0].has_node("Grade") and is_instance_valid(lab.get_node_or_null("ServiceClearance")),"ordinary N restores original track")
	check(exchange(lab).phase=="DISABLED" and not lab.telemetry.text.contains("EXCHANGE COMPLETE"),"track change clears prior optional result")
	await tap(KEY_N);await ticks(80)
	check(exchange(lab).phase=="SLOT" and lab.telemetry.text.contains("EXCHANGE 1/5"),"fresh same track cannot inherit the previous award")
	await tap(KEY_V);await ticks(80)
	check(exchange(lab).phase=="FIXED" and lab.telemetry.text.contains("Articulated tripod required"),"fixed experimental actor cannot earn articulated objective")
	print("EXCHANGE_RESULT ",checks-failed,"/",checks);quit(1 if failed else 0)

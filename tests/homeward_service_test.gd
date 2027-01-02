extends SceneTree
const Yard=preload("res://districts/dismantling_yard.tscn")
const Robot=preload("res://robot/roll_robot.tscn")
const Progress=preload("res://progression/yard_progression.gd")
const Store=preload("res://save/progression_store.gd")
var checks:=0
var fails:=0
var yard:Node3D
var robot:Node3D
var progress:Node
var save_path:String
var serial:=0
var path_len:=0.
var max_step:=0.
var max_stage:=0
var last_pos:=Vector3.ZERO
func _initialize()->void:run.call_deferred()
func check(ok:bool,label:String)->void:
	checks+=1;fails+=int(not ok);print(("PASS " if ok else "FAIL ")+label)
func ticks(n:int)->void:
	for i in n:await physics_frame
func fixture(pos:Vector3,angle:float,earned:bool)->void:
	serial+=1
	save_path="user://homeward-native-%d-%d.json" % [OS.get_process_id(),serial]
	if earned:
		var data:=Store.fresh()
		data.summit_earned=true;data.balance=55;data.completed={"west":1};data.bests={"west:100":55}
		check(Store.write(save_path,data)==OK,"prior bank fixture durably written")
	yard=Yard.instantiate();root.add_child(yard)
	robot=Robot.instantiate();robot.transform=Transform3D(Basis(Vector3.UP,angle),pos);root.add_child(robot)
	yard.bind_player(robot.core)
	progress=Progress.new();root.add_child(progress);progress.bind(yard,robot,save_path);yard.bind_shortcut(robot,progress)
	robot.set_drive_input(0,0,0,false,true)
	await ticks(100)
func close_fixture()->void:
	progress.queue_free();robot.queue_free();yard.queue_free();await ticks(4)
func go(target:Vector2,throttle:float,limit:=2200,tolerance:=1.0,approach:=false)->bool:
	for i in limit:
		await physics_frame
		var p:Vector3=robot.wheel.global_position
		var delta:=target-Vector2(p.x,p.z)
		if delta.length()<tolerance:
			print("HOMEWARD waypoint ",target," pos ",p," supported ",progress._homeward.next_index)
			return true
		var e:=wrapf(atan2(delta.x,-delta.y)-atan2(robot.heading.x,-robot.heading.z),-PI,PI)
		var slow:=approach and delta.length()<6.0
		robot.set_drive_input((minf(throttle,.10) if slow else throttle)*maxf(0.,cos(e)),clampf(e*1.8,-1,1),0,false,absf(e)>.7 or (slow and robot.core.linear_velocity.length()>.95))
		if i%300==0:print("HOMEWARD drive ",i," ",p," stage ",progress._homeward.next_index)
	return false
func turn(target:Vector2)->void:
	robot.set_drive_input(0,0,0,false,true);await ticks(100)
	for i in 400:
		await physics_frame
		var p:Vector3=robot.wheel.global_position
		var d:=target-Vector2(p.x,p.z)
		var e:=wrapf(atan2(d.x,-d.y)-atan2(robot.heading.x,-robot.heading.z),-PI,PI)
		robot.set_pivot_input(true)
		robot.set_drive_input(0,clampf(e*1.8,-1,1),0,false,false)
		if absf(e)<.025:break
	robot.set_pivot_input(false)
	robot.set_drive_input(0,0,0,false,true);await ticks(50)
func run()->void:
	check(PhysicsServer3D.get_class().to_lower().contains("rapier"),"actual native Rapier")
	await fixture(Vector3(-3.3,1.25,-110),PI/2,false)
	check(robot.grounded and progress._homeward.next_index==0 and progress.data.completed.is_empty(),"actual finish support cannot arm without a bank")
	await close_fixture()
	await fixture(Vector3(-23,1.25+1.05,-77),PI,true)
	check(robot.grounded and progress._homeward.next_index==0 and progress.data.balance==55,"supported mid-route start cannot arm or reward")
	await close_fixture()
	await fixture(Vector3(-3.3,1.25,-110),PI/2,true)
	var partial:=await go(Vector2(-12,-110),.28,1100,1.0,true)
	check(partial and progress._homeward.next_index>=2,"actual partial return reaches first deck")
	robot.manual_input=false
	var recover:=InputEventKey.new();recover.physical_keycode=KEY_R;recover.pressed=true
	Input.parse_input_event(recover);Input.flush_buffered_events();await ticks(2)
	recover.pressed=false;Input.parse_input_event(recover);Input.flush_buffered_events();await ticks(100)
	check(robot.recoveries==1 and progress._homeward.next_index<=1 and progress.data.balance==55 and not progress._homeward_held,"ordinary recovery discards partial route, previous bank unchanged")
	await close_fixture()
	await fixture(Vector3(-3.3,1.25,-110),PI/2,true)
	check(robot.grounded and progress._homeward.next_index==1 and progress.data.balance==55,"actual finish armed from prior durable bank")
	last_pos=robot.wheel.global_position;path_len=0.;max_step=0.;max_stage=0
	robot.motion_sample.connect(func(_snapshot:Dictionary):
		var p:Vector3=robot.wheel.global_position
		var step:=p.distance_to(last_pos)
		path_len+=step;max_step=maxf(max_step,step);last_pos=p
		max_stage=maxi(max_stage,progress._homeward.next_index))
	check(progress.service_navigation_text("Homeward").contains("Gallery Finish Link"),"read-only navigation points to actual first return deck")
	var south:=await go(Vector2(-23,-110),.28,2200,.55,true)
	await turn(Vector2(-23,-6))
	var mid:=await go(Vector2(-23,-37),.8,3500,.8)
	var north:=await go(Vector2(-23,4),.35,2600,.55,true)
	check(south and mid and north and robot.recoveries==0 and progress._homeward.next_index>=9,"real return deck sequence reached north turning pad with no reset")
	var tmp:=ProjectSettings.globalize_path(save_path)+".tmp"
	check(DirAccess.make_dir_absolute(tmp)==OK,"isolated save blocker installed before physical finish")
	await turn(Vector2(-2,4))
	var home:=await go(Vector2(-2,4),.28,2300,.8,true)
	robot.set_drive_input(0,0,0,false,true);await ticks(50)
	check(home and robot.grounded and robot.recoveries==0,"actual continuous gallery reached original maintenance apron")
	check(path_len>=120.0 and max_step<.5 and max_stage==11,"all eleven ordered supports and continuous physical travelled distance")
	check(progress._homeward_held and progress.data.balance==55 and Store.HOMEWARD_SERVICE_ID not in progress.data.unlocks,"save failure holds physically earned reward without credit")
	var old:=Store.read(save_path)
	check(old.ok and old.data.balance==55 and Store.HOMEWARD_SERVICE_ID not in old.data.unlocks,"original bank bytes retain prior durable state")
	check(DirAccess.remove_absolute(tmp)==OK,"removed only test fixture save blocker")
	var event:=InputEventKey.new();event.physical_keycode=KEY_U;event.pressed=true
	Input.parse_input_event(event);Input.flush_buffered_events();await ticks(8)
	check(not progress._homeward_held and progress.data.balance==75 and Store.HOMEWARD_SERVICE_ID in progress.data.unlocks,"ordinary U retries accepted return once and durably credits 20")
	var saved:=Store.read(save_path)
	check(saved.ok and saved.data.balance==75 and saved.data.completed=={"west":1} and saved.data.bests=={"west:100":55} and saved.data.unlocks==[Store.HOMEWARD_SERVICE_ID],"reopened save preserves original route counts/PB and only adds badge/reward")
	Input.parse_input_event(event);Input.flush_buffered_events();await ticks(8)
	check(progress.data.balance==75 and progress.display_text().contains("Homeward: certified"),"repeat U cannot duplicate credit; status reflects durable badge")
	print("HOMEWARD_RESULT ",JSON.stringify({"checks":checks,"fails":fails,"balance":progress.data.balance,"position":str(robot.wheel.global_position),"recoveries":robot.recoveries,"path_m":path_len,"max_step":max_step,"max_stage":max_stage,"unlock":progress.data.unlocks}))
	await close_fixture()
	quit(1 if fails else 0)

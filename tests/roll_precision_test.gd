extends SceneTree
const World = preload("res://world/yard_play.tscn")
var checks:=0
var fails:=0
var game:Node
var markers:Array[String]=[]
var banks:=0
func _initialize() -> void: call_deferred("run")
func check(label:String,ok:bool) -> void:
	checks+=1;fails+=int(not ok);print(("PASS " if ok else "FAIL ")+label)
func key(code:Key,down:bool) -> void:
	var ev:=InputEventKey.new()
	ev.physical_keycode=code
	ev.pressed=down
	Input.parse_input_event(ev)
	Input.flush_buffered_events()
func ticks(n:int)->void:
	for i in n: await physics_frame
func reset()->void:
	for k:Key in [KEY_W,KEY_A,KEY_D,KEY_S,KEY_T,KEY_H,KEY_SHIFT,KEY_C,KEY_SPACE]:key(k,false)
	key(KEY_R,true);await ticks(2);key(KEY_R,false);await ticks(110)
func measure(precise:bool)->Dictionary:
	var robot=game.robot
	var start:Vector3=robot.core.global_position
	key(KEY_T,precise);key(KEY_W,true)
	var peak:=0.0
	var active:=0
	for i in 150:
		await physics_frame
		peak=maxf(peak,robot.core.linear_velocity.length())
		active+=int(robot.precision_active)
	var delta:Vector3=robot.core.global_position-start
	key(KEY_W,false);key(KEY_T,false)
	return {"peak":peak,"distance":delta.length(),"active":active}
func run()->void:
	check("actual native Rapier",PhysicsServer3D.get_class().to_lower().contains("rapier"))
	game=World.instantiate()
	root.add_child(game)
	await ticks(120)
	var robot=game.robot
	var progress:Node
	for child in game.get_children():
		if child.get_script() and child.get_script().resource_path=="res://progression/yard_progression.gd": progress=child
	check("fresh isolated ordinary yard", progress.data.balance==0 and not robot.manual_input)
	var stock:=await measure(false)
	await reset()
	var precise:=await measure(true)
	check("held T real slower contact travel",precise.active>140 and precise.peak<stock.peak*.75 and precise.distance>2.0 and stock.distance>precise.distance)
	check("ordinary default doesn't enter precision",stock.active==0)
	await reset()
	key(KEY_W,true);key(KEY_T,true);key(KEY_H,true)
	await ticks(60)
	check("deliberate T wins over H on support",robot.precision_active and not robot.overdrive_active)
	key(KEY_SHIFT,true);await ticks(5)
	check("ordinary brake wins",not robot.precision_active and not robot.overdrive_active and robot.brake)
	key(KEY_SHIFT,false);key(KEY_H,false)
	key(KEY_C,true);await ticks(20)
	check("slide command disables precision",not robot.precision_active)
	key(KEY_C,false)
	key(KEY_SPACE,true);await ticks(35)
	check("charging disables precision",not robot.precision_active)
	key(KEY_SPACE,false)
	var air:=0
	var air_precision:=0
	for i in 70:
		await physics_frame
		if not robot.grounded:
			air+=1;air_precision+=int(robot.precision_active)
	check("native air cannot enable slower contact mode",air>0 and air_precision==0)
	await reset()
	game.yard.marker_reached.connect(func(id:String,_k:String,_s:Dictionary):markers.append(id))
	progress.banked.connect(func(_id,_points):banks+=1)
	# Ordinary held W+T, only A/D early steering for the real west branch.
	# No pulse braking, manual adapter, pose driving or scoring override.
	var a_down:=false
	var d_down:=false
	key(KEY_T,true);key(KEY_W,true)
	var n:=0
	var active:=0
	var peak:=0.0
	var max_y:=0.0
	for i in 5400:
		var at:Vector3=robot.core.global_position
		var target_x:float=0.0 if at.z>-34 else (-1.5 if at.z>-47 else -3.3)
		var desired:=atan2(target_x-at.x,12.0)
		var err:=wrapf(desired-atan2(robot.heading.x,-robot.heading.z),-PI,PI)
		var next_a:bool=err<-.065 and i%8<int(clampf(absf(err)*10,1,8))
		var next_d:bool=err>.065 and i%8<int(clampf(absf(err)*10,1,8))
		if a_down!=next_a: key(KEY_A,next_a);a_down=next_a
		if d_down!=next_d: key(KEY_D,next_d);d_down=next_d
		await physics_frame
		n+=1;active+=int(robot.precision_active)
		peak=maxf(peak,robot.core.linear_velocity.length());max_y=maxf(max_y,robot.core.global_position.y)
		if banks>0:break
	for k:Key in [KEY_W,KEY_T,KEY_A,KEY_D]:key(k,false)
	key(KEY_SHIFT,true);await ticks(60);key(KEY_SHIFT,false)
	check("held precision reaches real summit and west finish", "yard_summit" in markers and "yard_west_exit" in markers and max_y>3.5)
	check("legitimate precision lap earns once",banks==1 and progress.data.balance>=30 and not robot.manual_input and active>n*.85)
	check("release returns ordinary grip and HUD",not robot.precision_active and not robot.overdrive_active)
	print("PRECISION_RECEIPT ",JSON.stringify({"stock":stock,"precision":precise,"air":air,"route_ticks":n,"contact_precision_ticks":active,"route_peak":peak,"max_y":max_y,"bank":progress.data.balance,"markers":markers,"checks":checks,"fails":fails}))
	quit(1 if fails else 0)

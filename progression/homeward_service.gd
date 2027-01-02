extends RefCounted
## Once-only physical homeward receipt. Observes the existing exact native
## player wheel and real authored return decks, never controls or teleports.
const DECKS := ["finish","gallery_finish_link","gallery_south_turn","gallery_south_ramp",
	"gallery_sorting","gallery_north_ramp","gallery_low_tunnel","gallery_home_ramp",
	"gallery_north_turn","gallery_home_link","opening"]
const MIN_DISTANCE := 120.0
var next_index:=0
var last_tick:=-1
var previous:=Vector3.ZERO
var distance:=0.0
var gap_ticks:=0
var wheel_id:=0
var finish_frame:=-1
var deck_ids:Array[int]=[]

func reset()->void:
	next_index=0;last_tick=-1;previous=Vector3.ZERO;distance=0.0;gap_ticks=0;wheel_id=0;finish_frame=-1
	deck_ids.clear()

func _body(yard:Node3D,id:String)->Node3D:
	var record:Dictionary=yard.surfaces.get(id,{})
	var b:Variant=record.get("body")
	return b if is_instance_valid(b) and b.is_inside_tree() and not b.is_queued_for_deletion() and b.collision_layer!=0 else null

func observe(yard:Node3D,robot:Node3D,snapshot:Dictionary,frame:int)->void:
	if finish_frame>=0:return
	if not is_instance_valid(yard) or not is_instance_valid(robot.wheel) or not snapshot.get("active",false):
		reset();return
	var wheel:RigidBody3D=robot.wheel
	var p:Vector3=yard.to_local(wheel.global_position)
	var contacts:Array=wheel.get_colliding_bodies()
	if not p.is_finite() or not snapshot.get("position",Vector3(INF,INF,INF)).is_finite():
		reset();return
	var bodies:Array[Node3D]=[]
	var ids:Array[int]=[]
	for name_:String in DECKS:
		var b:=_body(yard,name_)
		if not is_instance_valid(b):
			reset();return
		bodies.append(b);ids.append(b.get_instance_id())
	var supported:bool=snapshot.get("grounded",false) and snapshot.get("upright",0.0)>.7
	if next_index==0:
		# Begin only on the wide original finish pad, not an intersection of
		# the first return deck or an arbitrary later point.
		if not supported or bodies[0] not in contacts or p.x< -8.0 or p.x>8.0 or p.z> -104.0 or p.z< -114.0:
			return
		next_index=1;wheel_id=wheel.get_instance_id();deck_ids=ids;last_tick=snapshot.tick;previous=p
		return
	if wheel_id!=wheel.get_instance_id() or deck_ids!=ids or snapshot.tick<=last_tick or snapshot.tick-last_tick>2 or p.distance_to(previous)>2.0:
		reset();return
	distance+=p.distance_to(previous)
	previous=p;last_tick=snapshot.tick
	# Sequential native supports; adjacent surfaces can share a seam. Do
	# not synthesize crossings from position or count a remote deck by name.
	while supported and next_index<DECKS.size() and bodies[next_index] in contacts:
		next_index+=1
	var current_support:=false
	for i in range(maxi(0,next_index-2),mini(DECKS.size(),next_index+1)):
		if bodies[i] in contacts:current_support=true
	gap_ticks=0 if current_support else gap_ticks+1
	if gap_ticks>120:
		reset();return
	if next_index==DECKS.size() and supported and bodies.back() in contacts and p.x>=-3.5 and p.x<=4.0 and p.z>=-2.0 and p.z<=8.0 and distance>=MIN_DISTANCE:
		finish_frame=frame

func description()->String:
	if finish_frame>=0:return "Homeward finish; checking durable bank"
	if next_index==0:return "After descent, return west from Finish through Sorting Gallery"
	return "Homeward: %d/%d supports • %s" % [next_index,DECKS.size(),("maintenance apron" if next_index==DECKS.size() else DECKS[next_index].replace("_"," "))]

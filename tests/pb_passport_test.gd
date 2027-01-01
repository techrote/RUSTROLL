extends SceneTree
## Actual native game HUD browsing a validated historical fixture. No
## synthetic route/score events are emitted and browsing is read-only.
const Backend=preload("res://core/backend_probe.gd")
const Yard=preload("res://districts/dismantling_yard.tscn")
const Robot=preload("res://robot/roll_robot.tscn")
const Progress=preload("res://progression/yard_progression.gd")
const Store=preload("res://save/progression_store.gd")
const HUD=preload("res://ui/progression_hud.gd")
const Passport=preload("res://ui/pb_passport.gd")
var checks:=0
var failures:=0
func _initialize()->void: call_deferred("_run")
func _check(ok:bool,label:String)->void:
	checks+=1
	print("PB_PASSPORT ","PASS " if ok else "FAIL ",label)
	if not ok: failures+=1
func _wait(n:int)->void:
	for i in n: await physics_frame
func _tap(code:int,modifier:bool=false,echo:bool=false)->void:
	for pressed in [true,false]:
		var ev:=InputEventKey.new()
		ev.keycode=code
		ev.physical_keycode=code
		ev.pressed=pressed
		ev.ctrl_pressed=modifier
		ev.echo=pressed and echo
		Input.parse_input_event(ev)
		Input.flush_buffered_events()
	await _wait(3)
func _session(path:String)->Dictionary:
	var yard:=Yard.instantiate()
	root.add_child(yard)
	var robot:=Robot.instantiate()
	robot.position=yard.START
	root.add_child(robot)
	yard.bind_player(robot.core)
	robot.set_drive_input(0,0,0,false,true)
	var progress:=Progress.new()
	root.add_child(progress)
	progress.bind(yard,robot,path)
	var hud:=HUD.new()
	root.add_child(hud)
	hud.attach(progress)
	return {"yard":yard,"robot":robot,"progress":progress,"hud":hud}
func _dispose(s:Dictionary)->void:
	s.hud.free()
	s.progress.free()
	s.robot.free()
	s.yard.free()
func _run()->void:
	var backend:=Backend.inspect()
	print("PB_PASSPORT_BACKEND ",JSON.stringify(backend))
	if not backend.verified_rapier: quit(2);return
	var path:="user://pb-passport-%d-%d.json"%[OS.get_process_id(),Time.get_ticks_usec()]
	var data:=Store.fresh()
	data.balance=90
	data.summit_earned=true
	data.completed={"west":3,"east":2}
	data.bests={"west:100":60,"west:100:skid":80,"west:100:skid-serviced":96,"west:100:legacy":120,"west:50":95,
		"west:75:skid":110,"west:50:skid":110,"west:50:skid-serviced":93,"east:70:legacy":200,"east:100:skid":65,"east:50:skid-serviced":82}
	_check(Store.write(path,data)==OK and Store.read(path).ok,"valid versioned historical fixture persisted through actual store")
	var bytes:=FileAccess.get_file_as_string(path)
	var s:=_session(path)
	var progress:Node=s.progress
	var robot:Node3D=s.robot
	var hud:Label=s.hud
	await _wait(60)
	_check(robot.grounded and "F2 PB passport" in hud.text and "P track [Auto]" in hud.text and hud.passport_mode==0,"native supported game actor with existing normal HUD and discoverable F2")
	await _tap(KEY_F2,true)
	await _tap(KEY_F2,false,true)
	_check(hud.passport_mode==0,"modified and echo F2 leave UI unchanged")
	await _tap(KEY_F2)
	_check(hud.passport_mode==1 and "exact 100% assist" in hud.text and "West | Bare 60 · Skid 80 · Serviced 96 · Legacy (unknown) 120" in hud.text,"current assist exact real historical families, legacy separately shown")
	_check("East | Bare — · Skid 65 · Serviced — · Legacy (unknown) —" in hud.text and "Next: bank bare wheel for +15" in hud.text and "Equipment mastery earned" in hud.text,"missing bare family and completed opposite mastery are explicit; legacy never counts")
	robot.set_assist_profile(.5)
	await _wait(3)
	_check("exact 50% assist" in hud.text and "West | Bare 95 · Skid 110 · Serviced 93 · Legacy (unknown) —" in hud.text and "East | Bare — · Skid — · Serviced 82" in hud.text,"live exact assistance switch segregates matching records")
	await _tap(KEY_F2)
	_check(hud.passport_mode==2 and "best by equipment across assists" in hud.text and "not head-to-head" in hud.text,"F2 advances to explicitly cross-assistance ledger")
	_check("West | Bare 95 (50%) · Skid 110 (50%) · Serviced 96 (100%) · Legacy (unknown) 120 (100%)" in hud.text,"all-assist winners carry exact source aid and lower-aid tie is deterministic")
	_check("East | Bare — · Skid 65 (100%) · Serviced 82 (50%) · Legacy (unknown) 200 (70%)" in hud.text and "Next: bank bare wheel for +15" in hud.text,"higher legacy score does not falsely earn bare mastery")
	print("PB_PASSPORT_SAMPLE ",hud.text.replace("\n"," | "))
	_check("Only banked PBs; pending/held results excluded" in hud.text and "Bank 90" in hud.text and FileAccess.get_file_as_string(path)==bytes and progress.data.bests==data.bests,"view-only pages retain original durable bytes, records and spend balance")
	_check(Passport.best_record({},"west","bare").is_empty() and Passport.mastery_text(0,15).contains("bare AND skid-family"),"empty record set shows no fabricated PB and both missing families")
	await _tap(KEY_F2)
	_check(hud.passport_mode==0 and "P track [Auto]" in hud.text and "F2 PB passport" in hud.text,"third F2 restores normal progression and service guidance")
	await _tap(KEY_P)
	_check("P track [Scrap]" in hud.text and FileAccess.get_file_as_string(path)==bytes,"existing independent P service focus still works, no durable write")
	_dispose(s)
	await _wait(3)
	var invalid:=path+".invalid"
	var bad:=FileAccess.open(invalid,FileAccess.WRITE)
	bad.store_string("{invalid")
	bad.close()
	s=_session(invalid)
	hud=s.hud
	await _wait(3)
	await _tap(KEY_F2)
	_check(hud.passport_mode==1 and "PB passport unavailable" in hud.text and "original preserved" in hud.text and FileAccess.get_file_as_string(invalid)=="{invalid","actual corrupt save fails closed, not a fabricated zero record")
	_dispose(s)
	print("PB_PASSPORT_RESULT ",checks-failures,"/",checks)
	quit(1 if failures else 0)


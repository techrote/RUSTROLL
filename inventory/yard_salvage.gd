extends Node3D
## Two finite authored identities, one carry slot, two actual workshop bays.
## Existing finite skid identity can transfer into the robot’s physical socket.
const Store = preload("res://save/salvage_store.gd")
const NavigationCue = preload("res://ui/navigation_cue.gd")
# The Yard uses the number row for custody. G/H/K are now locomotion
# controls (pivot, overdrive, air pitch), not salvage aliases.
const COLLECT_KEY := KEY_1
const RELEASE_KEY := KEY_2
const SKID_KEY := KEY_3
const PICK_REACH := 1.45
const SHAPE_SIZE := Vector3(0.54, 0.34, 0.44)
const SKID_SIZE := Vector3(0.68, 0.24, 0.42)
# Full pad service restores actual contact stock, not merely a stat.
const SERVICED_SKID_SIZE := Vector3(0.68, 0.30, 0.52)
const SERVICE_COMPLETE := 1.0
# Deliberately severe compared with ordinary braking and shoe scraping.
const BREAK_APPROACH_SPEED := 4.0
const BREAK_SPEED_LOSS := 2.5
const IMPACT_WEAR := 0.33
# The eastern Collector road reaches X=91.35 including its half-width.
# Keep the existing west/fall/Z guards; allow the authored east road and margin.
const RECOVERY_EAST_X := 96.0
# Extend away from the chassis to preserve the original socket clearance.
const SERVICED_SKID_OFFSET := Vector3(0, 0, 0.05)
var robot: Node3D
var body: RigidBody3D # Original roller alias retained for old test harness.
var data: Dictionary # Original roller record alias.
var roster: Dictionary
var bodies := {}
var shapes := {}
var path: String
var enabled := false
var notice := ""
var _checkpoint_ticks := 0
var _pickup_cues := {}
var _exchange_cue := ""
var _carried_cue_id := ""
var _release_cue := ""
var _park_cue := ""
var _service_access: Callable
var _previous_skid_velocity := Vector3.ZERO
var _skid_sample_valid := false

func bind(owner_robot: Node3D, save_path: String, service_access := Callable()) -> bool:
	if enabled or not bodies.is_empty():
		return false
	robot = owner_robot
	path = save_path
	_service_access = service_access
	var result := Store.read(path)
	if not result.ok:
		notice = result.reason + "; original preserved. Salvage unavailable."
		return false
	# Publish new or migrated roster exactly once before exposing any bodies.
	if result.reason != "loaded" and Store.write(path, result.roster) != OK:
		notice = "Custody initialization failed; stock not exposed."
		return false
	roster = result.roster
	data = roster.parts[0]
	for id in Store.IDS:
		_make_bays(id)
		var item := RigidBody3D.new()
		item.name = id
		item.add_to_group("rustroll_salvage")
		item.set_meta("part_id", id)
		item.mass = 1.8 if id == Store.ID else 1.2
		item.continuous_cd = true
		var collider := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = SHAPE_SIZE if id == Store.ID else SKID_SIZE
		collider.shape = shape
		collider.name = "Shape"
		item.add_child(collider)
		if id == Store.ID:
			_box(item, SHAPE_SIZE, Vector3.ZERO, Color("#b47736"))
			_box(item, Vector3(0.48,0.22,0.46), Vector3.ZERO, Color("#363b3d"))
			_box(item, Vector3(0.16,0.35,0.46), Vector3.ZERO, Color("#d4ac57"))
		else:
			_box(item, SKID_SIZE, Vector3.ZERO, Color("#526e69"))
			_box(item, Vector3(0.60,0.12,0.44), Vector3(0,-0.06,0), Color("#9fa995"))
		add_child(item)
		bodies[id] = item
		shapes[id] = shape
		if id == Store.SKID_ID:
			_set_skid_geometry()
		_apply_record(id)
	body = bodies[Store.ID]
	enabled = true
	robot.recovery_started.connect(checkpoint)
	robot.recovery_started.connect(_forget_skid_sample)
	return true

func _part(id: String) -> Dictionary:
	return roster.parts[Store.IDS.find(id)]

func carried_id() -> String:
	if not enabled:
		return ""
	for id in Store.IDS:
		if _part(id).state == "carried":
			return id
	return ""

func _box(parent: Node3D, size: Vector3, offset: Vector3, color: Color) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.metallic = 0.45
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = mat
	instance.position = offset
	parent.add_child(instance)

func _make_bays(id: String) -> void:
	var tray := Node3D.new()
	tray.name = "RecoveryTray_" + id
	add_child(tray)
	tray.global_position = Store.tray_slot(id) - Vector3(0,0.45,0)
	_box(tray, Vector3(1.25,0.025,1.20), Vector3(0,0.015,0), Color("#c99a32"))
	for side in [-1.0,1.0]:
		var rim := StaticBody3D.new()
		rim.position = Vector3(side*0.64,0.095,0)
		rim.collision_layer = 1
		rim.collision_mask = 0
		tray.add_child(rim)
		var col := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = Vector3(0.12,0.19,1.25)
		col.shape = shape
		rim.add_child(col)
		_box(rim,shape.size,Vector3.ZERO,Color("#5b654b"))
	var rack := Node3D.new()
	rack.name = "WorkshopBay_" + id
	add_child(rack)
	rack.global_position = Store.workshop_slot(id) - Vector3(0,0.28,0)
	_box(rack,Vector3(1.2,0.10,1.1),Vector3(0,0.05,0),Color("#4e726c"))
	for side in [-1.0,1.0]:
		_box(rack,Vector3(0.08,0.16,1.1),Vector3(side*0.54,0.12,0),Color("#b9cb9c"))

func _write(next: Dictionary) -> bool:
	var err := Store.write(path,next)
	if err != OK:
		notice = "Custody write failed (%d); item not transacted." % err
		return false
	roster = next
	data = roster.parts[0]
	notice = ""
	return true

func _snapshot() -> Dictionary:
	var next := roster.duplicate(true)
	for id in Store.IDS:
		var rec := _part(id)
		if rec.state in ["loose","tray"]:
			var item: RigidBody3D = bodies[id]
			next.parts[Store.IDS.find(id)] = Store.record(rec.state,item.global_transform,rec.condition,item.linear_velocity,item.angular_velocity,id)
	return next

func _transfer(id: String, state: String, pose: Transform3D, velocity := Vector3.ZERO) -> bool:
	var next := _snapshot()
	next.parts[Store.IDS.find(id)] = Store.record(state,pose,_part(id).condition,velocity,Vector3.ZERO,id)
	if not _write(next):
		return false
	_apply_record(id)
	_carried_cue_id = ""
	return true

func _apply_record(id: String) -> void:
	var item: RigidBody3D = bodies[id]
	var rec := _part(id)
	if id == Store.SKID_ID and robot.mounted_skid == item and rec.state != "mounted":
		robot.remove_skid(item)
	if rec.state == "mounted":
		item.freeze = true
		item.visible = false
		item.collision_layer = 0
		item.collision_mask = 0
		item.linear_velocity = Vector3.ZERO
		item.angular_velocity = Vector3.ZERO
		robot.fit_skid(item)
		return
	item.global_transform = Store.pose(rec)
	var withheld: bool = rec.state in ["carried","recovery_pending"]
	item.visible = not withheld
	item.freeze = withheld or rec.state == "stored"
	item.collision_layer = 0 if withheld else 8
	item.collision_mask = 0 if withheld else 1|2|4|8
	item.linear_velocity = Store.vector(rec.velocity)
	item.angular_velocity = Store.vector(rec.spin)
	item.sleeping = false

# Same live physical gate used by collect; HUD samples this only on physics ticks.
func _pickup_status(id: String) -> String:
	if not enabled or not bodies.has(id) or _part(id).state in ["carried","mounted","recovery_pending"] or not robot.is_active_player():
		return "unavailable"
	var item: RigidBody3D = bodies[id]
	if robot.core.global_position.distance_to(item.global_position) > PICK_REACH:
		return "approach"
	if robot.core.linear_velocity.length() > 2.0:
		return "slow down"
	if item.linear_velocity.length() > 1.5:
		return "let part settle"
	var ray := PhysicsRayQueryParameters3D.create(robot.core.global_position,item.global_position,1)
	return "ready" if get_world_3d().direct_space_state.intersect_ray(ray).is_empty() else "blocked"

func _near(id: String) -> bool:
	return _pickup_status(id) == "ready"

# Bearing relative to the driven heading, never the rolling core's orientation.
func _target_cue(target: Vector3) -> String:
	return NavigationCue.target(robot.core.global_position, robot.heading, target)

func _pickup_hint(id: String) -> String:
	if not carried_id().is_empty():
		return "O exchange" if _exchange_cue == "ready" and _part(id).state == "loose" else "carry slot full" + (" · " + _exchange_cue if not _exchange_cue.is_empty() and _part(id).state == "loose" else "")
	var status: String = _pickup_cues.get(id,"locating")
	if status == "ready":
		return "1 collect"
	return status

func collect(id := "") -> bool:
	if not enabled or not carried_id().is_empty():
		return false
	var chosen: String = id
	if chosen.is_empty():
		var best := INF
		for candidate in Store.IDS:
			if _near(candidate):
				var dist: float = robot.core.global_position.distance_to(bodies[candidate].global_position)
				if dist < best:
					best = dist
					chosen = candidate
	if not _near(chosen):
		return false
	return _transfer(chosen,"carried",bodies[chosen].global_transform)

func _clear(id: String, pose: Transform3D, candidate: Shape3D = null, relinquished: RigidBody3D = null) -> bool:
	var item: RigidBody3D = bodies[id]
	var check := PhysicsShapeQueryParameters3D.new()
	check.shape = candidate if candidate != null else shapes[id]
	var offset := SERVICED_SKID_OFFSET if id == Store.SKID_ID and (candidate != null or skid_serviced()) else Vector3.ZERO
	check.transform = pose * Transform3D(Basis.IDENTITY,offset)
	check.collision_mask = 1|2|4|8
	check.exclude = [item.get_rid()]
	if is_instance_valid(relinquished):
		check.exclude = [item.get_rid(), relinquished.get_rid()]
	check.margin = 0.03
	return get_world_3d().direct_space_state.intersect_shape(check,1).is_empty()

## Exchange the single carried finite part for the other loose part in place.
## Query the larger/differently shaped outgoing item against native collision;
## only the incoming item is excluded, because it will enter custody atomically.
## A small vertical clearance allowance avoids embedding the outgoing item in
## the surface on which the other part is resting. Never search away from it.
func _exchange_probe() -> Dictionary:
	var outgoing := carried_id()
	if outgoing.is_empty():
		return {"status":"empty carry slot"}
	var incoming: String = Store.SKID_ID if outgoing == Store.ID else Store.ID
	if _part(incoming).state != "loose":
		return {"status":"other part is not loose"}
	if not robot.is_active_player() or not robot.grounded or robot.core.linear_velocity.length() > 0.8 or robot.core.angular_velocity.length() > 1.0:
		return {"status":"stop grounded"}
	var target: RigidBody3D = bodies[incoming]
	if not is_instance_valid(target) or not target.visible or target.freeze:
		return {"status":"loose body unavailable"}
	var status := _pickup_status(incoming)
	if status != "ready":
		return {"status":status}
	if target.linear_velocity.length() > 0.25 or target.angular_velocity.length() > 1.0:
		return {"status":"let part settle"}
	for lift in [0.08, 0.18, 0.32]:
		var pose := Transform3D(Basis.IDENTITY,target.global_position + Vector3.UP * lift)
		if _clear(outgoing,pose,null,target):
			return {"status":"ready","outgoing":outgoing,"incoming":incoming,"pose":pose}
	return {"status":"exchange clearance blocked"}

func exchange_loose() -> bool:
	var probe := _exchange_probe()
	if probe.status != "ready":
		notice = "Field exchange unavailable: " + probe.status + "."
		return false
	var incoming: String = probe.incoming
	var outgoing: String = probe.outgoing
	var next := _snapshot()
	# One validated roster write for both identities. No intermediate empty /
	# duplicate carry slot, and on failure neither body changes.
	next.parts[Store.IDS.find(incoming)] = Store.record("carried",bodies[incoming].global_transform,_part(incoming).condition,Vector3.ZERO,Vector3.ZERO,incoming)
	next.parts[Store.IDS.find(outgoing)] = Store.record("loose",probe.pose,_part(outgoing).condition,Vector3.ZERO,Vector3.ZERO,outgoing)
	if not _write(next):
		return false
	_apply_record(incoming)
	_apply_record(outgoing)
	_exchange_cue = ""
	_carried_cue_id = ""
	notice = "Field exchange: original part left at the other part’s recovery site."
	return true

# Shared native clearance probes: the HUD samples them on physics ticks;
# the key action rechecks on demand. Readiness is a momentary physical
# affordance, not a promise of durable commit, or a reservation of space.
func _release_probe() -> Dictionary:
	var id := carried_id()
	if id.is_empty() or not robot.is_active_player():
		return {"status":"unavailable"}
	var pose := Transform3D(Basis.IDENTITY,robot.core.global_position + robot.heading*1.30 + Vector3.UP*0.30)
	if not _clear(id,pose):
		return {"status":"blocked ahead"}
	return {"status":"clear now","id":id,"pose":pose}

func release_spare() -> bool:
	var probe := _release_probe()
	if probe.status != "clear now":
		if probe.status == "blocked ahead":
			notice = "Release blocked; choose clear space."
		return false
	return _transfer(probe.id,"loose",probe.pose,robot.core.linear_velocity)

# A marked workshop park is separate from an ordinary drop. Keep exactly
# the existing range, speed, ray and actual shape-clearance requirements.
func _park_probe() -> Dictionary:
	var id := carried_id()
	if id.is_empty() or not robot.is_active_player():
		return {"status":"unavailable"}
	if robot.core.linear_velocity.length() > 2.0:
		return {"status":"slow down"}
	var slot := Store.workshop_slot(id)
	if robot.core.global_position.distance_to(slot) > PICK_REACH:
		return {"status":"approach bay"}
	if not get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(robot.core.global_position,slot,1)).is_empty():
		return {"status":"bay sightline blocked"}
	var pose := Transform3D(Basis.IDENTITY,slot)
	if not _clear(id,pose):
		return {"status":"bay occupied"}
	return {"status":"clear now","id":id,"pose":pose}

## Genuine parked custody in a marked bay, not fitting or altering the robot.
func store_at_workshop() -> bool:
	var probe := _park_probe()
	if probe.status != "clear now":
		match probe.status:
			"bay occupied": notice = "Workshop bay blocked."
			"approach bay","bay sightline blocked": notice = "Approach matching workshop bay at walking pace; " + probe.status + "."
			"slow down": notice = "Slow down before parking the carried part."
		return false
	return _transfer(probe.id,"stored",probe.pose)

func _sample_carried_cues() -> void:
	_carried_cue_id = carried_id()
	if _carried_cue_id.is_empty():
		_release_cue = ""
		_park_cue = ""
		return
	_release_cue = _release_probe().status
	_park_cue = _park_probe().status

## Only the exact owned installed pad changes after successful service. The
## default worn pad retains the original geometry and its existing PB profile.
func skid_serviced() -> bool:
	return enabled and _part(Store.SKID_ID).condition >= SERVICE_COMPLETE

func _set_skid_geometry() -> void:
	var id := Store.SKID_ID
	# Service is performed while parked; on restore this happens before fitting.
	var size := SERVICED_SKID_SIZE if _part(id).condition >= SERVICE_COMPLETE else SKID_SIZE
	var ratio := size / SKID_SIZE
	var offset := SERVICED_SKID_OFFSET if _part(id).condition >= SERVICE_COMPLETE else Vector3.ZERO
	shapes[id].size = size
	bodies[id].get_node("Shape").position = offset
	var visuals: Array[MeshInstance3D] = []
	for child in bodies[id].get_children():
		if child is MeshInstance3D:
			visuals.append(child)
	visuals[0].mesh.size = size
	visuals[0].position = offset
	visuals[1].mesh.size = Vector3(0.60, 0.12, 0.44) * ratio
	visuals[1].position = Vector3(0,-0.06,0) * ratio + offset

## A stored finite roller can be an installed workshop resource for the
## sorting selector without consuming or duplicating its identity. Only the
## durable custody transfer, and the corresponding parked native body, count.
func roller_parked() -> bool:
	if not enabled or not bodies.has(Store.ID) or _part(Store.ID).state != "stored":
		return false
	var item: RigidBody3D = bodies[Store.ID]
	return is_instance_valid(item) and item.freeze and item.visible and item.global_position.distance_to(Store.workshop_slot(Store.ID)) < .005

func service_available() -> bool:
	return _service_access.is_valid() and _service_access.call() == true

## L: physically park the worn skid in its matching bay using J, then service
## from a grounded, stopped position. Free access after the first real
## completed descent; no extra part identity or cross-file points transaction.
func service_stored_skid() -> bool:
	var id := Store.SKID_ID
	if not enabled or _part(id).state != "stored" or skid_serviced() or not carried_id().is_empty() or not _near(id) or not robot.grounded or robot.core.linear_velocity.length()>0.8 or robot.core.angular_velocity.length()>1.0:
		return false
	if not service_available():
		notice = "Skid service opens after your first banked descent. You can still reclaim or fit it."
		return false
	var serviced_shape := BoxShape3D.new()
	serviced_shape.size = SERVICED_SKID_SIZE
	var pose := Transform3D(Basis.IDENTITY,Store.workshop_slot(id))
	if not _clear(id,pose,serviced_shape):
		notice = "Service clearance blocked; the smaller pad remains unchanged."
		return false
	var next := _snapshot()
	next.parts[Store.IDS.find(id)] = Store.record("stored",pose,SERVICE_COMPLETE,Vector3.ZERO,Vector3.ZERO,id)
	if not _write(next):
		return false
	_set_skid_geometry()
	notice = "Skid serviced: deeper, longer physical pad. 1 collect, then 3 fit."
	return true

## Press 3 at rest to fit the carried skid or release the fitted one.
## Persist first, so failed writes leave mass, collider and custody unchanged.
func toggle_skid() -> bool:
	if not enabled or not robot.is_active_player() or robot.core.linear_velocity.length() > 1.0 or robot.core.angular_velocity.length() > 1.0:
		return false
	var id := Store.SKID_ID
	if _part(id).state == "mounted":
		if not carried_id().is_empty():
			notice = "Free the carry slot before detaching skid."
			return false
		var pose := Transform3D(robot.core.global_basis,robot.core.global_position + robot.heading*1.30 + Vector3.UP*0.30)
		if not _clear(id,pose):
			notice = "Skid detach blocked; choose clear space."
			return false
		if not _transfer(id,"loose",pose,robot.core.linear_velocity):
			return false
		robot.part_detached.emit(id,pose,Vector3.ZERO)
		return true
	if carried_id() != id or not robot.can_fit_part(id,Store.SKID_MOUNT):
		return false
	if not _clear(id,robot.skid_mount_pose()):
		notice = "Skid socket blocked."
		return false
	if not _transfer(id,"mounted",Transform3D(Basis.IDENTITY,Store.SKID_MOUNT_OFFSET)):
		return false
	robot.part_fitted.emit(id,Store.SKID_MOUNT,_part(id).condition)
	return true

func _forget_skid_sample() -> void:
	_skid_sample_valid = false

## A severe actual deployed pad strike can shed the finite shoe. Only native
## local-shape contact qualifies; a core/tyre collision or air braking cannot.
## Prefer a nearby clear side release, never teleport to the workshop or
## discard a part. Persist the condition/custody before touching the socket.
func _check_skid_impact() -> void:
	var id := Store.SKID_ID
	if _part(id).state != "mounted" or not robot.is_active_player() or not robot.skid_deployed:
		_forget_skid_sample()
		return
	var current: Vector3 = robot.core.linear_velocity
	var previous := _previous_skid_velocity
	var valid := _skid_sample_valid
	_previous_skid_velocity = current
	_skid_sample_valid = true
	if not valid or not robot.get_motion_snapshot().skid_contact:
		return
	var approaching := previous.slide(Vector3.UP)
	if approaching.length() < BREAK_APPROACH_SPEED:
		return
	var speed_loss := approaching.length() - current.dot(approaching.normalized())
	if speed_loss < BREAK_SPEED_LOSS:
		return
	var heading: Vector3 = robot.heading
	var right := heading.cross(Vector3.UP).normalized()
	var pose := Transform3D.IDENTITY
	var release_direction := Vector3.ZERO
	var query := PhysicsShapeQueryParameters3D.new()
	var worn := BoxShape3D.new()
	worn.size = SKID_SIZE
	query.shape = worn
	query.collision_mask = 1|2|4|8
	query.exclude = [bodies[id].get_rid()]
	query.margin = 0.03
	for direction in [right, -right, heading, -heading]:
		pose = Transform3D(Basis.IDENTITY, robot.core.global_position + direction*1.30 + Vector3.UP*0.30)
		query.transform = pose
		if get_world_3d().direct_space_state.intersect_shape(query,1).is_empty():
			release_direction = direction
			break
	if release_direction == Vector3.ZERO:
		notice = "Skid impact: no safe local release space; pad retained."
		return
	var velocity := current.limit_length(8.0) + release_direction * 0.7
	var next := _snapshot()
	next.parts[Store.IDS.find(id)] = Store.record("loose",pose,maxf(0.0,_part(id).condition-IMPACT_WEAR),velocity,Vector3.ZERO,id)
	if not _write(next):
		return
	_apply_record(id)
	_set_skid_geometry()
	_forget_skid_sample()
	robot.part_detached.emit(id,pose,(velocity-current)*bodies[id].mass)
	notice = "Rear skid shed in a hard strike. Recover the same damaged shoe at its impact site."

func checkpoint() -> void:
	if not enabled:
		return
	var next := _snapshot()
	if next != roster:
		_write(next)

func _physics_process(_delta: float) -> void:
	if not enabled:
		return
	_check_skid_impact()
	for id in Store.IDS:
		_pickup_cues[id] = _pickup_status(id)
		if _part(id).state in ["stored","carried","mounted"]:
			continue
		var item: RigidBody3D = bodies[id]
		if _part(id).state == "recovery_pending" or item.global_position.y < -12.0 or item.global_position.x < -80.0 or item.global_position.x > RECOVERY_EAST_X or absf(item.global_position.z) > 200.0:
			var pose := Transform3D(Basis.IDENTITY,Store.tray_slot(id))
			if _clear(id,pose):
				if _transfer(id,"tray",pose):
					notice = "Offworld part returned to its marked recovery tray."
			elif _part(id).state != "recovery_pending" and _transfer(id,"recovery_pending",pose):
				# Persist the same finite identity before withdrawing an already
				# out-of-bounds body from physics. It is neither collectible nor
				# colliding until its own marked tray has actual clearance.
				notice = "Offworld part queued: clear its marked recovery tray."
	_exchange_cue = "" if carried_id().is_empty() else str(_exchange_probe().status)
	_sample_carried_cues()
	_checkpoint_ticks += 1
	if _checkpoint_ticks >= 60:
		_checkpoint_ticks = 0
		checkpoint()

func _unhandled_key_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo or event.ctrl_pressed or event.alt_pressed or event.shift_pressed or event.meta_pressed:
		return
	# Ordinary one-shot physical keys only. Do not claim movement inputs,
	# including their releases, repeats or modified variants.
	var handled := false
	match event.physical_keycode:
		COLLECT_KEY: handled = collect()
		RELEASE_KEY: handled = release_spare()
		SKID_KEY: handled = toggle_skid()
		KEY_J: handled = store_at_workshop()
		KEY_L: handled = service_stored_skid()
		KEY_O: handled = exchange_loose()
		_: return
	if handled:
		get_viewport().set_input_as_handled()

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		checkpoint()

func display_text() -> String:
	if not enabled:
		return notice
	var lines: Array[String] = []
	for id in Store.IDS:
		var rec := _part(id)
		var name_text := "Roller" if id == Store.ID else "Skid"
		var detail := ""
		if rec.state == "mounted":
			detail = "3 detach at rest · Hard strikes can shed"
		elif rec.state == "recovery_pending":
			detail = "Clear marked recovery tray: " + _target_cue(Store.tray_slot(id))
		elif rec.state == "carried":
			var release_cue := _release_cue if _carried_cue_id == id else "checking"
			var park_cue := _park_cue if _carried_cue_id == id else "checking"
			detail = "2 release [" + release_cue + "] · J bay: " + _target_cue(Store.workshop_slot(id)) + " [" + park_cue + "]"
			if id == Store.SKID_ID:
				detail += " · 3 fit at rest"
		else:
			detail = _target_cue(bodies[id].global_position) + " · " + _pickup_hint(id)
		if id == Store.ID and rec.state == "stored":
			detail += " · Sorting direction selector ready (N at table)" if service_available() else " · Selector after first descent"
		if id == Store.SKID_ID and rec.state == "stored" and not skid_serviced():
			detail += " · L service at bay" if service_available() else " · Service after first descent"
		lines.append("%s • %s · %.0f%% · %s" % [name_text,rec.state,rec.condition*100.0,detail])
	if not notice.is_empty():
		lines.append(notice)
	return "\n".join(lines)


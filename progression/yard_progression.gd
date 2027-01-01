extends Node
## Only the actual yard marker and robot sample signals drive this run ledger.
signal changed
signal banked(route_id: String, points: int)
signal shortcut_unlocked(shortcut_id: String)

const Store = preload("res://save/progression_store.gd")
const Salvage = preload("res://inventory/yard_salvage.gd")
const NavigationCue = preload("res://ui/navigation_cue.gd")
const ServiceNavigation = preload("res://ui/service_navigation.gd")
const PBPassport = preload("res://ui/pb_passport.gd")
const ScrapService = preload("res://progression/scrap_service.gd")
const SCRAP_SERVICE_BONUS := 20
const ReclaimerService = preload("res://progression/reclaimer_service.gd")
const RECLAIMER_SERVICE_BONUS := 15
const CollectorService = preload("res://progression/collector_service.gd")
const DescentTricks = preload("res://progression/descent_tricks.gd")
const COLLECTOR_SERVICE_BONUS := 20
const HomewardService=preload("res://progression/homeward_service.gd")
const HOMEWARD_BONUS:=20
const LIFT_PRICE := 30
const CIRCUIT_BONUS := 25
const VERSATILITY_BONUS := 15
const ENTRY_Z := -62.0
const MIN_FORWARD_M := 30.0
const MIN_GROUNDED_SAMPLES := 20
const MAX_SAMPLE_STEP := 2.0

var save_path := "user://rustroll-progression-v1.json"
var data: Dictionary = Store.fresh()
var save_ok := true
var save_notice := ""
var state := "Find the climb entry"
var _has_entry := false
var _has_summit := false
var _run: Dictionary = {}
var _pending: Dictionary = {}
# One already validated finish can await a durable bank without being
# re-scored or lost to a later, unrelated recovery. Not persisted until saved.
var _bank_retry: Dictionary = {}
# Presentation only: last successfully written descent, retained for this session.
var _last_bank_breakdown: Dictionary = {}
var _yard: Node3D
var _robot: Node3D
var _bound := false
var _veto_frame := -1
var salvage: Node3D
var _scrap_service := ScrapService.new()
var _service_held := false
var _reclaimer := ReclaimerService.new()
var _reclaimer_held := false
var _collector := CollectorService.new()
var _collector_held := false
var _homeward:=HomewardService.new()
var _homeward_held:=false
var _tricks := DescentTricks.new()

func bind(yard: Node3D, robot: Node3D, custom_save_path := "user://rustroll-progression-v1.json") -> bool:
	if _bound or not yard.has_signal("marker_reached") or not robot.has_signal("motion_sample") or not robot.has_signal("recovery_started") or not robot.has_signal("part_fitted") or not robot.has_signal("part_detached"):
		return false
	_yard = yard
	_robot = robot
	save_path = custom_save_path
	var loaded := Store.read(save_path)
	save_ok = loaded.ok
	if save_ok:
		data = loaded.data
	else:
		save_notice = loaded.reason + "; original left untouched, this session cannot persist."
	yard.marker_reached.connect(_on_marker)
	robot.motion_sample.connect(_on_motion)
	robot.recovery_started.connect(_on_recovery)
	robot.part_fitted.connect(_on_part_fitted)
	robot.part_detached.connect(_on_part_detached)
	_bound = true
	salvage = Salvage.new()
	salvage.name = "YardSalvage"
	yard.add_child(salvage)
	salvage.bind(robot, save_path + ".salvage.json", func() -> bool: return not data.completed.is_empty())
	changed.emit()
	return true

func _persist() -> void:
	if not save_ok:
		return
	var error := Store.write(save_path, data)
	if error != OK:
		save_notice = "Save write failed (%d); progress in memory only until retry." % error
	else:
		save_notice = ""

func _profile() -> String:
	var assist := roundi(clampf(_robot.assistance, 0.0, 1.0) * 100.0)
	if not is_instance_valid(_robot.mounted_skid):
		return str(assist)
	return str(assist) + (":skid-serviced" if is_instance_valid(salvage) and salvage.skid_serviced() else ":skid")

func _on_part_fitted(_part_id: String, _mount_id: String, _condition: float) -> void:
	_setup_changed()

func _on_part_detached(_part_id: String, _pose: Transform3D, _impulse: Vector3) -> void:
	_setup_changed()

func _setup_changed() -> void:
	# Committed fit/detach events invalidate an in-flight attempt, even if
	# both changes happen before the next sample or during the finish tick.
	# Failed custody transfers emit no signal and leave the attempt intact.
	if not _run.is_empty() or not _pending.is_empty():
		_clear_attempt("Equipment changed; climb again")
	else:
		changed.emit()

func _valid(snapshot: Dictionary) -> bool:
	return snapshot.get("active", false) == true and typeof(snapshot.get("position")) == TYPE_VECTOR3 and typeof(snapshot.get("velocity")) == TYPE_VECTOR3 and snapshot.position.is_finite() and snapshot.velocity.is_finite() and typeof(snapshot.get("tick")) == TYPE_INT

func _clear_attempt(message: String) -> void:
	_has_entry = false
	_has_summit = false
	_run.clear()
	_pending.clear()
	_tricks = DescentTricks.new()
	state = message
	changed.emit()

func _on_recovery() -> void:
	var frame := Engine.get_physics_frames()
	_settle(frame)
	_settle_service(frame)
	_settle_reclaimer(frame)
	_settle_collector(frame)
	_settle_homeward(frame)
	_veto_frame = frame
	_scrap_service.reset()
	_reclaimer.reset()
	_collector.reset()
	_homeward.reset()
	_clear_attempt("Recovery: accepted finish retained; U retry bank" if not _bank_retry.is_empty() else "Recovery: unbanked run forfeited; climb again")

func _on_marker(id: String, kind: String, snapshot: Dictionary) -> void:
	var frame := Engine.get_physics_frames()
	_settle(frame)
	if not _valid(snapshot) or frame == _veto_frame or not _pending.is_empty() or not _bank_retry.is_empty():
		return
	# The markers are bidirectional overlap volumes. Only a forward crossing
	# can start ascent, award an ascent, begin descent, or reach the finish.
	if snapshot.velocity.z > -0.15:
		return
	if id == "yard_entry" and kind == "entry":
		if _run.is_empty():
			_has_entry = true
			_has_summit = false
			state = "Climb to the summit"
			changed.emit()
		return
	if id == "yard_summit" and kind == "summit" and _has_entry and _run.is_empty():
		_has_summit = true
		if not data.summit_earned:
			data.summit_earned = true
			_persist()
		state = "Summit earned; choose west or east chute"
		changed.emit()
		return
	for route_id in Store.ROUTES:
		if id == "yard_" + route_id + "_entry" and kind == "route_entry" and _has_summit and _run.is_empty():
			_tricks = DescentTricks.new()
			_tricks.observe(snapshot, 0.0)
			_run = {"route": route_id, "profile": _profile(), "last_pos": snapshot.position,
				"last_tick": snapshot.tick, "frontier_z": minf(snapshot.position.z, ENTRY_Z),
				"meters": 0.0, "peak": 0.0, "grounded": 0}
			_has_summit = false
			state = "Descending " + route_id + " â€¢ finish to bank"
			changed.emit()
			return
		if id == "yard_" + route_id + "_exit" and kind == "exit" and not _run.is_empty():
			if _run.route != route_id or _run.meters < MIN_FORWARD_M or _run.grounded < MIN_GROUNDED_SAMPLES or _run.profile != _profile():
				_clear_attempt("Invalid finish; climb again")
				return
			# Defer one physics frame so an overlapping recovery or bail can
			# veto the exact same tick, regardless of callback order.
			var breakdown := _score_breakdown()
			var points := _estimated_points()
			_pending = {"frame": frame, "route": route_id, "profile": _run.profile, "points": points, "breakdown": breakdown}
			state = "Finish reached; checking safe bank"
			changed.emit()
			return

func _on_motion(snapshot: Dictionary) -> void:
	var frame := Engine.get_physics_frames()
	_settle(frame)
	_settle_service(frame)
	_settle_reclaimer(frame)
	_settle_collector(frame)
	_settle_homeward(frame)
	if save_ok and not data.completed.is_empty() and Store.SCRAP_SERVICE_ID not in data.unlocks and not _service_held and frame != _veto_frame and _valid(snapshot):
		_scrap_service.observe(_yard, _robot, snapshot, frame)
	if save_ok and Store.SCRAP_SERVICE_ID in data.unlocks and Store.RECLAIMER_SERVICE_ID not in data.unlocks and not _reclaimer_held and frame != _veto_frame and _valid(snapshot):
		_reclaimer.observe(_yard, _robot, snapshot, frame)
	if save_ok and Store.RECLAIMER_SERVICE_ID in data.unlocks and Store.COLLECTOR_SERVICE_ID not in data.unlocks and not _collector_held and frame != _veto_frame and _valid(snapshot):
		_collector.observe(_yard, _robot, snapshot, frame)
	if save_ok and not data.completed.is_empty() and Store.HOMEWARD_SERVICE_ID not in data.unlocks and not _homeward_held and _run.is_empty() and _pending.is_empty() and _bank_retry.is_empty() and frame!=_veto_frame and _valid(snapshot):
		_homeward.observe(_yard,_robot,snapshot,frame)
	if _run.is_empty() or not _pending.is_empty() or not _valid(snapshot):
		return
	if _profile() != _run.profile:
		_clear_attempt("Control profile changed; climb again")
		return
	if snapshot.tick <= _run.last_tick:
		return
	var prev: Vector3 = _run.last_pos
	var pos: Vector3 = snapshot.position
	# Samples must remain continuous. A discontinuity does not earn distance.
	if snapshot.tick - _run.last_tick > 2 or pos.distance_to(prev) > MAX_SAMPLE_STEP:
		_clear_attempt("Discontinuous route; climb again")
		return
	_run.last_tick = snapshot.tick
	_run.last_pos = pos
	# Only new furthest down-course progress counts; repeating stationary
	# tricks or rocking back/forth cannot add points.
	var new_z := minf(pos.z, _run.frontier_z)
	var advance: float = _run.frontier_z - new_z
	_tricks.observe(snapshot, advance)
	if new_z < _run.frontier_z:
		_run.meters += advance
		_run.frontier_z = new_z
	if snapshot.get("grounded", false):
		_run.grounded += 1
	_run.peak = maxf(_run.peak, snapshot.velocity.length())

func _physics_process(_delta: float) -> void:
	if _bound:
		var frame := Engine.get_physics_frames()
		_settle(frame)
		_settle_service(frame)
		_settle_reclaimer(frame)
		_settle_collector(frame)
		_settle_homeward(frame)

func _settle_service(frame: int) -> void:
	if _scrap_service.finish_frame < 0 or frame <= _scrap_service.finish_frame:
		return
	if _scrap_service.finish_frame != _veto_frame:
		_service_held = true
	_scrap_service.reset()
	if _service_held:
		_retry_service()

## Do not replay the physical task or alter other receipts after a failed save.
## Construct from the current ledger (not a stale pre-reward snapshot).
func _retry_service() -> bool:
	if not _service_held or not _bank_retry.is_empty() or not save_ok or data.completed.is_empty() or Store.SCRAP_SERVICE_ID in data.unlocks:
		return false
	var candidate: Dictionary = data.duplicate(true)
	candidate.balance = mini(Store.MAX_POINTS, candidate.balance + SCRAP_SERVICE_BONUS)
	candidate.unlocks.append(Store.SCRAP_SERVICE_ID)
	var error := Store.write(save_path, candidate)
	if error != OK:
		save_notice = "Scrap service held; U retries when save is writable."
		changed.emit()
		return false
	data = candidate
	_service_held = false
	save_notice = ""
	changed.emit()
	return true

func _service_text() -> String:
	if Store.SCRAP_SERVICE_ID in data.unlocks:
		return "Scrap Transfer service: certified (+%d once)" % SCRAP_SERVICE_BONUS
	if _service_held:
		return "Scrap Transfer service accepted; U retry bank"
	if data.completed.is_empty():
		return "Scrap Transfer service: bank a descent first"
	return "Scrap Transfer (+%d): %s" % [SCRAP_SERVICE_BONUS, _scrap_service.description()]

## Reclaimer is a separate, once-only service receipt; no physics mutation.
func _settle_reclaimer(frame: int) -> void:
	if _reclaimer.finish_frame < 0 or frame <= _reclaimer.finish_frame:
		return
	if _reclaimer.finish_frame != _veto_frame:
		_reclaimer_held = true
	_reclaimer.reset()
	if _reclaimer_held:
		_retry_reclaimer()

func _retry_reclaimer() -> bool:
	if not _reclaimer_held or not _bank_retry.is_empty() or not save_ok or Store.SCRAP_SERVICE_ID not in data.unlocks or Store.RECLAIMER_SERVICE_ID in data.unlocks:
		return false
	var candidate: Dictionary = data.duplicate(true)
	candidate.balance = mini(Store.MAX_POINTS, candidate.balance + RECLAIMER_SERVICE_BONUS)
	candidate.unlocks.append(Store.RECLAIMER_SERVICE_ID)
	var error := Store.write(save_path, candidate)
	if error != OK:
		save_notice = "Reclaimer service held; U retries when save is writable."
		changed.emit()
		return false
	data = candidate
	_reclaimer_held = false
	save_notice = ""
	changed.emit()
	return true

func _reclaimer_text() -> String:
	if Store.RECLAIMER_SERVICE_ID in data.unlocks:
		return "Reclaimer service: certified (+%d once)" % RECLAIMER_SERVICE_BONUS
	if _reclaimer_held:
		return "Reclaimer accepted; U retry bank"
	if Store.SCRAP_SERVICE_ID not in data.unlocks:
		return "Reclaimer service: certify Scrap Transfer first"
	return "Reclaimer (+%d): %s" % [RECLAIMER_SERVICE_BONUS, _reclaimer.description()]

## Separate post-Reclaimer route passport; credit only durable physical completion.
func _settle_collector(frame: int) -> void:
	if _collector.finish_frame < 0 or frame <= _collector.finish_frame:
		return
	if _collector.finish_frame != _veto_frame:
		_collector_held = true
	_collector.reset()
	if _collector_held:
		_retry_collector()

func _retry_collector() -> bool:
	if not _collector_held or not _bank_retry.is_empty() or not save_ok or Store.RECLAIMER_SERVICE_ID not in data.unlocks or Store.COLLECTOR_SERVICE_ID in data.unlocks:
		return false
	var candidate: Dictionary = data.duplicate(true)
	candidate.balance = mini(Store.MAX_POINTS, candidate.balance + COLLECTOR_SERVICE_BONUS)
	candidate.unlocks.append(Store.COLLECTOR_SERVICE_ID)
	var error := Store.write(save_path, candidate)
	if error != OK:
		save_notice = "Collector route held; U retries when save is writable."
		changed.emit()
		return false
	data = candidate
	_collector_held = false
	save_notice = ""
	changed.emit()
	return true

func _collector_text() -> String:
	if Store.COLLECTOR_SERVICE_ID in data.unlocks:
		return "Collector route: certified (+%d once)" % COLLECTOR_SERVICE_BONUS
	if _collector_held:
		return "Collector route accepted; U retry bank"
	if Store.RECLAIMER_SERVICE_ID not in data.unlocks:
		return "Collector route: certify Reclaimer first"
	return "Collector (+%d): %s" % [COLLECTOR_SERVICE_BONUS, _collector.description()]

## One-time homeward reward, independent of route PBs and equipment.
func _settle_homeward(frame:int)->void:
	if _homeward.finish_frame<0 or frame<=_homeward.finish_frame:return
	if _homeward.finish_frame!=_veto_frame:_homeward_held=true
	_homeward.reset()
	if _homeward_held:_retry_homeward()

func _retry_homeward()->bool:
	if not _homeward_held or not _bank_retry.is_empty() or not save_ok or data.completed.is_empty() or Store.HOMEWARD_SERVICE_ID in data.unlocks:return false
	var next:Dictionary=data.duplicate(true)
	next.balance=mini(Store.MAX_POINTS,next.balance+HOMEWARD_BONUS)
	next.unlocks.append(Store.HOMEWARD_SERVICE_ID)
	var error:=Store.write(save_path,next)
	if error!=OK:
		save_notice="Homeward accepted; U retries when save is writable."
		changed.emit();return false
	data=next;_homeward_held=false;save_notice=""
	changed.emit();return true

func _homeward_text()->String:
	if Store.HOMEWARD_SERVICE_ID in data.unlocks:return "Homeward: certified (+%d once)" % HOMEWARD_BONUS
	if _homeward_held:return "Homeward accepted; U retry bank"
	if data.completed.is_empty():return "Homeward: bank a descent first"
	return "Homeward (+%d): %s" % [HOMEWARD_BONUS,_homeward.description()]

## The same route must be physically completed with both bare and fitted
## equipment. Assistance variants and serviced/unserviced skids are not
## separate families; historical unclassified V1 PBs prove neither.
func _route_equipment(route_id: String, bests: Dictionary) -> int:
	var mask := 0
	for key in bests:
		var fields: PackedStringArray = key.split(":")
		if fields[0] != route_id:
			continue
		if fields.size() == 2:
			mask |= 1
		elif fields.size() == 3 and fields[2] in ["skid", "skid-serviced"]:
			mask |= 2
	return mask

func _settle(frame: int) -> void:
	if _pending.is_empty() or frame <= _pending.frame:
		return
	var earned: Dictionary = _pending.duplicate()
	var valid: bool = earned.frame != _veto_frame and earned.profile == _profile()
	_clear_attempt("Return to the climb for another run" if valid else "Setup changed before bank; climb again")
	if not valid:
		return
	var key := "%s:%s" % [earned.route, earned.profile]
	var first_circuit: bool = data.completed.size() == 1 and not data.completed.has(earned.route)
	var mask := _route_equipment(earned.route, data.bests)
	var new_family := 2 if earned.profile.contains(":") else 1
	var versatile := mask != 3 and (mask | new_family) == 3
	var award := int(earned.points) + (CIRCUIT_BONUS if first_circuit else 0) + (VERSATILITY_BONUS if versatile else 0)
	var next: Dictionary = data.duplicate(true)
	next.balance = mini(Store.MAX_POINTS, next.balance + award)
	next.completed[earned.route] = mini(Store.MAX_POINTS, int(next.completed.get(earned.route, 0)) + 1)
	next.bests[key] = maxi(int(next.bests.get(key, 0)), earned.points)
	_bank_retry = {"data":next, "route":earned.route, "points":earned.points, "award":award, "circuit":first_circuit, "versatile":versatile, "breakdown":earned.breakdown, "credited":next.balance-data.balance}
	retry_pending_bank()

## U retries only a validated, settled game receipt. It never scores a new
## marker, synthesizes travel or powers any feature before durable publication.
func retry_pending_bank() -> bool:
	if _bank_retry.is_empty():
		return false
	state = "%s finish accepted â€¢ U retry bank before quitting" % _bank_retry.route.capitalize()
	if not save_ok:
		save_notice = "Bank held in memory: original session save unavailable; preserved. This session cannot persist."
		changed.emit()
		return false
	var error := Store.write(save_path, _bank_retry.data)
	if error != OK:
		save_notice = "Bank held (%d points): save write failed (%d). No new unlocks; U retry when writable." % [_bank_retry.award, error]
		changed.emit()
		return false
	var receipt := _bank_retry
	_bank_retry = {}
	data = receipt.data
	# Only a successful write can promote a pending payout into last bank.
	_last_bank_breakdown = {"route":receipt.route,"points":receipt.points, "breakdown":receipt.breakdown,
		"credited":receipt.credited,"circuit":receipt.circuit,"versatile":receipt.versatile}
	save_notice = ""
	state = "%s banked +%d â€¢ Return to climb" % [receipt.route.capitalize(), receipt.points]
	if receipt.circuit:
		state = "%s banked +%d +%d Yard Circuit â€¢ Return to climb" % [receipt.route.capitalize(), receipt.points, CIRCUIT_BONUS]
	if receipt.versatile:
		state = "%s banked +%d +%d Equipment Mastery â€¢ Return to climb" % [receipt.route.capitalize(), receipt.points, VERSATILITY_BONUS]
	banked.emit(receipt.route, receipt.award)
	changed.emit()
	return true

func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.physical_keycode == KEY_U and event.pressed and not event.echo:
		if not _bank_retry.is_empty():
			retry_pending_bank()
			get_viewport().set_input_as_handled()
		elif _service_held:
			_retry_service()
			get_viewport().set_input_as_handled()
		elif _reclaimer_held:
			_retry_reclaimer()
			get_viewport().set_input_as_handled()
		elif _collector_held:
			_retry_collector()
			get_viewport().set_input_as_handled()
		elif _homeward_held:
			_retry_homeward()
			get_viewport().set_input_as_handled()

## For the world lane: only register purchase once real lift is provisioned.
## Until then the HUD does not advertise an inert paid feature.
func buy_available_shortcut(shortcut_id: String, actual_world_available: bool) -> bool:
	if not _bank_retry.is_empty() or not actual_world_available or shortcut_id != Store.LIFT_ID or shortcut_id in data.unlocks or data.completed.is_empty() or data.balance < LIFT_PRICE:
		return false
	# A paid restoration is a durable transaction: the physical shuttle
	# may depart only after both spend and unlock have been saved together.
	# A failed write cannot charge the player or activate the mechanism.
	if not save_ok:
		save_notice = "Freight restoration refused: session save unavailable; original preserved."
		changed.emit()
		return false
	var next: Dictionary = data.duplicate(true)
	next.balance -= LIFT_PRICE
	next.unlocks.append(shortcut_id)
	var error := Store.write(save_path, next)
	if error != OK:
		save_notice = "Freight restoration write failed (%d); balance and lift unchanged. Retry F when save is writable." % error
		changed.emit()
		return false
	data = next
	save_notice = ""
	shortcut_unlocked.emit(shortcut_id)
	changed.emit()
	return true

## Read-only authority seam for the actual in-world sorting selector.
## The first bank must be durable, and the exact roller stock must be parked.
func sorting_reverse_available() -> bool:
	return save_ok and not data.completed.is_empty() and is_instance_valid(salvage) and salvage.roller_parked()

func sorting_operator() -> Node3D:
	return _robot if _bound and is_instance_valid(_robot) else null

## Read only: stage and score cues must follow the actual marker/run authority.
## A bearing points toward a real marker, not a collision-free path.
func _marker_bearing(id: String) -> String:
	if not _bound or not is_instance_valid(_yard) or not is_instance_valid(_robot) or not is_instance_valid(_robot.core):
		return "unavailable"
	var marker: Variant = _yard.markers.get(id)
	if not is_instance_valid(marker):
		return "unavailable"
	return NavigationCue.target(_robot.core.global_position, _robot.heading, marker.global_position)

func navigation_text() -> String:
	if not _bank_retry.is_empty():
		return "Bank held; U retry before another climb"
	if not _pending.is_empty():
		return "Finish pending; checking safe bank"
	if not _run.is_empty():
		return "%s finish bearing: %s" % [_run.route.capitalize(), _marker_bearing("yard_" + _run.route + "_exit")]
	if _has_summit:
		return "Chute bearings: W %s | E %s" % [_marker_bearing("yard_west_entry"), _marker_bearing("yard_east_entry")]
	if _has_entry:
		return "Summit bearing: " + _marker_bearing("yard_summit")
	return "Climb entry bearing: " + _marker_bearing("yard_entry")

## Optional passport compass. Auto follows actual prerequisites; certified
## services may be selected for practice without rearming their observers.
## No scoring state or durable data is changed by selecting or reading a cue.
func service_navigation_text(mode := "Auto") -> String:
	if not _bound or not is_instance_valid(_yard) or not is_instance_valid(_robot):
		return "Track: unavailable"
	if not save_ok:
		return "Track: save unavailable; service credit disabled"
	if not _bank_retry.is_empty() or not _pending.is_empty():
		return "Track: resolve descent bank first"
	if _service_held or _reclaimer_held or _collector_held or _homeward_held:
		return "Track: service accepted; U retries bank"
	if data.completed.is_empty():
		return "Track: bank a descent first"
	var selected: String = mode
	if mode == "Auto":
		if not _run.is_empty() or _has_summit or _has_entry:
			return "Track: complete current descent"
		# Do not redirect a started physical service to an optional purchase.
		# Stage zero can arm while far away; only a subsequent witnessed
		# stage establishes an in-progress service.
		if Store.HOMEWARD_SERVICE_ID not in data.unlocks and _homeward.next_index>0:
			selected="Homeward"
		elif Store.SCRAP_SERVICE_ID not in data.unlocks and _scrap_service.stage > 0:
			selected = "Scrap"
		elif Store.SCRAP_SERVICE_ID in data.unlocks and Store.RECLAIMER_SERVICE_ID not in data.unlocks and _reclaimer.stage > 0:
			selected = "Reclaimer"
		elif Store.RECLAIMER_SERVICE_ID in data.unlocks and Store.COLLECTOR_SERVICE_ID not in data.unlocks and _collector.stage > 0:
			selected = "Collector"
		elif Store.LIFT_ID not in data.unlocks and data.balance >= LIFT_PRICE:
			selected = "Freight"
		elif Store.SCRAP_SERVICE_ID not in data.unlocks:
			selected = "Scrap"
		elif Store.RECLAIMER_SERVICE_ID not in data.unlocks:
			selected = "Reclaimer"
		elif Store.COLLECTOR_SERVICE_ID not in data.unlocks:
			selected = "Collector"
		elif Store.HOMEWARD_SERVICE_ID not in data.unlocks:
			selected="Homeward"
		else:
			return "Track: service passport complete; select practice with P"
	var stage := 0
	var next_span := 0
	var certified := false
	match selected:
		"Scrap":
			certified = Store.SCRAP_SERVICE_ID in data.unlocks
			stage = 0 if certified else _scrap_service.stage
		"Reclaimer":
			if Store.SCRAP_SERVICE_ID not in data.unlocks:
				return "Track Reclaimer: certify Scrap Transfer first"
			certified = Store.RECLAIMER_SERVICE_ID in data.unlocks
			stage = 0 if certified else _reclaimer.stage
		"Collector":
			if Store.RECLAIMER_SERVICE_ID not in data.unlocks:
				return "Track Collector: certify Reclaimer first"
			certified = Store.COLLECTOR_SERVICE_ID in data.unlocks
			stage = 0 if certified else _collector.stage
			next_span = _collector.next_span
		"Homeward":
			certified=Store.HOMEWARD_SERVICE_ID in data.unlocks
			stage=0 if certified else _homeward.next_index
		"Freight":
			if not is_instance_valid(_yard.freight_lift):
				return "Track Freight: unavailable"
			if Store.LIFT_ID in data.unlocks:
				return "Track Freight: restored â€¢ " + ServiceNavigation.waypoint(_yard, _robot, selected, stage)
			if data.balance < LIFT_PRICE:
				return "Track Freight: %d/%d banked; earn another descent" % [data.balance, LIFT_PRICE]
		_:
			return "Track: unavailable"
	var prefix := "Track " + selected + (": certified practice â€¢ " if certified else ": ")
	return prefix + ServiceNavigation.waypoint(_yard, _robot, selected, stage, next_span)

## Freeze the same authoritative run values used by the score observer.
func _score_breakdown() -> Dictionary:
	if _run.is_empty():
		return {}
	return {
		"base":floori(_run.meters)+floori(minf(_run.peak,20.0)*2.0),
		"grind":DescentTricks.GRIND_BONUS if _tricks.earned_grind else 0,
		"landing":DescentTricks.LANDING_BONUS if _tricks.earned_landing else 0,
		"pair":DescentTricks.PAIR_BONUS if _tricks.earned_grind and _tricks.earned_landing else 0}

func _estimated_points() -> int:
	if _run.is_empty():
		return 0
	var b := _score_breakdown()
	return b.base+b.grind+b.landing+b.pair

## Pending/held finish is never described as credited. Last bank is a
## session-local readout, not a restorable receipt or a new award path.
func descent_receipt_text() -> String:
	var receipt: Dictionary = _last_bank_breakdown
	var prefix := "Last bank"
	if not _bank_retry.is_empty():
		receipt = _bank_retry
		prefix = "Held finish (not credited)"
	elif not _pending.is_empty():
		receipt = _pending
		prefix = "Pending finish (not credited)"
	if receipt.is_empty() or not receipt.has("breakdown"):
		return ""
	var b: Dictionary = receipt.breakdown
	var line := "%s %s: score %d = base %d + grind %d + hop %d + pair %d" % [
		prefix,receipt.route.capitalize(),receipt.points,b.base,b.grind,b.landing,b.pair]
	if receipt.get("circuit",false):
		line += " | Circuit +%d" % CIRCUIT_BONUS
	if receipt.get("versatile",false):
		line += " | Equipment +%d" % VERSATILITY_BONUS
	if prefix == "Last bank":
		line += " | credited %d" % receipt.credited
	return line

# Alternate compact PB ledger page. Uses only committed bests, and the same
# existing mastery-mask function as the award path. No mutation or new score.
func passport_text(across_assists:bool=false) -> String:
	if not _bound or not is_instance_valid(_robot):
		return "PB passport unavailable"
	if not save_ok:
		return "PB passport unavailable: session save unreadable; original preserved."
	var assist:=roundi(clampf(_robot.assistance,0.0,1.0)*100.0)
	var filter_assist:int=-1 if across_assists else assist
	var lines:Array[String]=["Bank %d | PB passport â€” %s"%[data.balance,"best by equipment across assists" if across_assists else "exact %d%% assist"%assist]]
	lines.append("Across-assist scores carry their own aid %; not head-to-head." if across_assists else "Only this assistance setting; compare like-for-like equipment.")
	lines.append("Only banked PBs; pending/held results excluded. Legacy equipment unknown.")
	for route_name in Store.ROUTES:
		lines.append(PBPassport.route_line(data.bests,route_name,filter_assist))
		lines.append("  "+PBPassport.mastery_text(_route_equipment(route_name,data.bests),VERSATILITY_BONUS))
	lines.append(state)
	lines.append(navigation_text())
	return "\n".join(lines)

## Compact racing HUD: presentation only, derived from the same accepted
## progression observer. A finish still requires its matching physical marker.
func active_descent_text() -> String:
	if _run.is_empty():
		return ""
	var route: String = _run.route
	var heading := "%s descent | Bank %d" % [route.capitalize(), data.balance]
	if not _pending.is_empty():
		return heading + "\nFinish pending â€” not credited\n" + descent_receipt_text()
	var best: int = data.bests.get("%s:%s" % [route, _run.profile], 0)
	var distance_left := maxf(0.0, MIN_FORWARD_M - float(_run.meters))
	var support_left := maxi(0, MIN_GROUNDED_SAMPLES - int(_run.grounded))
	var goal: String
	if _profile() != _run.profile:
		goal = "Setup changed; attempt cannot bank"
	elif distance_left > 0.0 or support_left > 0:
		# Round up rather than show zero while just below the exact limit.
		goal = "Finish requirements: %.1f m forward + %d support samples left" % [ceilf(distance_left * 10.0) / 10.0, support_left]
	else:
		goal = "Motion requirements met â€” cross matching finish forward"
	var tricks := "Grind %s | Hop landing %s | Trick bonus +%d" % [
		"earned" if _tricks.earned_grind else "+6",
		"earned" if _tricks.earned_landing else "+5", _tricks.points()]
	var text := "%s\n%.1f m progress | %.1f m/s peak\nScore est %d (not banked) | PB %s\n%s\n%s\n%s" % [
		heading, _run.meters, _run.peak, _estimated_points(), str(best) if best > 0 else "â€“", goal, navigation_text(), tricks]
	if not save_ok:
		text += "\nSave unavailable â€” this session cannot credit"
	return text

func display_text() -> String:
	var progress := ""
	if not _run.is_empty():
		var same_profile_best: int = data.bests.get("%s:%s" % [_run.route, _run.profile], 0)
		progress = "\n%.1f m | %.1f m/s peak | Score est %d (not banked; PB %s)" % [_run.meters, _run.peak, _estimated_points(), str(same_profile_best) if same_profile_best > 0 else "-"]
		progress += "\nTricks: grind %s | hop landing %s | pair +4 | bonus +%d (once per run)" % ["earned" if _tricks.earned_grind else "+6", "earned" if _tricks.earned_landing else "+5", _tricks.points()]
	var setup := _profile()
	var split := setup.split(":")
	var west: int = data.bests.get("west:" + setup, 0)
	var east: int = data.bests.get("east:" + setup, 0)
	var best_text := "PB %s / %s â€¢ West %s | East %s" % [
		("Serviced skid" if split[1] == "skid-serviced" else "Skid fitted") if split.size() == 2 else "Bare wheel", split[0] + "% assist",
		str(west) if west > 0 else "â€“", str(east) if east > 0 else "â€“"]
	var legacy_west: int = data.bests.get("west:" + split[0] + ":legacy", 0)
	var legacy_east: int = data.bests.get("east:" + split[0] + ":legacy", 0)
	if legacy_west > 0 or legacy_east > 0:
		best_text += " Â· Legacy setup W %s / E %s" % [str(legacy_west) if legacy_west > 0 else "â€“", str(legacy_east) if legacy_east > 0 else "â€“"]
	var circuit := "Yard Circuit: %d/2 distinct descents â€¢ %s" % [data.completed.size(), "complete" if data.completed.size() == 2 else "+%d when complete" % CIRCUIT_BONUS]
	var mastery := "Equipment Mastery: West %d/2 | East %d/2 (+%d each)" % [
		[0,1,1,2][_route_equipment("west", data.bests)], [0,1,1,2][_route_equipment("east", data.bests)], VERSATILITY_BONUS]
	var receipt := descent_receipt_text()
	if not receipt.is_empty():
		progress += "\n" + receipt
	return "Bank %d | Summit %s\n%s\n%s\n%s\n%s\n%s\n%s\n%s%s%s%s" % [data.balance, "earned" if data.summit_earned else "unearned", circuit, mastery, best_text, state, navigation_text(), _service_text(), _reclaimer_text(), ("\n" + _collector_text() + "\n" + _homeward_text() + progress),
		("\n" + save_notice) if not save_notice.is_empty() else "",
		("\n" + salvage.display_text()) if is_instance_valid(salvage) else ""]

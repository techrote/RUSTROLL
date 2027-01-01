extends RefCounted
## One optional reward per actual trick family in a legitimate continuous run.
## The caller owns marker eligibility, discontinuity rejection and final banking.
const GRIND_BONUS := 6
const LANDING_BONUS := 5
const PAIR_BONUS := 4
const GRIND_METERS := 1.8
const GRIND_SAMPLES := 20
const LANDING_METERS := 1.2

var earned_grind := false
var earned_landing := false
var _rail := ""
var _grind_m := 0.0
var _grind_samples := 0
var _last_hops := -1
var _last_grounded := false
var _hop_stage := 0
var _hop_age := 0
var _air_samples := 0
var _hop_m := 0.0
var _safe_samples := 0

func points() -> int:
	return (GRIND_BONUS if earned_grind else 0) + (LANDING_BONUS if earned_landing else 0) + (PAIR_BONUS if earned_grind and earned_landing else 0)

func _clear_grind() -> void:
	_rail = ""
	_grind_m = 0.0
	_grind_samples = 0

func _clear_hop() -> void:
	_hop_stage = 0
	_hop_age = 0
	_air_samples = 0
	_hop_m = 0.0
	_safe_samples = 0

## 'advance' is the new furthest down-course distance, not total movement.
func observe(snapshot: Dictionary, advance: float) -> void:
	var grounded: bool = snapshot.get("grounded", false)
	var forward: float = -(snapshot.velocity as Vector3).z
	var rail: String = str(snapshot.get("grind_surface", ""))
	if not earned_grind:
		if not grounded or not snapshot.get("grinding", false) or rail.is_empty() or forward < 0.9 or advance <= 0.0:
			_clear_grind()
		else:
			if rail != _rail:
				_clear_grind()
				_rail = rail
			_grind_m += advance
			_grind_samples += 1
			if _grind_samples >= GRIND_SAMPLES and _grind_m >= GRIND_METERS:
				earned_grind = true

	var hops: int = snapshot.get("hop_count", 0)
	if not earned_landing:
		# A naturally airborne wheel or pre-entry hop is not a spring trick.
		# The launch sample can still contain the preceding contact observation.
		if _last_hops >= 0 and hops != _last_hops:
			_clear_hop()
			if hops == _last_hops + 1 and _last_grounded and forward >= 1.0:
				_hop_stage = 1
		if _hop_stage > 0:
			_hop_age += 1
			if _hop_stage <= 2:
				_hop_m += advance
			if _hop_age > 120:
				_clear_hop()
			elif _hop_stage == 1:
				if not grounded:
					_hop_stage = 2
					_air_samples = 1
				elif _hop_age > 10:
					_clear_hop()
			elif _hop_stage == 2:
				if not grounded:
					_air_samples += 1
				elif _air_samples < 4 or snapshot.get("upright", 0.0) < 0.8 or forward < 0.9:
					_clear_hop()
				else:
					_hop_stage = 3
					_safe_samples = 1
			elif _hop_stage == 3:
				if not grounded or snapshot.get("upright", 0.0) < 0.8 or forward < 0.9:
					_clear_hop()
				else:
					_safe_samples += 1
					if _safe_samples >= 5 and _hop_m >= LANDING_METERS:
						earned_landing = true
						_clear_hop()
	_last_hops = hops
	_last_grounded = grounded

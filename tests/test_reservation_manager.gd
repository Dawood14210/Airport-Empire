extends SceneTree

## Headless test suite for [code]scripts/simulation/reservation_manager.gd[/code].
##
## Run it from the project root:
## [codeblock]
## godot --headless --path . --script tests/test_reservation_manager.gd
## [/codeblock]
## Exit code 0 means every check passed; exit code 1 means at least one failed.
##
## The suite drives the manager through its public API only and checks both the
## returned [code]Result[/code] codes and the signals it emits.

const RM = preload("res://scripts/simulation/reservation_manager.gd")

const EMPTY_ID: StringName = &""

var _checks: int = 0
var _failures: int = 0
var _cases: int = 0
var _current_case: String = ""

# Signal logs, cleared for every manager built by _make_manager().
var _gate_reserved_events: Array = []
var _gate_released_events: Array = []
var _runway_reserved_events: Array = []
var _runway_released_events: Array = []
var _rejected_events: Array = []


func _init() -> void:
	print("ReservationManager headless tests")
	print("Engine: Godot %s" % Engine.get_version_info()["string"])
	print("")

	_run_case("initial state", _case_initial_state)
	_run_case("reserve a gate", _case_reserve_gate)
	_run_case("no double booking", _case_no_double_booking)
	_run_case("one gate per aircraft", _case_one_gate_per_aircraft)
	_run_case("automatic gate assignment", _case_auto_assignment)
	_run_case("release requires ownership", _case_release_requires_ownership)
	_run_case("runway has a single holder", _case_runway_single_holder)
	_run_case("gates and runway are independent", _case_gate_and_runway_independent)
	_run_case("invalid arguments", _case_invalid_arguments)
	_run_case("rejection signal", _case_rejection_signal)
	_run_case("release_all", _case_release_all)
	_run_case("clear_all", _case_clear_all)
	_run_case("failed calls leave state untouched", _case_failures_do_not_mutate_state)
	_run_case("randomized invariants", _case_randomized_invariants)

	_report()
	quit(0 if _failures == 0 else 1)


# --- Test cases --------------------------------------------------------------


func _case_initial_state() -> void:
	var manager = _make_manager()

	_check_equal(manager.gate_count(), 2, "airport has two gates")
	_check_equal(manager.runway_count(), 1, "airport has one runway")
	_check_equal(manager.free_gate_count(), 2, "both gates start free")
	_check(manager.is_gate_free(0), "gate 0 starts free")
	_check(manager.is_gate_free(1), "gate 1 starts free")
	_check(manager.is_runway_free(), "runway starts free")
	_check_equal(_gate_owners(manager), ["", ""], "no gate owners")
	_check_equal(String(manager.runway_owner()), "", "no runway owner")
	_check_equal(manager.gate_of(&"FL001"), -1, "unknown aircraft holds no gate")
	_check(manager.has_free_gate(), "a new airport has a free gate")
	_check_equal(manager.free_gate_indices(), [0, 1], "free gates are 0 and 1")

	var snapshot: Dictionary = manager.state_snapshot()
	var snapshot_owners: Array = snapshot["gate_owners"]
	_check_equal(snapshot_owners.size(), 2, "snapshot lists both gates")
	_check_equal(String(snapshot_owners[0]), "", "snapshot gate 0 owner")
	_check_equal(String(snapshot["runway_owner"]), "", "snapshot runway owner")
	_check_equal(
		String(RM.result_to_string(RM.Result.GATE_OCCUPIED)), "GATE_OCCUPIED", "result_to_string"
	)


func _case_reserve_gate() -> void:
	var manager = _make_manager()
	var code: int = manager.reserve_gate(&"FL001", 1)

	_check_equal(code, RM.Result.OK, "reserving a free gate succeeds")
	_check_equal(String(manager.gate_owner(1)), "FL001", "gate 1 belongs to FL001")
	_check_equal(manager.gate_of(&"FL001"), 1, "FL001 reports gate 1")
	_check(manager.holds_gate(&"FL001"), "FL001 holds a gate")
	_check(not manager.is_gate_free(1), "gate 1 is no longer free")
	_check_equal(manager.free_gate_count(), 1, "one gate left free")
	_check_equal(manager.free_gate_indices(), [0], "only gate 0 is free")
	_check_equal(_gate_reserved_events.size(), 1, "one gate_reserved signal")
	_check_equal(_gate_reserved_events[0]["gate"], 1, "signal carries gate 1")
	_check_equal(String(_gate_reserved_events[0]["aircraft"]), "FL001", "signal carries FL001")
	_check_equal(_rejected_events.size(), 0, "no rejection signal")


func _case_no_double_booking() -> void:
	var manager = _make_manager()
	manager.reserve_gate(&"FL001", 0)
	var code: int = manager.reserve_gate(&"FL002", 0)

	_check_equal(code, RM.Result.GATE_OCCUPIED, "a taken gate is refused")
	_check_equal(String(manager.gate_owner(0)), "FL001", "the first owner keeps gate 0")
	_check_equal(manager.gate_of(&"FL002"), -1, "the refused aircraft holds nothing")
	_check_equal(_gate_reserved_events.size(), 1, "no extra gate_reserved signal")
	_check_equal(
		_last_rejection()["reason"], RM.Result.GATE_OCCUPIED, "rejection reports GATE_OCCUPIED"
	)

	# A third request for the same gate is refused as well, not queued.
	var second_code: int = manager.reserve_gate(&"FL003", 0)
	_check_equal(second_code, RM.Result.GATE_OCCUPIED, "gate stays exclusive")
	_check_equal(String(manager.gate_owner(0)), "FL001", "gate 0 still has one owner")

	# The runway follows the same exclusivity rule.
	_check_equal(manager.reserve_runway(&"FL001"), RM.Result.OK, "FL001 takes the runway")
	_check_equal(manager.reserve_runway(&"FL002"), RM.Result.RUNWAY_OCCUPIED, "runway is exclusive")
	_check_equal(String(manager.runway_owner()), "FL001", "runway owner unchanged")


func _case_one_gate_per_aircraft() -> void:
	var manager = _make_manager()
	manager.reserve_gate(&"FL001", 0)

	_check_equal(manager.reserve_gate(&"FL001", 1), RM.Result.AIRCRAFT_HAS_GATE, "second gate refused")
	_check(manager.is_gate_free(1), "gate 1 was not consumed")
	_check_equal(manager.reserve_gate(&"FL001", 0), RM.Result.AIRCRAFT_HAS_GATE, "same gate refused")
	_check_equal(
		manager.reserve_gate(&"FL001", RM.AUTO_GATE), RM.Result.AIRCRAFT_HAS_GATE, "auto refused"
	)
	_check_equal(manager.gate_of(&"FL001"), 0, "still on gate 0")
	_check_equal(_gate_reserved_events.size(), 1, "only one reservation was ever recorded")
	_check_equal(manager.free_gate_count(), 1, "one gate still free")


func _case_auto_assignment() -> void:
	var manager = _make_manager()

	_check_equal(manager.reserve_gate(&"FL001"), RM.Result.OK, "auto reserve for FL001")
	_check_equal(manager.gate_of(&"FL001"), 0, "first free gate is 0")
	_check_equal(manager.reserve_gate(&"FL002"), RM.Result.OK, "auto reserve for FL002")
	_check_equal(manager.gate_of(&"FL002"), 1, "next free gate is 1")
	_check(not manager.has_free_gate(), "both gates are taken")
	_check_equal(manager.reserve_gate(&"FL003"), RM.Result.NO_FREE_GATE, "no gate left for FL003")
	_check_equal(manager.gate_of(&"FL003"), -1, "FL003 stays unassigned")

	# Freeing the first gate makes it available to the waiting aircraft.
	_check_equal(manager.release_gate(&"FL001"), RM.Result.OK, "FL001 releases gate 0")
	_check_equal(manager.reserve_gate(&"FL003"), RM.Result.OK, "FL003 now gets a gate")
	_check_equal(manager.gate_of(&"FL003"), 0, "the reused gate is 0")


func _case_release_requires_ownership() -> void:
	var manager = _make_manager()
	manager.reserve_gate(&"FL001", 0)
	manager.reserve_gate(&"FL002", 1)
	var reserved_events: int = _gate_reserved_events.size()

	_check_equal(manager.release_gate(&"FL002", 0), RM.Result.NOT_GATE_OWNER, "wrong owner refused")
	_check_equal(manager.release_gate(&"FL003", 0), RM.Result.NOT_GATE_OWNER, "non-holder refused")
	_check_equal(
		manager.release_gate(&"FL001", 1), RM.Result.NOT_GATE_OWNER, "cannot free another owner's gate"
	)
	_check_equal(String(manager.gate_owner(0)), "FL001", "gate 0 untouched")
	_check_equal(String(manager.gate_owner(1)), "FL002", "gate 1 untouched")
	_check_equal(_gate_released_events.size(), 0, "no release signal was emitted")
	_check_equal(_gate_reserved_events.size(), reserved_events, "no new reservation signal")

	_check_equal(manager.release_gate(&"FL001", 0), RM.Result.OK, "the owner can release")
	_check_equal(String(manager.gate_owner(0)), "", "gate 0 is free")
	_check_equal(manager.gate_of(&"FL001"), -1, "FL001 holds no gate")
	_check_equal(_gate_released_events.size(), 1, "one gate_released signal")
	_check_equal(String(_gate_released_events[0]["aircraft"]), "FL001", "release signal carries FL001")

	_check_equal(
		manager.release_gate(&"FL001", 0), RM.Result.GATE_NOT_RESERVED, "cannot release twice"
	)
	_check_equal(
		manager.release_gate(&"FL001"), RM.Result.GATE_NOT_RESERVED, "auto release with no hold"
	)

	# Auto release frees the gate the aircraft actually holds.
	_check_equal(manager.release_gate(&"FL002"), RM.Result.OK, "auto release for FL002")
	_check_equal(String(manager.gate_owner(1)), "", "gate 1 is free")


func _case_runway_single_holder() -> void:
	var manager = _make_manager()

	_check_equal(manager.reserve_runway(&"FL001"), RM.Result.OK, "FL001 reserves the runway")
	_check(manager.holds_runway(&"FL001"), "FL001 holds the runway")
	_check_equal(String(manager.runway_owner()), "FL001", "runway owner is FL001")
	_check_equal(manager.reserve_runway(&"FL001"), RM.Result.ALREADY_HOLDS_RUNWAY, "no double hold")
	_check_equal(manager.reserve_runway(&"FL002"), RM.Result.RUNWAY_OCCUPIED, "runway is exclusive")
	_check_equal(_runway_reserved_events.size(), 1, "one runway_reserved signal")

	_check_equal(
		manager.release_runway(&"FL002"), RM.Result.NOT_RUNWAY_OWNER, "wrong owner cannot free"
	)
	_check_equal(String(manager.runway_owner()), "FL001", "runway owner unchanged")

	_check_equal(manager.release_runway(&"FL001"), RM.Result.OK, "FL001 releases the runway")
	_check(manager.is_runway_free(), "runway is free")
	_check_equal(_runway_released_events.size(), 1, "one runway_released signal")
	_check_equal(
		manager.release_runway(&"FL001"),
		RM.Result.RUNWAY_NOT_RESERVED,
		"cannot release twice"
	)

	_check_equal(manager.reserve_runway(&"FL002"), RM.Result.OK, "FL002 can take the freed runway")
	_check_equal(String(manager.runway_owner()), "FL002", "runway owner is FL002")


func _case_gate_and_runway_independent() -> void:
	var manager = _make_manager()

	_check_equal(manager.reserve_gate(&"FL001", 0), RM.Result.OK, "FL001 takes gate 0")
	_check_equal(manager.reserve_runway(&"FL001"), RM.Result.OK, "FL001 also takes the runway")
	_check_equal(manager.gate_of(&"FL001"), 0, "gate hold survives the runway hold")
	_check(manager.holds_runway(&"FL001"), "runway hold survives the gate hold")

	_check_equal(manager.release_gate(&"FL001"), RM.Result.OK, "releasing the gate keeps the runway")
	_check(manager.holds_runway(&"FL001"), "FL001 still holds the runway")

	_check_equal(manager.reserve_gate(&"FL002", 0), RM.Result.OK, "FL002 takes the freed gate")
	_check_equal(
		manager.reserve_runway(&"FL002"), RM.Result.RUNWAY_OCCUPIED, "runway is still FL001's"
	)
	_check_equal(manager.release_runway(&"FL001"), RM.Result.OK, "FL001 releases the runway")
	_check_equal(manager.reserve_runway(&"FL002"), RM.Result.OK, "FL002 now gets the runway")


func _case_invalid_arguments() -> void:
	var manager = _make_manager()

	_check_equal(
		manager.reserve_gate(EMPTY_ID, 0), RM.Result.INVALID_AIRCRAFT_ID, "empty id cannot reserve"
	)
	_check_equal(
		manager.reserve_gate(EMPTY_ID), RM.Result.INVALID_AIRCRAFT_ID, "empty id auto reserve"
	)
	_check_equal(manager.release_gate(EMPTY_ID, 0), RM.Result.INVALID_AIRCRAFT_ID, "empty id release")
	_check_equal(
		manager.reserve_runway(EMPTY_ID), RM.Result.INVALID_AIRCRAFT_ID, "empty id runway reserve"
	)
	_check_equal(
		manager.release_runway(EMPTY_ID), RM.Result.INVALID_AIRCRAFT_ID, "empty id runway release"
	)

	_check_equal(manager.reserve_gate(&"FL001", 2), RM.Result.UNKNOWN_GATE, "gate index above range")
	_check_equal(manager.reserve_gate(&"FL001", -7), RM.Result.UNKNOWN_GATE, "negative gate index")
	_check_equal(manager.release_gate(&"FL001", 2), RM.Result.UNKNOWN_GATE, "release above range")
	_check_equal(manager.release_gate(&"FL001", -7), RM.Result.UNKNOWN_GATE, "release below range")

	_check_equal(manager.free_gate_count(), 2, "no gates were consumed")
	_check(manager.is_runway_free(), "runway was never taken")
	_check_equal(_gate_reserved_events.size(), 0, "no reservation signal")
	_check_equal(_runway_reserved_events.size(), 0, "no runway signal")


func _case_rejection_signal() -> void:
	var manager = _make_manager()
	manager.reserve_gate(&"FL001", 0)

	manager.reserve_gate(&"FL002", 0)
	_check_equal(_rejected_events.size(), 1, "one rejection signal")
	var rejection: Dictionary = _last_rejection()
	_check_equal(rejection["kind"], RM.ResourceKind.GATE, "rejection kind is GATE")
	_check_equal(rejection["index"], 0, "rejection index is 0")
	_check_equal(String(rejection["aircraft"]), "FL002", "rejection names FL002")
	_check_equal(rejection["reason"], RM.Result.GATE_OCCUPIED, "rejection reason is GATE_OCCUPIED")

	manager.reserve_runway(&"FL003")
	manager.reserve_runway(&"FL004")
	_check_equal(_rejected_events.size(), 2, "runway rejection signal")
	var runway_rejection: Dictionary = _last_rejection()
	_check_equal(runway_rejection["kind"], RM.ResourceKind.RUNWAY, "rejection kind is RUNWAY")
	_check_equal(runway_rejection["index"], 0, "rejection index is the runway index")
	_check_equal(
		runway_rejection["reason"], RM.Result.RUNWAY_OCCUPIED, "rejection reason is RUNWAY_OCCUPIED"
	)

	manager.release_gate(&"FL004", 0)
	_check_equal(_rejected_events.size(), 3, "ownership rejection signal")
	_check_equal(_last_rejection()["reason"], RM.Result.NOT_GATE_OWNER, "reason is NOT_GATE_OWNER")


func _case_release_all() -> void:
	var manager = _make_manager()
	manager.reserve_gate(&"FL001", 1)
	manager.reserve_runway(&"FL001")
	manager.reserve_gate(&"FL002", 0)

	_check_equal(manager.release_all(&"FL001"), 2, "release_all frees gate and runway")
	_check(manager.is_gate_free(1), "gate 1 is free")
	_check(manager.is_runway_free(), "runway is free")
	_check_equal(String(manager.gate_owner(0)), "FL002", "other aircraft is untouched")
	_check_equal(_gate_released_events.size(), 1, "one gate_released signal")
	_check_equal(_runway_released_events.size(), 1, "one runway_released signal")

	_check_equal(manager.release_all(&"FL001"), 0, "second release_all is a no-op")
	_check_equal(manager.release_all(&"UNKNOWN"), 0, "unknown aircraft is a no-op")
	_check_equal(manager.release_all(EMPTY_ID), 0, "empty id is a no-op")
	_check_equal(_gate_released_events.size(), 1, "no extra release signal")


func _case_clear_all() -> void:
	var manager = _make_manager()
	manager.reserve_gate(&"FL001", 0)
	manager.reserve_gate(&"FL002", 1)
	manager.reserve_runway(&"FL001")
	var signal_count: int = _total_signal_count()

	manager.clear_all()

	_check_equal(_gate_owners(manager), ["", ""], "all gates freed")
	_check(manager.is_runway_free(), "runway freed")
	_check_equal(manager.gate_of(&"FL001"), -1, "reverse index cleared")
	_check_equal(manager.gate_of(&"FL002"), -1, "reverse index cleared for FL002")
	_check_equal(_total_signal_count(), signal_count, "clear_all emits no signals")

	_check_equal(manager.reserve_gate(&"FL003"), RM.Result.OK, "manager still usable")


func _case_failures_do_not_mutate_state() -> void:
	var manager = _make_manager()
	manager.reserve_gate(&"FL001", 0)
	manager.reserve_gate(&"FL002", 1)
	manager.reserve_runway(&"FL001")

	var gates_before: Array[String] = _gate_owners(manager)
	var runway_before: String = String(manager.runway_owner())
	var first_gate_before: int = manager.gate_of(&"FL001")
	var second_gate_before: int = manager.gate_of(&"FL002")
	var success_signals_before: int = _success_signal_count()
	var rejections_before: int = _rejection_count()

	# Every call below must fail and must leave the airport exactly as it was.
	manager.reserve_gate(&"FL003", 0)
	manager.reserve_gate(&"FL003", 1)
	manager.reserve_gate(&"FL004")
	manager.reserve_gate(&"FL001", 1)
	manager.reserve_gate(&"FL001", 0)
	manager.reserve_gate(EMPTY_ID, 0)
	manager.reserve_gate(&"FL003", 9)
	manager.reserve_gate(&"FL003", -2)
	manager.release_gate(&"FL003", 0)
	manager.release_gate(&"FL001", 1)
	manager.release_gate(&"FL003")
	manager.release_gate(EMPTY_ID, 0)
	manager.release_gate(&"FL003", 9)
	manager.reserve_runway(&"FL002")
	manager.reserve_runway(&"FL003")
	manager.reserve_runway(&"FL001")
	manager.release_runway(&"FL002")
	manager.release_runway(EMPTY_ID)

	_check_equal(_gate_owners(manager), gates_before, "gate ownership unchanged")
	_check_equal(String(manager.runway_owner()), runway_before, "runway ownership unchanged")
	_check_equal(manager.gate_of(&"FL001"), first_gate_before, "FL001 keep its gate")
	_check_equal(manager.gate_of(&"FL002"), second_gate_before, "FL002 keeps its gate")
	_check_equal(
		_success_signal_count(), success_signals_before, "failures emit no success signal"
	)
	_check_equal(
		_rejection_count() - rejections_before,
		18,
		"each of the 18 failing calls emitted one rejection"
	)


func _case_randomized_invariants() -> void:
	var manager = _make_manager()
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261228
	var aircraft_ids: Array[StringName] = [&"FL001", &"FL002", &"FL003", &"FL004"]

	for step in 2000:
		var aircraft_id: StringName = aircraft_ids[rng.randi_range(0, aircraft_ids.size() - 1)]
		var gates_before: Array[String] = _gate_owners(manager)
		var runway_before: String = String(manager.runway_owner())
		var operation: int = rng.randi_range(0, 5)
		var code: int = RM.Result.OK

		match operation:
			0:
				code = manager.reserve_gate(aircraft_id, 0)
			1:
				code = manager.reserve_gate(aircraft_id, 1)
			2:
				code = manager.reserve_gate(aircraft_id, RM.AUTO_GATE)
			3:
				code = manager.reserve_runway(aircraft_id)
			4:
				code = manager.release_gate(aircraft_id, rng.randi_range(-1, 1))
			5:
				code = manager.release_runway(aircraft_id)

		if code == RM.Result.OK:
			if operation <= 2:
				_check(
					manager.gate_of(aircraft_id) != -1,
					"step %d: successful reserve leaves a gate held" % step
				)
				_check_equal(
					String(manager.gate_owner(manager.gate_of(aircraft_id))),
					String(aircraft_id),
					"step %d: reserved gate is owned by the aircraft" % step
				)
			elif operation == 3:
				_check_equal(
					String(manager.runway_owner()), String(aircraft_id), "step %d: runway reserved" % step
				)
			elif operation == 4:
				_check_equal(manager.gate_of(aircraft_id), -1, "step %d: gate released" % step)
			else:
				_check(manager.is_runway_free(), "step %d: runway released" % step)
		else:
			_check_equal(
				_gate_owners(manager), gates_before, "step %d: failed call kept gate ownership" % step
			)
			_check_equal(
				String(manager.runway_owner()),
				runway_before,
				"step %d: failed call kept runway ownership" % step
			)
			_check(code > RM.Result.OK, "step %d: failure returned a real failure code" % step)

		_check_invariants(manager, aircraft_ids, step)

	# Tear down: everyone leaves and the airport returns to its initial state.
	for aircraft_id in aircraft_ids:
		manager.release_all(aircraft_id)
	_check_equal(manager.free_gate_count(), manager.gate_count(), "all gates free after teardown")
	_check(manager.is_runway_free(), "runway free after teardown")


# --- Invariants --------------------------------------------------------------


func _check_invariants(manager, aircraft_ids: Array[StringName], step: int) -> void:
	var gate_by_aircraft: Dictionary = {}

	for gate_index in manager.gate_count():
		var owner_id: StringName = manager.gate_owner(gate_index)
		if owner_id == EMPTY_ID:
			continue
		_check(aircraft_ids.has(owner_id), "step %d: gate %d has a known owner" % [step, gate_index])
		_check(
			not gate_by_aircraft.has(owner_id),
			"step %d: %s does not hold two gates" % [step, str(owner_id)]
		)
		gate_by_aircraft[owner_id] = gate_index
		_check_equal(
			manager.gate_of(owner_id), gate_index, "step %d: reverse index of %s" % [step, str(owner_id)]
		)

	for aircraft_id in aircraft_ids:
		var gate_index: int = manager.gate_of(aircraft_id)
		if gate_index == -1:
			continue
		_check_equal(
			String(manager.gate_owner(gate_index)),
			String(aircraft_id),
			"step %d: gate_of(%s) points at its own gate" % [step, str(aircraft_id)]
		)

	var runway_owner: StringName = manager.runway_owner()
	if runway_owner != EMPTY_ID:
		_check(aircraft_ids.has(runway_owner), "step %d: runway has a known owner" % step)


# --- Harness -----------------------------------------------------------------


func _make_manager():
	var manager = RM.new()
	_gate_reserved_events.clear()
	_gate_released_events.clear()
	_runway_reserved_events.clear()
	_runway_released_events.clear()
	_rejected_events.clear()
	manager.gate_reserved.connect(
		func(gate_index: int, aircraft_id: StringName) -> void:
			_gate_reserved_events.append({"gate": gate_index, "aircraft": aircraft_id})
	)
	manager.gate_released.connect(
		func(gate_index: int, aircraft_id: StringName) -> void:
			_gate_released_events.append({"gate": gate_index, "aircraft": aircraft_id})
	)
	manager.runway_reserved.connect(
		func(aircraft_id: StringName) -> void: _runway_reserved_events.append(aircraft_id)
	)
	manager.runway_released.connect(
		func(aircraft_id: StringName) -> void: _runway_released_events.append(aircraft_id)
	)
	manager.reservation_rejected.connect(
		func(kind: int, index: int, aircraft_id: StringName, reason: int) -> void:
			_rejected_events.append(
				{"kind": kind, "index": index, "aircraft": aircraft_id, "reason": reason}
			)
	)
	return manager


func _run_case(case_name: String, test: Callable) -> void:
	_current_case = case_name
	_cases += 1
	test.call()


func _report() -> void:
	print("")
	print("----------------------------------------")
	if _failures == 0:
		print("PASS: %d checks across %d cases." % [_checks, _cases])
	else:
		var summary: String = "FAIL: %d of %d checks failed across %d cases." % [
			_failures, _checks, _cases
		]
		print(summary)
		printerr(summary)


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if condition:
		return
	_failures += 1
	printerr("FAIL [%s] %s" % [_current_case, message])


func _check_equal(actual: Variant, expected: Variant, message: String) -> void:
	_check(actual == expected, "%s (expected %s, got %s)" % [message, str(expected), str(actual)])


func _gate_owners(manager) -> Array[String]:
	var owners: Array[String] = []
	for gate_index in manager.gate_count():
		owners.append(String(manager.gate_owner(gate_index)))
	return owners


func _last_rejection() -> Dictionary:
	if _rejected_events.is_empty():
		return {}
	return _rejected_events[_rejected_events.size() - 1]


# Successful reservations and releases only; rejections are counted separately.
func _success_signal_count() -> int:
	return (
		_gate_reserved_events.size()
		+ _gate_released_events.size()
		+ _runway_reserved_events.size()
		+ _runway_released_events.size()
	)


func _rejection_count() -> int:
	return _rejected_events.size()


func _total_signal_count() -> int:
	return _success_signal_count() + _rejection_count()

extends SceneTree

## Headless tests for scripts/simulation/airport_simulation.gd (M2 flight flow).
##
## Run from the project root:
## [codeblock]
## godot --headless --path . --script tests/test_airport_simulation.gd
## [/codeblock]
## Exit code 0 means every check passed; exit code 1 means at least one failed.
##
## The tests act as the presentation layer would: they call stage_finished()
## when a visual path ends and tick() to pass turnaround time.

const SIM := preload("res://scripts/simulation/airport_simulation.gd")
const RM := preload("res://scripts/simulation/reservation_manager.gd")

const STEP_SECONDS: float = 0.5
const MAX_STEPS: int = 20000
const FL1: StringName = &"FL001"
const FL2: StringName = &"FL002"
const FL3: StringName = &"FL003"
const FL4: StringName = &"FL004"
const FL5: StringName = &"FL005"

var _checks: int = 0
var _failures: int = 0
var _cases: int = 0
var _current_case: String = ""
# StringName flight_id -> gate index, recorded when TaxiIn starts.
var _taxi_in_gates: Dictionary = {}


func _init() -> void:
	print("AirportSimulation headless tests")
	print("")

	_run_case("request lands when the runway is free", _case_request_lands)
	_run_case("duplicate and invalid requests", _case_invalid_requests)
	_run_case("arrival holds runway through RunwayExit", _case_arrival_hold)
	_run_case("runway is free during turnaround", _case_runway_free_during_turnaround)
	_run_case("turnaround timer", _case_turnaround_timer)
	_run_case("departure holds runway; gate released at TaxiOut end", _case_departure_hold_and_gate_release)
	_run_case("departing flight waits at gate for runway", _case_departure_waits_for_runway)
	_run_case("third flight waits for a gate", _case_third_flight_waits_for_gate)
	_run_case("wrong stage calls change nothing", _case_wrong_stage_calls)
	_run_case("full run: invariants, no stuck flights, single releases", _case_full_run)

	_report()
	quit(0 if _failures == 0 else 1)


# --- Test cases --------------------------------------------------------------


func _case_request_lands() -> void:
	var sim = SIM.new()
	_check(sim.request_flight(FL1) == SIM.Result.OK, "first request is accepted")
	_check(sim.get_state(FL1) == SIM.FlightState.LANDING, "flight is LANDING straight away")
	_check(sim.get_stage(FL1) == SIM.Stage.LANDING, "stage is LANDING")
	_check(sim.gate_of(FL1) == 0, "lowest free gate (0) is assigned")
	_check(sim.reservations.runway_owner() == FL1, "flight holds the runway")


func _case_invalid_requests() -> void:
	var sim = SIM.new()
	_check(sim.request_flight(RM.NO_AIRCRAFT) == SIM.Result.INVALID_FLIGHT_ID, "empty id is rejected")
	_check(sim.request_flight(FL1) == SIM.Result.OK, "first FL001 is accepted")
	_check(sim.request_flight(FL1) == SIM.Result.DUPLICATE_FLIGHT, "second FL001 is a duplicate")
	_check(sim.reservations.gate_count() == 2, "gate count stays 2 after rejected calls")


func _case_arrival_hold() -> void:
	var sim = SIM.new()
	sim.request_flight(FL1)
	_check(sim.reservations.runway_owner() == FL1, "runway held during Landing")

	sim.stage_finished(FL1)  # Landing ends
	_check(sim.get_state(FL1) == SIM.FlightState.TAXIING, "after Landing: TAXIING")
	_check(sim.get_stage(FL1) == SIM.Stage.RUNWAY_EXIT, "after Landing: stage RUNWAY_EXIT")
	_check(sim.reservations.runway_owner() == FL1, "runway still held during RunwayExit")

	sim.stage_finished(FL1)  # RunwayExit ends
	_check(sim.reservations.is_runway_free(), "runway free exactly when RunwayExit ends")
	_check(sim.get_stage(FL1) == SIM.Stage.TAXI_IN, "after RunwayExit: stage TAXI_IN")
	_check(sim.gate_of(FL1) == 0, "gate still held while taxiing in")

	sim.stage_finished(FL1)  # TaxiIn ends
	_check(sim.get_state(FL1) == SIM.FlightState.TURNAROUND, "after TaxiIn: TURNAROUND")
	_check(sim.get_stage(FL1) == SIM.Stage.NONE, "no visual stage during turnaround")


func _case_runway_free_during_turnaround() -> void:
	var sim = SIM.new()
	sim.request_flight(FL1)
	_park(sim, FL1)
	_check(sim.get_state(FL1) == SIM.FlightState.TURNAROUND, "flight A is in TURNAROUND")
	_check(sim.reservations.is_runway_free(), "runway is free while A is parked")

	sim.request_flight(FL2)
	_check(sim.get_state(FL2) == SIM.FlightState.LANDING, "flight B lands while A is parked")
	_check(sim.gate_of(FL2) == 1, "flight B gets the other gate")
	_check(sim.gate_of(FL1) == 0, "flight A keeps its gate")


func _case_turnaround_timer() -> void:
	var sim = SIM.new()
	sim.request_flight(FL1)
	_park(sim, FL1)
	for i in range(9):
		sim.tick(STEP_SECONDS)
	_check(sim.get_state(FL1) == SIM.FlightState.TURNAROUND, "still TURNAROUND at 4.5 s")
	_check(is_equal_approx(sim.turnaround_remaining(FL1), 0.5), "0.5 s remaining at 4.5 s")

	sim.tick(STEP_SECONDS)
	_check(sim.get_state(FL1) == SIM.FlightState.DEPARTED, "departure starts at 5.0 s (runway free)")
	_check(sim.get_stage(FL1) == SIM.Stage.TAXI_OUT, "stage is TAXI_OUT at 5.0 s")


func _case_departure_hold_and_gate_release() -> void:
	var sim = SIM.new()
	var gate_releases: Array = []
	var runway_releases: Array = []
	sim.reservations.gate_released.connect(func(_index: int, id: StringName) -> void: gate_releases.append(id))
	sim.reservations.runway_released.connect(func(id: StringName) -> void: runway_releases.append(id))

	sim.request_flight(FL1)
	_park(sim, FL1)
	sim.tick(STEP_SECONDS * 10)  # turnaround done, runway free -> departs at once

	_check(sim.get_state(FL1) == SIM.FlightState.DEPARTED, "flight is DEPARTED after TaxiOut starts")
	_check(sim.reservations.runway_owner() == FL1, "runway held from start of TaxiOut")
	_check(sim.gate_of(FL1) == 0, "gate still held during TaxiOut")

	sim.stage_finished(FL1)  # TaxiOut ends: plane is on the runway
	_check(sim.reservations.gate_owner(0) == RM.NO_AIRCRAFT, "gate free once TaxiOut ends")
	_check(sim.get_stage(FL1) == SIM.Stage.TAKEOFF, "stage is TAKEOFF")
	_check(sim.reservations.runway_owner() == FL1, "runway still held during Takeoff")

	sim.stage_finished(FL1)  # Takeoff ends
	_check(sim.reservations.is_runway_free(), "runway free after Takeoff")
	_check(sim.is_completed(FL1), "flight is completed")
	_check(sim.all_completed(), "all_completed() is true")
	_check(gate_releases.size() == 1, "gate released exactly once")
	_check(runway_releases.size() == 2, "runway released exactly twice (arrival + departure)")

	_check(sim.stage_finished(FL1) == SIM.Result.STAGE_MISMATCH, "a finished flight cannot finish again")
	_check(gate_releases.size() == 1 and runway_releases.size() == 2, "no extra release on repeat call")


func _case_departure_waits_for_runway() -> void:
	var sim = SIM.new()
	sim.request_flight(FL1)
	_park(sim, FL1)

	sim.request_flight(FL2)  # B takes the runway to land
	sim.tick(STEP_SECONDS * 10)  # A's turnaround finishes while B holds the runway

	_check(sim.get_state(FL1) == SIM.FlightState.READY_TO_DEPART, "A waits in READY_TO_DEPART")
	_check(sim.get_stage(FL1) == SIM.Stage.NONE, "A has not started TaxiOut")
	_check(sim.gate_of(FL1) == 0, "A stays at its gate while waiting")
	_check(sim.reservations.runway_owner() == FL2, "B holds the runway")

	sim.stage_finished(FL2)  # B Landing ends
	_check(sim.get_state(FL1) == SIM.FlightState.READY_TO_DEPART, "A still waits while B is on the runway")
	sim.stage_finished(FL2)  # B RunwayExit ends -> runway released
	_check(sim.get_state(FL1) == SIM.FlightState.DEPARTED, "A starts TaxiOut once the runway is released")
	_check(sim.reservations.runway_owner() == FL1, "A now holds the runway")


func _case_third_flight_waits_for_gate() -> void:
	var sim = SIM.new()
	sim.request_flight(FL1)
	sim.request_flight(FL2)
	sim.request_flight(FL3)
	_check(sim.get_state(FL3) == SIM.FlightState.REQUESTED, "third flight stays REQUESTED with no gate")
	_check(sim.gate_of(FL3) == -1, "third flight has no gate")

	_park(sim, FL1)  # FL1 parks at gate 0; its runway exit lets FL2 land
	_park(sim, FL2)  # FL2 parks at gate 1
	_check(sim.get_state(FL3) == SIM.FlightState.REQUESTED, "third flight still waits while gates are full")

	sim.tick(STEP_SECONDS * 10)  # FL1 departs first (lower order), FL2 waits for the runway
	_check(sim.get_stage(FL1) == SIM.Stage.TAXI_OUT, "FL1 starts TaxiOut")
	_check(sim.get_state(FL2) == SIM.FlightState.READY_TO_DEPART, "FL2 waits for the runway")

	sim.stage_finished(FL1)  # FL1 TaxiOut ends -> gate 0 released
	_check(sim.get_state(FL3) != SIM.FlightState.REQUESTED, "third flight gets a gate once one is released")
	_check(sim.gate_of(FL3) == 0, "third flight takes gate 0")


func _case_wrong_stage_calls() -> void:
	var sim = SIM.new()
	_check(sim.stage_finished(FL1) == SIM.Result.UNKNOWN_FLIGHT, "unknown flight is rejected")
	sim.request_flight(FL1)
	sim.request_flight(FL2)
	sim.request_flight(FL3)
	_check(sim.stage_finished(FL3) == SIM.Result.STAGE_MISMATCH, "flight with no stage is rejected")
	_check(sim.get_state(FL3) == SIM.FlightState.REQUESTED, "rejected call leaves state unchanged")
	_check(sim.reservations.free_gate_count() == 0, "rejected call leaves gates unchanged")


func _on_stage_started_record_gate(flight_id: StringName, stage: int, gate_index: int) -> void:
	if stage == SIM.Stage.TAXI_IN:
		_taxi_in_gates[flight_id] = gate_index


## Runs a fixed schedule of flights to completion. After every step it
## checks the rules. Flights arrive at fixed points in the run.
func _case_full_run() -> void:
	var sim = SIM.new()
	_taxi_in_gates.clear()
	var gate_releases: Array = []
	var runway_releases: Array = []
	var completions: Array = []
	sim.reservations.gate_released.connect(func(_index: int, id: StringName) -> void: gate_releases.append(id))
	sim.reservations.runway_released.connect(func(id: StringName) -> void: runway_releases.append(id))
	sim.flight_completed.connect(func(id: StringName) -> void: completions.append(id))
	sim.stage_started.connect(_on_stage_started_record_gate)

	var pending: Array = [FL1, FL2, FL3, FL4, FL5]
	var flight_count: int = pending.size()
	var steps: int = 0
	while steps < MAX_STEPS:
		steps += 1
		if steps % 40 == 1 and not pending.is_empty():
			sim.request_flight(pending.pop_front())
		var active: StringName = _first_active(sim)
		if active != RM.NO_AIRCRAFT:
			sim.stage_finished(active)
		else:
			sim.tick(STEP_SECONDS)
		_check_invariants(sim)
		if pending.is_empty() and sim.all_completed():
			break

	_check(sim.all_completed(), "every flight completes within %d steps (ran %d)" % [MAX_STEPS, steps])
	_check(gate_releases.size() == flight_count, "each flight releases its gate exactly once")
	_check(runway_releases.size() == flight_count * 2, "each flight releases the runway exactly twice")
	_check(completions.size() == flight_count, "each flight completes exactly once")
	_check(sim.reservations.free_gate_count() == sim.reservations.gate_count(), "all gates free at the end")
	_check(sim.reservations.is_runway_free(), "runway free at the end")
	for flight_id in sim.flight_ids():
		_check(sim.gate_of(flight_id) == -1, "%s holds no gate at the end" % flight_id)
		_check(_taxi_in_gates.has(flight_id), "%s reached its stand" % flight_id)


# --- Helpers -----------------------------------------------------------------


## Plays a flight through arrival until it is parked in TURNAROUND.
func _park(sim, flight_id: StringName) -> void:
	sim.stage_finished(flight_id)  # Landing
	sim.stage_finished(flight_id)  # RunwayExit
	sim.stage_finished(flight_id)  # TaxiIn


func _first_active(sim) -> StringName:
	for flight_id in sim.flight_ids():
		if sim.get_stage(flight_id) != SIM.Stage.NONE:
			return flight_id
	return RM.NO_AIRCRAFT


func _check_invariants(sim) -> void:
	var holders: int = 0
	for flight_id in sim.flight_ids():
		var stage: int = sim.get_stage(flight_id)
		if sim.is_runway_stage(stage):
			holders += 1
			_check(sim.reservations.holds_runway(flight_id), "%s on the runway holds it" % flight_id)
		var gate: int = sim.gate_of(flight_id)
		if gate >= 0:
			_check(sim.reservations.gate_owner(gate) == flight_id, "%s owns gate %d" % [flight_id, gate])
		if sim.get_state(flight_id) == SIM.FlightState.REQUESTED:
			_check(gate == -1, "%s has no gate while REQUESTED" % flight_id)
	_check(holders <= 1, "at most one flight on the runway (found %d)" % holders)
	_check((holders == 0) == sim.reservations.is_runway_free(), "runway ownership matches flight stages")


func _run_case(case_name: String, case_fn: Callable) -> void:
	_current_case = case_name
	_cases += 1
	case_fn.call()


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		print("  FAIL [%s] %s" % [_current_case, message])


func _report() -> void:
	print("")
	print("Cases: %d, checks: %d, failures: %d" % [_cases, _checks, _failures])
	print("PASS" if _failures == 0 else "FAIL")

extends RefCounted

## M2 flight flow: the one place that decides which flight may move on.
##
## Pure simulation. It creates no nodes and uses no Path3D or scene timers.
## The presentation layer reports when a visual stage ends by calling
## [method stage_finished], and it drives turnaround time with [method tick].
##
## Gates and the runway are held through a [code]ReservationManager[/code]
## instance. Rules (docs/M2_ARCHITECTURE.md, sections 3.6 and 3.7):
## [br]- A flight takes the lowest free gate as soon as one exists, then waits
##   for the runway. A failed reservation changes nothing and is retried later.
## [br]- The runway is held from the start of Landing until RunwayExit ends.
## [br]- The runway is held from the start of TaxiOut until Takeoff ends.
## [br]- A departing flight reserves the runway before it leaves its gate.
## [br]- The gate is released when TaxiOut ends (the departing plane is on the
##   runway). The gate is held during TurnAround.
## [br]- Every release happens exactly once.

signal flight_requested(flight_id: StringName)
signal flight_state_changed(flight_id: StringName, state: int)
signal stage_started(flight_id: StringName, stage: int, gate_index: int)
signal flight_completed(flight_id: StringName)


## Flight states, using the names from ARCHITECTURE.md section 7.
enum FlightState {
	REQUESTED,
	GATE_ASSIGNED,
	LANDING,
	TAXIING,
	AT_GATE,
	TURNAROUND,
	READY_TO_DEPART,
	DEPARTED,
}

## Visual stage the presentation must play for a flight.
enum Stage {
	NONE,
	LANDING,
	RUNWAY_EXIT,
	TAXI_IN,
	TAXI_OUT,
	TAKEOFF,
}

enum Result {
	OK = 0,
	INVALID_FLIGHT_ID,
	DUPLICATE_FLIGHT,
	UNKNOWN_FLIGHT,
	STAGE_MISMATCH,
}

const RM := preload("res://scripts/simulation/reservation_manager.gd")

## Placeholder turnaround time (matches the M1 parking time).
const DEFAULT_TURNAROUND_SECONDS: float = 5.0

## ReservationManager instance. Read it for queries; change it only through
## this script so the flight state stays in step with it.
var reservations

var _turnaround_seconds: float = DEFAULT_TURNAROUND_SECONDS
## StringName flight_id -> Dictionary {state, stage, turnaround_left, completed}
var _flights: Dictionary = {}
var _order: Array[StringName] = []


func _init(gate_count: int = 2, turnaround_seconds: float = DEFAULT_TURNAROUND_SECONDS) -> void:
	reservations = RM.new(gate_count)
	_turnaround_seconds = turnaround_seconds


## Creates a flight in REQUESTED, then lets every flight that can move, move.
func request_flight(flight_id: StringName) -> int:
	if flight_id == RM.NO_AIRCRAFT:
		return Result.INVALID_FLIGHT_ID
	if _flights.has(flight_id):
		return Result.DUPLICATE_FLIGHT
	_flights[flight_id] = {
		"state": FlightState.REQUESTED,
		"stage": Stage.NONE,
		"turnaround_left": 0.0,
		"completed": false,
	}
	_order.append(flight_id)
	flight_requested.emit(flight_id)
	_pump()
	return Result.OK


## Advances turnaround timers. Call once per frame, or from a test.
func tick(delta: float) -> void:
	if delta <= 0.0:
		return
	for flight_id in _order:
		var flight: Dictionary = _flights[flight_id]
		if flight["state"] == FlightState.TURNAROUND:
			flight["turnaround_left"] = maxf(flight["turnaround_left"] - delta, 0.0)
			if flight["turnaround_left"] <= 0.0:
				_set_state(flight_id, FlightState.READY_TO_DEPART)
	_pump()


## Called by the presentation when the visual path for the flight's current
## stage has finished. Moves the flight to its next stage.
func stage_finished(flight_id: StringName) -> int:
	if not _flights.has(flight_id):
		return Result.UNKNOWN_FLIGHT
	var flight: Dictionary = _flights[flight_id]
	var stage: int = flight["stage"]
	if stage == Stage.NONE:
		return Result.STAGE_MISMATCH

	if stage == Stage.LANDING:
		_set_state(flight_id, FlightState.TAXIING)
		_start_stage(flight_id, Stage.RUNWAY_EXIT)
	elif stage == Stage.RUNWAY_EXIT:
		var released: int = reservations.release_runway(flight_id)
		assert(released == RM.Result.OK)
		_start_stage(flight_id, Stage.TAXI_IN)
	elif stage == Stage.TAXI_IN:
		flight["stage"] = Stage.NONE
		_set_state(flight_id, FlightState.AT_GATE)
		_set_state(flight_id, FlightState.TURNAROUND)
		flight["turnaround_left"] = _turnaround_seconds
	elif stage == Stage.TAXI_OUT:
		var gate_released: int = reservations.release_gate(flight_id)
		assert(gate_released == RM.Result.OK)
		_start_stage(flight_id, Stage.TAKEOFF)
	elif stage == Stage.TAKEOFF:
		var runway_released: int = reservations.release_runway(flight_id)
		assert(runway_released == RM.Result.OK)
		flight["stage"] = Stage.NONE
		flight["completed"] = true
		flight_completed.emit(flight_id)
	_pump()
	return Result.OK


func get_state(flight_id: StringName) -> int:
	if not _flights.has(flight_id):
		return -1
	return _flights[flight_id]["state"]


func get_stage(flight_id: StringName) -> int:
	if not _flights.has(flight_id):
		return Stage.NONE
	return _flights[flight_id]["stage"]


func gate_of(flight_id: StringName) -> int:
	return reservations.gate_of(flight_id)


func turnaround_remaining(flight_id: StringName) -> float:
	if not _flights.has(flight_id):
		return 0.0
	return _flights[flight_id]["turnaround_left"]


func is_completed(flight_id: StringName) -> bool:
	return _flights.has(flight_id) and _flights[flight_id]["completed"]


## True when at least one flight exists and every flight has finished Takeoff.
func all_completed() -> bool:
	if _order.is_empty():
		return false
	for flight_id in _order:
		if not _flights[flight_id]["completed"]:
			return false
	return true


func flight_ids() -> Array[StringName]:
	return _order.duplicate()


## True for stages during which the flight is on the runway strip.
func is_runway_stage(stage: int) -> bool:
	return stage == Stage.LANDING \
		or stage == Stage.RUNWAY_EXIT \
		or stage == Stage.TAXI_OUT \
		or stage == Stage.TAKEOFF


# --- Internal ----------------------------------------------------------------


## Repeats until nothing else can move. Each successful step changes a flight's
## state irreversibly, so the loop always ends.
func _pump() -> void:
	var progressed: bool = true
	while progressed:
		progressed = false
		for flight_id in _order:
			if _try_advance(flight_id):
				progressed = true


func _try_advance(flight_id: StringName) -> bool:
	var flight: Dictionary = _flights[flight_id]
	var state: int = flight["state"]

	if state == FlightState.REQUESTED:
		if reservations.has_free_gate() and reservations.reserve_gate(flight_id) == RM.Result.OK:
			_set_state(flight_id, FlightState.GATE_ASSIGNED)
			return true
	elif state == FlightState.GATE_ASSIGNED:
		if reservations.is_runway_free() and reservations.reserve_runway(flight_id) == RM.Result.OK:
			_set_state(flight_id, FlightState.LANDING)
			_start_stage(flight_id, Stage.LANDING)
			return true
	elif state == FlightState.READY_TO_DEPART:
		if reservations.is_runway_free() and reservations.reserve_runway(flight_id) == RM.Result.OK:
			_set_state(flight_id, FlightState.DEPARTED)
			_start_stage(flight_id, Stage.TAXI_OUT)
			return true
	return false


func _set_state(flight_id: StringName, state: int) -> void:
	var flight: Dictionary = _flights[flight_id]
	flight["state"] = state
	flight_state_changed.emit(flight_id, state)


func _start_stage(flight_id: StringName, stage: int) -> void:
	var flight: Dictionary = _flights[flight_id]
	flight["stage"] = stage
	stage_started.emit(flight_id, stage, reservations.gate_of(flight_id))

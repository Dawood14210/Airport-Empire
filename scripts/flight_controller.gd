extends Node3D
class_name FlightController

## Owns the aircraft movement state, the parking timer and the cycle count.
## Runs a fixed number of landing -> parking -> takeoff cycles, then stops.

enum State {
	IDLE,
	LANDING,
	TAXI_IN,
	PARKING,
	TAXI_OUT,
	TAKEOFF,
	COMPLETE,
}

const CYCLES_TO_RUN: int = 5
const PARKING_SECONDS: float = 5.0
const AIRCRAFT_SPEED: float = 10.0

@export var aircraft_path: NodePath
@export var landing_path: NodePath
@export var taxi_in_path: NodePath
@export var taxi_out_path: NodePath
@export var takeoff_path: NodePath

var state: State = State.IDLE
var cycle_count: int = 0

var _aircraft: Aircraft
var _parking_timer: Timer
var _paths: Dictionary = {}


func _ready() -> void:
	_aircraft = get_node(aircraft_path) as Aircraft
	_paths = {
		State.LANDING: get_node(landing_path) as Path3D,
		State.TAXI_IN: get_node(taxi_in_path) as Path3D,
		State.TAXI_OUT: get_node(taxi_out_path) as Path3D,
		State.TAKEOFF: get_node(takeoff_path) as Path3D,
	}
	_aircraft.path_finished.connect(_on_path_finished)
	_parking_timer = Timer.new()
	_parking_timer.name = "ParkingTimer"
	_parking_timer.one_shot = true
	_parking_timer.wait_time = PARKING_SECONDS
	_parking_timer.timeout.connect(_on_parking_timer_timeout)
	add_child(_parking_timer)
	_start_cycle()


func _start_cycle() -> void:
	_begin_stage(State.LANDING)


func _begin_stage(next_state: State) -> void:
	state = next_state
	_aircraft.follow_path(_paths[next_state], AIRCRAFT_SPEED)


func _on_path_finished() -> void:
	match state:
		State.LANDING:
			_begin_stage(State.TAXI_IN)
		State.TAXI_IN:
			state = State.PARKING
			_parking_timer.start()
		State.TAXI_OUT:
			_begin_stage(State.TAKEOFF)
		State.TAKEOFF:
			_complete_cycle()


func _on_parking_timer_timeout() -> void:
	if state != State.PARKING:
		return
	_begin_stage(State.TAXI_OUT)


func _complete_cycle() -> void:
	cycle_count += 1
	if cycle_count >= CYCLES_TO_RUN:
		state = State.COMPLETE
		print("M1 complete")
		return
	_start_cycle()

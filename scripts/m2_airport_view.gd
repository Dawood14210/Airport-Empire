extends Node3D

## M2 presentation: draws a two-gate airport, creates one Aircraft per flight,
## and plays the stages that AirportSimulation asks for.
##
## This script owns no airport rules. AirportSimulation decides the stage, the
## gate and the runway of every flight. This view only moves nodes and reports
## "path finished" back to the simulation. The M1 scene and scripts are not used.

const SIM := preload("res://scripts/simulation/airport_simulation.gd")
const AIRCRAFT_SCENE: PackedScene = preload("res://scenes/Aircraft.tscn")

const GATE_COUNT: int = 2
## Placeholder turnaround time, matching the M1 parking time.
const TURNAROUND_SECONDS: float = 5.0
## Reference speed from docs/M2_ARCHITECTURE.md section 3.3.
const AIRCRAFT_SPEED: float = 10.0
## Gate 0 is east of the runway (+x), gate 1 is west (-x).
const GATE_SIDE: Array = [1.0, -1.0]

## Placeholder demo schedule. Moves to data files in M4.
@export var demo_flight_count: int = 4
@export var demo_interval_seconds: float = 6.0

var _sim
var _paths: Dictionary = {}     # String path key -> Path3D
var _aircraft: Dictionary = {}  # StringName flight_id -> Aircraft node
var _spawn_timer: Timer
var _spawned: int = 0


func _ready() -> void:
	_build_world()
	_build_paths()

	_sim = SIM.new(GATE_COUNT, TURNAROUND_SECONDS)
	_sim.flight_requested.connect(_on_flight_requested)
	_sim.stage_started.connect(_on_stage_started)
	_sim.flight_completed.connect(_on_flight_completed)

	_spawn_timer = Timer.new()
	_spawn_timer.wait_time = demo_interval_seconds
	_spawn_timer.timeout.connect(_on_spawn_timer_timeout)
	add_child(_spawn_timer)
	spawn_flight()
	_spawn_timer.start()


func _process(delta: float) -> void:
	_sim.tick(delta)


## Creates the next demo flight. Returns the simulation result code.
func spawn_flight() -> int:
	_spawned += 1
	var flight_id := StringName("FL%03d" % _spawned)
	return _sim.request_flight(flight_id)


func _on_spawn_timer_timeout() -> void:
	if _spawned >= demo_flight_count:
		_spawn_timer.stop()
		return
	spawn_flight()


func _on_flight_requested(flight_id: StringName) -> void:
	var aircraft = AIRCRAFT_SCENE.instantiate()
	aircraft.name = String(flight_id)
	aircraft.visible = false
	add_child(aircraft)
	aircraft.path_finished.connect(_on_path_finished.bind(flight_id))
	_aircraft[flight_id] = aircraft


func _on_stage_started(flight_id: StringName, stage: int, gate_index: int) -> void:
	var aircraft = _aircraft[flight_id]
	aircraft.visible = true
	aircraft.follow_path(_paths[_path_key(stage, gate_index)], AIRCRAFT_SPEED)


func _on_path_finished(flight_id: StringName) -> void:
	_sim.stage_finished(flight_id)


func _on_flight_completed(flight_id: StringName) -> void:
	var aircraft = _aircraft[flight_id]
	_aircraft.erase(flight_id)
	aircraft.queue_free()
	if _spawned >= demo_flight_count and _sim.all_completed():
		print("M2 demo complete: %d flights" % _spawned)


## Maps a simulation stage and gate to the path it is drawn on.
func _path_key(stage: int, gate_index: int) -> String:
	if stage == SIM.Stage.LANDING:
		return "landing"
	if stage == SIM.Stage.TAKEOFF:
		return "takeoff"
	if stage == SIM.Stage.RUNWAY_EXIT:
		return "runway_exit_%d" % gate_index
	if stage == SIM.Stage.TAXI_IN:
		return "taxi_in_%d" % gate_index
	if stage == SIM.Stage.TAXI_OUT:
		return "taxi_out_%d" % gate_index
	push_error("No path for stage %d" % stage)
	return ""


func _build_paths() -> void:
	# Shared runway paths. Only the runway holder uses them, so they never overlap.
	_add_path("landing", [Vector3(0, 8, -45), Vector3(0, 0.7, -30), Vector3(0, 0.7, 12)])
	_add_path("takeoff", [Vector3(0, 0.7, -30), Vector3(0, 0.7, 20), Vector3(0, 10, 50)])
	var junction := Vector3(0, 0.7, 12)
	for gate_index in range(GATE_COUNT):
		var side: float = GATE_SIDE[gate_index]
		var stand := Vector3(18.0 * side, 0.7, 12)
		var clear_point := Vector3(8.0 * side, 0.7, 12)
		_add_path("runway_exit_%d" % gate_index, [junction, clear_point])
		_add_path("taxi_in_%d" % gate_index, [clear_point, stand])
		_add_path("taxi_out_%d" % gate_index, [stand, clear_point, junction, Vector3(0, 0.7, -30)])


func _add_path(key: String, points: Array) -> void:
	var curve := Curve3D.new()
	for point in points:
		curve.add_point(point)
	var path := Path3D.new()
	path.name = "Path_" + key
	path.curve = curve
	add_child(path)
	_paths[key] = path


func _build_world() -> void:
	var camera := Camera3D.new()
	add_child(camera)
	camera.position = Vector3(0, 55, 40)
	camera.look_at(Vector3.ZERO, Vector3.UP)
	camera.current = true

	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-50, 30, 0)
	add_child(light)

	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(100, 100)
	ground.mesh = plane
	ground.material_override = _material(Color(0.63, 0.63, 0.63))
	add_child(ground)

	_add_box(Vector3(12, 0.2, 70), Vector3(0, 0.1, 0), Color(0.19, 0.19, 0.2))
	for gate_index in range(GATE_COUNT):
		var side: float = GATE_SIDE[gate_index]
		_add_box(Vector3(15, 0.2, 4), Vector3(13.5 * side, 0.1, 12), Color(0.25, 0.25, 0.27))
		_add_box(Vector3(4.5, 0.04, 5.5), Vector3(18.0 * side, 0.18, 12), Color(0.95, 0.82, 0.2))


func _add_box(size: Vector3, center: Vector3, color: Color) -> void:
	var box := BoxMesh.new()
	box.size = size
	var mesh_instance := MeshInstance3D.new()
	mesh_instance.mesh = box
	mesh_instance.material_override = _material(color)
	mesh_instance.position = center
	add_child(mesh_instance)


func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	return material

extends Node3D
class_name Aircraft

## Moves the aircraft along one Path3D at a time.
## The aircraft only reports when it reaches the end of the path.
## State and sequencing are owned by FlightController.

signal path_finished

const LOOK_AHEAD: float = 0.5

var _path: Path3D = null
var _length: float = 0.0
var _distance: float = 0.0
var _speed: float = 0.0
var _is_moving: bool = false


func follow_path(path: Path3D, speed: float) -> void:
	_path = path
	_length = path.curve.get_baked_length()
	_distance = 0.0
	_speed = speed
	_is_moving = true
	_place_on_path()
	if _length <= 0.0:
		_finish()


func is_moving() -> bool:
	return _is_moving


func _process(delta: float) -> void:
	if not _is_moving:
		return
	_distance = minf(_distance + _speed * delta, _length)
	_place_on_path()
	if _distance >= _length:
		_finish()


func _finish() -> void:
	_is_moving = false
	path_finished.emit()


func _place_on_path() -> void:
	if _path == null:
		return
	var curve: Curve3D = _path.curve
	var local_position: Vector3 = curve.sample_baked(_distance)
	var behind: Vector3 = curve.sample_baked(maxf(_distance - LOOK_AHEAD, 0.0))
	var ahead: Vector3 = curve.sample_baked(minf(_distance + LOOK_AHEAD, _length))
	var forward: Vector3 = ahead - behind
	global_position = _path.to_global(local_position)
	# The nose is at the -Z end, so look_at points the nose along the travel direction.
	if forward.length_squared() > 0.0001:
		look_at(global_position + forward, Vector3.UP)

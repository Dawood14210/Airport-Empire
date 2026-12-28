extends RefCounted
class_name ReservationManager

## Tracks who holds the airport's gates and runway: two gates, one runway.
##
## This is a standalone simulation service. It extends [RefCounted], creates no
## nodes and never touches the scene tree, so it can be unit tested headlessly
## and reused by any presentation layer.
##
## Aircraft are identified by a [StringName] id (the same flight id used by the
## rest of the simulation). Gates are identified by an index in
## [code]0 .. gate_count - 1[/code]; there is exactly one runway, referred to by
## [constant RUNWAY_INDEX].
##
## Rules enforced here:
## [br]- A gate, and the runway, can be held by at most one aircraft at a time.
## [br]- An aircraft can hold at most one gate. Re-reserving a gate it already
##   holds is rejected as well, so a booking can never be counted twice.
## [br]- Only the owning aircraft can release a reservation.
## [br]- A rejected call changes no state and emits no success signal. It
##   returns one of the [enum Result] codes and emits
##   [signal reservation_rejected].
## [br]- Gate and runway holds are independent, so one aircraft may hold a gate
##   and the runway at the same time (for example while it is parking).
##
## Example:
## [codeblock]
## var manager := ReservationManager.new()
## var code := manager.reserve_gate(&"FL001")
## if code == ReservationManager.Result.OK:
##     print("gate ", manager.gate_of(&"FL001"))
## [/codeblock]


## Outcome of a reserve or release call. Every mutating method returns one of
## these codes instead of a bare bool so the caller can react to the exact
## failure ("all gates are busy" is a different message than "you do not own
## that gate").
enum Result {
	OK = 0,
	## The aircraft id was empty, which can never own a reservation.
	INVALID_AIRCRAFT_ID = 1,
	## The gate index is outside [code]0 .. gate_count - 1[/code].
	UNKNOWN_GATE = 2,
	## Automatic gate selection found no free gate.
	NO_FREE_GATE = 3,
	## The aircraft already holds a gate; one aircraft may hold only one gate.
	AIRCRAFT_HAS_GATE = 4,
	## The requested gate is held by another aircraft.
	GATE_OCCUPIED = 5,
	## The aircraft already holds the runway.
	ALREADY_HOLDS_RUNWAY = 6,
	## The runway is held by another aircraft.
	RUNWAY_OCCUPIED = 7,
	## Release failed because the gate is already free.
	GATE_NOT_RESERVED = 8,
	## Release failed because another aircraft holds the gate.
	NOT_GATE_OWNER = 9,
	## Release failed because the runway is already free.
	RUNWAY_NOT_RESERVED = 10,
	## Release failed because another aircraft holds the runway.
	NOT_RUNWAY_OWNER = 11,
}

## Which kind of resource a signal or rejection refers to.
enum ResourceKind {
	GATE = 0,
	RUNWAY = 1,
}

## Gates available in the first prototype airport.
const DEFAULT_GATE_COUNT: int = 2
## Runways available in the first prototype airport.
const RUNWAY_COUNT: int = 1
## The only runway index; the runway signal payloads do not need it, but
## rejection signals report it for consistency.
const RUNWAY_INDEX: int = 0
## Pass this as [code]gate_index[/code] to reserve or release whichever gate the
## manager chooses (reserve: lowest free gate; release: the caller's gate).
const AUTO_GATE: int = -1
## Returned by [method gate_of] when the aircraft holds no gate.
const NO_GATE: int = -1
## Owner value used for a free resource.
const NO_AIRCRAFT: StringName = &""

# Names for result_to_string(); keeps logging cheap and readable.
const RESULT_NAMES: Dictionary = {
	Result.OK: "OK",
	Result.INVALID_AIRCRAFT_ID: "INVALID_AIRCRAFT_ID",
	Result.UNKNOWN_GATE: "UNKNOWN_GATE",
	Result.NO_FREE_GATE: "NO_FREE_GATE",
	Result.AIRCRAFT_HAS_GATE: "AIRCRAFT_HAS_GATE",
	Result.GATE_OCCUPIED: "GATE_OCCUPIED",
	Result.ALREADY_HOLDS_RUNWAY: "ALREADY_HOLDS_RUNWAY",
	Result.RUNWAY_OCCUPIED: "RUNWAY_OCCUPIED",
	Result.GATE_NOT_RESERVED: "GATE_NOT_RESERVED",
	Result.NOT_GATE_OWNER: "NOT_GATE_OWNER",
	Result.RUNWAY_NOT_RESERVED: "RUNWAY_NOT_RESERVED",
	Result.NOT_RUNWAY_OWNER: "NOT_RUNWAY_OWNER",
}

## Emitted after a gate has been reserved for [param aircraft_id].
signal gate_reserved(gate_index: int, aircraft_id: StringName)
## Emitted after a gate has been freed by [param aircraft_id].
signal gate_released(gate_index: int, aircraft_id: StringName)
## Emitted after the runway has been reserved for [param aircraft_id].
signal runway_reserved(aircraft_id: StringName)
## Emitted after the runway has been freed by [param aircraft_id].
signal runway_released(aircraft_id: StringName)
## Emitted for every rejected call, after the state was left untouched.
## [param reason] is one of the non-[constant Result.OK] [enum Result] values,
## except [constant Result.NO_FREE_GATE], which reports [constant NO_GATE] as
## [param index] because no gate was chosen.
signal reservation_rejected(kind: ResourceKind, index: int, aircraft_id: StringName, reason: Result)

# Owner of each gate, indexed by gate index. NO_AIRCRAFT when the gate is free.
var _gate_owners: Array[StringName] = []
# Reverse index: aircraft id -> gate index. Keeps "one gate per aircraft" cheap.
var _aircraft_gate: Dictionary = {}
# Owner of the single runway. NO_AIRCRAFT when it is free.
var _runway_owner: StringName = NO_AIRCRAFT


## Builds an airport with [param gate_count] gates and one runway.
func _init(gate_count: int = DEFAULT_GATE_COUNT) -> void:
	assert(gate_count >= 1, "A ReservationManager needs at least one gate.")
	var resolved_gate_count: int = maxi(gate_count, 1)
	_gate_owners.resize(resolved_gate_count)
	for gate_index in resolved_gate_count:
		_gate_owners[gate_index] = NO_AIRCRAFT


# --- Gates -------------------------------------------------------------------


## Reserves [param gate_index] for [param aircraft_id].
##
## Pass [constant AUTO_GATE] to take the lowest free gate. Returns
## [constant Result.OK] on success and otherwise one of
## [constant Result.INVALID_AIRCRAFT_ID], [constant Result.AIRCRAFT_HAS_GATE],
## [constant Result.NO_FREE_GATE], [constant Result.UNKNOWN_GATE] or
## [constant Result.GATE_OCCUPIED].
func reserve_gate(aircraft_id: StringName, gate_index: int = AUTO_GATE) -> int:
	if aircraft_id == NO_AIRCRAFT:
		return _reject(ResourceKind.GATE, NO_GATE, aircraft_id, Result.INVALID_AIRCRAFT_ID)

	# Checked before the gate itself so a second booking by the same aircraft is
	# never mistaken for a successful reservation of "its" gate.
	if _aircraft_gate.has(aircraft_id):
		return _reject(
			ResourceKind.GATE, int(_aircraft_gate[aircraft_id]), aircraft_id, Result.AIRCRAFT_HAS_GATE
		)

	var target_gate: int = gate_index
	if target_gate == AUTO_GATE:
		target_gate = _first_free_gate()
		if target_gate == NO_GATE:
			return _reject(ResourceKind.GATE, NO_GATE, aircraft_id, Result.NO_FREE_GATE)
	elif not _is_valid_gate(target_gate):
		return _reject(ResourceKind.GATE, target_gate, aircraft_id, Result.UNKNOWN_GATE)

	if _gate_owners[target_gate] != NO_AIRCRAFT:
		return _reject(ResourceKind.GATE, target_gate, aircraft_id, Result.GATE_OCCUPIED)

	_gate_owners[target_gate] = aircraft_id
	_aircraft_gate[aircraft_id] = target_gate
	gate_reserved.emit(target_gate, aircraft_id)
	return Result.OK


## Releases [param gate_index] on behalf of [param aircraft_id].
##
## Pass [constant AUTO_GATE] to release whichever gate the aircraft holds.
## Returns [constant Result.OK] on success and otherwise one of
## [constant Result.INVALID_AIRCRAFT_ID], [constant Result.UNKNOWN_GATE],
## [constant Result.GATE_NOT_RESERVED] or [constant Result.NOT_GATE_OWNER].
## The gate is never freed for an aircraft that does not own it.
func release_gate(aircraft_id: StringName, gate_index: int = AUTO_GATE) -> int:
	if aircraft_id == NO_AIRCRAFT:
		return _reject(ResourceKind.GATE, NO_GATE, aircraft_id, Result.INVALID_AIRCRAFT_ID)

	var target_gate: int = gate_index
	if target_gate == AUTO_GATE:
		if not _aircraft_gate.has(aircraft_id):
			return _reject(ResourceKind.GATE, NO_GATE, aircraft_id, Result.GATE_NOT_RESERVED)
		target_gate = int(_aircraft_gate[aircraft_id])
	elif not _is_valid_gate(target_gate):
		return _reject(ResourceKind.GATE, target_gate, aircraft_id, Result.UNKNOWN_GATE)

	var owner_id: StringName = _gate_owners[target_gate]
	if owner_id == NO_AIRCRAFT:
		return _reject(ResourceKind.GATE, target_gate, aircraft_id, Result.GATE_NOT_RESERVED)
	if owner_id != aircraft_id:
		return _reject(ResourceKind.GATE, target_gate, aircraft_id, Result.NOT_GATE_OWNER)

	_free_gate(target_gate)
	return Result.OK


## Returns the gate index held by [param aircraft_id], or [constant NO_GATE].
func gate_of(aircraft_id: StringName) -> int:
	if aircraft_id == NO_AIRCRAFT or not _aircraft_gate.has(aircraft_id):
		return NO_GATE
	return int(_aircraft_gate[aircraft_id])


## Returns the aircraft holding [param gate_index], or [constant NO_AIRCRAFT].
## Out-of-range indices report [constant NO_AIRCRAFT].
func gate_owner(gate_index: int) -> StringName:
	if not _is_valid_gate(gate_index):
		return NO_AIRCRAFT
	return _gate_owners[gate_index]


## True when [param gate_index] exists and nobody holds it.
func is_gate_free(gate_index: int) -> bool:
	return _is_valid_gate(gate_index) and _gate_owners[gate_index] == NO_AIRCRAFT


## True when [param aircraft_id] holds a gate.
func holds_gate(aircraft_id: StringName) -> bool:
	return gate_of(aircraft_id) != NO_GATE


## Number of gates in this airport.
func gate_count() -> int:
	return _gate_owners.size()


## Number of gates nobody holds.
func free_gate_count() -> int:
	var free_count: int = 0
	for gate_index in _gate_owners.size():
		if _gate_owners[gate_index] == NO_AIRCRAFT:
			free_count += 1
	return free_count


## Gate indices nobody holds, in ascending order.
func free_gate_indices() -> Array[int]:
	var free_gates: Array[int] = []
	for gate_index in _gate_owners.size():
		if _gate_owners[gate_index] == NO_AIRCRAFT:
			free_gates.append(gate_index)
	return free_gates


## True when at least one gate is free.
func has_free_gate() -> bool:
	return free_gate_count() > 0


# --- Runway ------------------------------------------------------------------


## Reserves the runway for [param aircraft_id].
##
## Holding a gate does not matter here, and holding the runway does not block
## gate reservations. Returns [constant Result.OK] on success and otherwise one
## of [constant Result.INVALID_AIRCRAFT_ID],
## [constant Result.ALREADY_HOLDS_RUNWAY] or [constant Result.RUNWAY_OCCUPIED].
func reserve_runway(aircraft_id: StringName) -> int:
	if aircraft_id == NO_AIRCRAFT:
		return _reject(ResourceKind.RUNWAY, RUNWAY_INDEX, aircraft_id, Result.INVALID_AIRCRAFT_ID)
	if _runway_owner == aircraft_id:
		return _reject(
			ResourceKind.RUNWAY, RUNWAY_INDEX, aircraft_id, Result.ALREADY_HOLDS_RUNWAY
		)
	if _runway_owner != NO_AIRCRAFT:
		return _reject(ResourceKind.RUNWAY, RUNWAY_INDEX, aircraft_id, Result.RUNWAY_OCCUPIED)

	_runway_owner = aircraft_id
	runway_reserved.emit(aircraft_id)
	return Result.OK


## Releases the runway on behalf of [param aircraft_id].
##
## Returns [constant Result.OK] on success and otherwise one of
## [constant Result.INVALID_AIRCRAFT_ID], [constant Result.RUNWAY_NOT_RESERVED]
## or [constant Result.NOT_RUNWAY_OWNER].
func release_runway(aircraft_id: StringName) -> int:
	if aircraft_id == NO_AIRCRAFT:
		return _reject(ResourceKind.RUNWAY, RUNWAY_INDEX, aircraft_id, Result.INVALID_AIRCRAFT_ID)
	if _runway_owner == NO_AIRCRAFT:
		return _reject(ResourceKind.RUNWAY, RUNWAY_INDEX, aircraft_id, Result.RUNWAY_NOT_RESERVED)
	if _runway_owner != aircraft_id:
		return _reject(ResourceKind.RUNWAY, RUNWAY_INDEX, aircraft_id, Result.NOT_RUNWAY_OWNER)

	_runway_owner = NO_AIRCRAFT
	runway_released.emit(aircraft_id)
	return Result.OK


## Returns the aircraft holding the runway, or [constant NO_AIRCRAFT].
func runway_owner() -> StringName:
	return _runway_owner


## True when nobody holds the runway.
func is_runway_free() -> bool:
	return _runway_owner == NO_AIRCRAFT


## True when [param aircraft_id] holds the runway.
func holds_runway(aircraft_id: StringName) -> bool:
	return aircraft_id != NO_AIRCRAFT and _runway_owner == aircraft_id


## Number of runways in this airport. Always [constant RUNWAY_COUNT].
func runway_count() -> int:
	return RUNWAY_COUNT


# --- Bulk helpers ------------------------------------------------------------


## Releases everything [param aircraft_id] holds, for example when a flight
## leaves. Returns how many resources were freed (0, 1 or 2), so an unknown or
## empty id is a harmless no-op with no signals.
func release_all(aircraft_id: StringName) -> int:
	if aircraft_id == NO_AIRCRAFT:
		return 0

	var released: int = 0
	if _aircraft_gate.has(aircraft_id):
		_free_gate(int(_aircraft_gate[aircraft_id]))
		released += 1
	if _runway_owner == aircraft_id:
		_runway_owner = NO_AIRCRAFT
		runway_released.emit(aircraft_id)
		released += 1
	return released


## Frees every gate and the runway without emitting signals. Intended for a new
## game or for loading a save, where no listener should react per resource.
func clear_all() -> void:
	for gate_index in _gate_owners.size():
		_gate_owners[gate_index] = NO_AIRCRAFT
	_aircraft_gate.clear()
	_runway_owner = NO_AIRCRAFT


## Read-only copy of the current reservations, handy for debugging and saves.
func state_snapshot() -> Dictionary:
	return {
		"gate_owners": _gate_owners.duplicate(),
		"aircraft_gates": _aircraft_gate.duplicate(),
		"runway_owner": _runway_owner,
	}


# --- Static helpers ----------------------------------------------------------


## Human-readable name of a [enum Result] code, for logs and debug UI.
static func result_to_string(code: int) -> String:
	return RESULT_NAMES.get(code, "UNKNOWN_RESULT(%d)" % code)


# --- Internals ---------------------------------------------------------------


func _is_valid_gate(gate_index: int) -> bool:
	return gate_index >= 0 and gate_index < _gate_owners.size()


func _first_free_gate() -> int:
	for gate_index in _gate_owners.size():
		if _gate_owners[gate_index] == NO_AIRCRAFT:
			return gate_index
	return NO_GATE


# Frees a gate the caller has already proven to be valid and owned.
func _free_gate(gate_index: int) -> void:
	var owner_id: StringName = _gate_owners[gate_index]
	_gate_owners[gate_index] = NO_AIRCRAFT
	if owner_id != NO_AIRCRAFT and int(_aircraft_gate.get(owner_id, NO_GATE)) == gate_index:
		_aircraft_gate.erase(owner_id)
	gate_released.emit(gate_index, owner_id)


func _reject(kind: ResourceKind, index: int, aircraft_id: StringName, reason: Result) -> int:
	reservation_rejected.emit(kind, index, aircraft_id, reason)
	return reason

# M2 Architecture — Airport Management (planning document)

Status: **approved for implementation ("do m2")**. Implemented in `scripts/simulation/airport_simulation.gd`, `scripts/m2_airport_view.gd`, `scenes/airport_m2.tscn`, and `tests/test_airport_simulation.gd`. Open questions in section 8 were resolved with the recommended answers. The code has not yet been run in Godot 4.8.

Base: branch `m1-movement`, commit `c53a6e4`.
Related rules: `ARCHITECTURE.md`.

How to read this file:
- **Fact** = I checked it in the repository, on the remote, or by reading a file.
- **Assumption** = an idea or a guess. It must be confirmed before we rely on it.

---

## 1. Verified repository findings (facts)

I checked these on `m1-movement` at `c53a6e4`, and on the remote branch `origin/arena/e6694a68-airport-empire` at `c7e9108`.

### 1.1 M1 baseline (`m1-movement`, `c53a6e4`)

1. Tracked files are small: `project.godot`, `ARCHITECTURE.md`, `README.md`, `scenes/Airport.tscn`, `scenes/Aircraft.tscn`, `scripts/aircraft.gd`, `scripts/flight_controller.gd`, plus `.uid`, `.gitignore`, `.gitattributes`, `.editorconfig`, and icon files.
2. `project.godot` sets Godot features `4.8` and `GL Compatibility`. The main scene is `uid://dutyosumpaj6u` (`scenes/Airport.tscn`).
3. On `m1-movement` there is no `tests/` folder, no `scripts/simulation/` folder, and no files in `data/` or `assets/` (the folders exist on disk but are empty and untracked).
4. `scripts/aircraft.gd` (`class_name Aircraft`):
   - Has one `signal path_finished`.
   - Moves one node along one `Path3D` with a fixed speed.
   - Reports only "I reached the end of the path".
   - Has no flight ID and no knowledge of gates.
5. `scripts/flight_controller.gd` (`class_name FlightController`):
   - Owns a state machine: `IDLE, LANDING, TAXI_IN, PARKING, TAXI_OUT, TAKEOFF, COMPLETE`.
   - Constant `CYCLES_TO_RUN = 5`, `PARKING_SECONDS = 5.0`, `AIRCRAFT_SPEED = 10.0`.
   - Uses one `Aircraft`, one `Timer` (5 s, one-shot), and four exported path links (`landing_path`, `taxi_in_path`, `taxi_out_path`, `takeoff_path`).
   - Starts the cycle in `_ready()` and prints `M1 complete` after 5 cycles.
6. `scenes/Airport.tscn` has one gate stand at (18, 0.7, 12) with one `StandMarker`, one `Taxiway` box, one `Aircraft` instance, and four paths that all serve that single stand:
   - `Landing`: (0,8,-45) → (0,0.7,-30) → (0,0.7,12)
   - `TaxiIn`: (0,0.7,12) → (18,0.7,12)
   - `TaxiOut`: (18,0.7,12) → (0,0.7,12) → (0,0.7,-30)
   - `Takeoff`: (0,0.7,-30) → (0,0.7,20) → (0,10,50)
   - All paths sit at y = 0.7 on the ground. The aircraft starts at (0,8,-45).
7. The runway mesh is a box of size (12, 0.2, 70) at (0, 0.1, 0). So the runway strip is x = -6 to 6, z = -35 to 35.
8. **The paths reuse the runway.** `Landing` ends on the runway at (0,0.7,12). `TaxiOut` joins the runway around x = 6, z = 12, then drives back along the runway to z = -30. `Takeoff` then drives forward along the same strip from z = -30 to z = 20 and lifts off at z = 50. So a landing and a departing plane must not use the runway at the same time.
9. The M1 state names in code do not match the state names suggested in `ARCHITECTURE.md` (`REQUESTED, GATE_ASSIGNED, LANDING, TAXIING, AT_GATE, TURNAROUND, READY_TO_DEPART, DEPARTED`). M1 has no `REQUESTED`, no `GATE_ASSIGNED`, no `READY_TO_DEPART`, and no `DEPARTED`.
10. M1 has no money, no gates model, no flight ID, no save, and no UI. `README.md` still says the status is "Planning" and does not pin the Godot version (only `project.godot` does).
11. M1 was run headless on Godot 4.8 during its own task: 5 cycles, parking about 5.02 s per cycle, `M1 complete` printed once. It was not yet run on Android or watched on screen.

### 1.2 Reservation manager branch (`origin/arena/e6694a68-airport-empire`, `c7e9108`)

12. Remote branches exist on `origin`: `main`, `m1-movement`, `docs/m2-architecture`, and the arena branches. The reservation manager branch is named `arena/e6694a68-airport-empire` on the remote (not `arena3/reservation-manager`).
13. That branch adds exactly two files on top of the same M1 tree: `scripts/simulation/reservation_manager.gd` and `tests/test_reservation_manager.gd`. It does not touch M1 files or the scene. It is **not merged** into `m1-movement` or this docs branch.
14. `reservation_manager.gd` (`class_name ReservationManager`, `extends RefCounted`) is a standalone simulation helper. It creates no nodes, never touches the scene tree, and can run headless. **An implementation exists; it is just not merged yet.**
15. Its real interface (read from the file):
   - Aircraft IDs are `StringName`. Gates are **integer indices** `0 .. gate_count - 1`. There is one runway only, with constant `RUNWAY_INDEX = 0`.
   - `_init(gate_count: int = DEFAULT_GATE_COUNT)` with `DEFAULT_GATE_COUNT = 2`.
   - `AUTO_GATE = -1` picks the lowest free gate. `NO_GATE = -1`. `NO_AIRCRAFT = &""`.
   - Every mutating call returns an `int` code from `enum Result` (`OK = 0`, `INVALID_AIRCRAFT_ID`, `UNKNOWN_GATE`, `NO_FREE_GATE`, `AIRCRAFT_HAS_GATE`, `GATE_OCCUPIED`, `ALREADY_HOLDS_RUNWAY`, `RUNWAY_OCCUPIED`, `GATE_NOT_RESERVED`, `NOT_GATE_OWNER`, `RUNWAY_NOT_RESERVED`, `NOT_RUNWAY_OWNER`). It does not return a `bool` or a dictionary.
   - Gate methods: `reserve_gate(aircraft_id, gate_index = AUTO_GATE)`, `release_gate(aircraft_id, gate_index = AUTO_GATE)`, `gate_of(aircraft_id)`, `gate_owner(gate_index)`, `is_gate_free(gate_index)`, `holds_gate(aircraft_id)`, `gate_count()`, `free_gate_count()`, `free_gate_indices()`, `has_free_gate()`.
   - Runway methods: `reserve_runway(aircraft_id)`, `release_runway(aircraft_id)`, `runway_owner()`, `is_runway_free()`, `holds_runway(aircraft_id)`, `runway_count()`.
   - Helpers: `release_all(aircraft_id)` (returns how many resources were freed), `clear_all()`, `state_snapshot()`, static `result_to_string(code)`.
   - Signals: `gate_reserved(gate_index: int, aircraft_id: StringName)`, `gate_released(gate_index: int, aircraft_id: StringName)`, `runway_reserved(aircraft_id: StringName)`, `runway_released(aircraft_id: StringName)`, `reservation_rejected(kind: ResourceKind, index: int, aircraft_id: StringName, reason: Result)`.
   - Rules it enforces: one holder per gate and for the runway; one gate per aircraft; only the owner can release; a rejected call changes no state and emits `reservation_rejected`.
   - It has **no unlocked/locked gate concept**. Gate unlocking belongs to the progression layer (M3).
16. `tests/test_reservation_manager.gd` has 14 named cases (initial state, reserve a gate, no double booking, one gate per aircraft, auto assignment, release ownership, runway single holder, gates and runway independent, invalid arguments, rejection signal, `release_all`, `clear_all`, failed calls do not mutate, randomized invariants). It prints `PASS` or `FAIL` counts.
17. I did not run the arena tests or the manager in Godot during this docs task. The files were read, not executed.

---

## 2. Weaknesses in the current M1 design (facts and risks)

These are the gaps that prevent M2 directly. They are not bugs in M1 — M1 was built for one aircraft and one cycle limit.

1. **Single global path set.** All four paths end at or start from the one stand at (18, 0.7, 12). A second gate needs its own taxi paths.
2. **One `Aircraft` at a time.** `FlightController` keeps one `_aircraft` field and one `Timer`. Two aircraft need two separate moving objects and two separate timers.
3. **No flight identity.** `Aircraft` and `FlightController` have no flight ID. The manager keys everything by `StringName` aircraft IDs, so the flight layer must create and use those IDs.
4. **No gap between aircraft.** If two aircraft used the same `Landing` path at once, they would overlap visually and on the shared runway. Nothing prevents that today.
5. **The departure path reuses the runway.** `TaxiOut` backtracks along the runway from z = 12 to z = -30. So the runway must stay held during `TaxiOut`, not only during `Takeoff`.
6. **State names differ from `ARCHITECTURE.md`.** We must decide one set of names before adding reservations. Mixing two sets will confuse all agents.
7. **Controller mixes simulation and presentation.** `FlightController` is a 3D node that owns state and also drives visual movement. `ARCHITECTURE.md` asks to keep rules separate from visual nodes.
8. **Hard-coded values are scattered.** `CYCLES_TO_RUN`, `PARKING_SECONDS`, `AIRCRAFT_SPEED` are constants in the controller. `ARCHITECTURE.md` asks for values in data files. Acceptable for M1; M2 should start using data.
9. **M1 demo auto-runs and stops after 5 cycles.** That is correct for M1. M2 must not break it, and must not blindly inherit the 5-cycle limit.
10. **One shared scene file.** Many agents editing `scenes/Airport.tscn` at once causes merge conflicts (`ARCHITECTURE.md` rule 6).

---

## 3. M2 design — Airport Management

Goal of M2 (from `ARCHITECTURE.md` first loop, first half): handle **multiple aircraft**, **2 gates**, and **1 shared runway**, with clear flight identity, requests, and resource reservation. No money, UI, saving, gate unlocking, or passengers in M2. Those come in M3–M4.

### 3.1 Plain-language model

Think of the airport as three small offices:

- **Reservation manager** — `ReservationManager` on the arena branch. It decides who may use a gate and the runway. It is the only owner of "who owns what". It does not move anything on screen. It exists as real code but is not merged into `m1-movement` yet.
- **Flight manager (controller)** — keeps the list of flights and their state. It moves each flight forward through its stages. New for M2, separate from the M1 demo controller.
- **Aircraft (visual node)** — only draws and moves. It reports "I reached the end of the path". It does not decide anything.

These three talk through **signals** and **method calls** with plain data. A signal is a Godot message ("something happened"). A method call is a direct ask ("reserve gate 0 for flight `FL001`").

### 3.2 Data: flight and gate

Use simple dictionaries or plain classes first. Do not make a resource file for every field yet.

Flight:
- `flight_id: StringName` — unique key, for example `&"FL001"`, matching the manager. Convert to `String` only for display.
- `state: String` — see 3.4.
- `assigned_gate_id: int` — the manager's gate index (`0` or `1`), or empty/`-1` when unassigned.
- `aircraft_type: String` — placeholder for M4; can be `"small"` in M2.

Gate (data kept by the flight/presentation side, not by the manager):
- `gate_id: int` — the manager gate index. `0` = gate 1, `1` = gate 2.
- `position: Vector3` — fixed: gate 1 is at (18, 0.7, 12), gate 2 is at (-18, 0.7, 12).
- `turnaround_seconds: float` — placeholder, can be 5.0 like M1.
- Unlocking flags are **not** in M2. The manager has no locked-gate state. Gate unlock comes in M3.

### 3.3 Multiple aircraft

- Add a way to spawn more than one `Aircraft` scene. A simple `spawn(count: int)` on the presentation side is enough; no pooling yet.
- Each `Aircraft` is bound to one `flight_id: StringName` and one path at a time. The binding is done by the flight manager, not by the aircraft.
- A flight manager holds `flight_id -> Aircraft` and `flight_id -> Timer`. No global "current aircraft".
- Fixed speed 10.0 units/s stays as the reference speed for M2 so tests are predictable.

### 3.4 States (proposed — must be approved)

Adopt the `ARCHITECTURE.md` names for the shared simulation layer, and keep the visual path steps internal to the flight manager:

```text
REQUESTED
  -> GATE_ASSIGNED      (gate reserved; waits here for a runway slot)
  -> LANDING            (visual path: Landing; runway held)
  -> TAXIING            (visual paths: RunwayExit, then TaxiIn to the gate;
                         runway released when RunwayExit ends)
  -> AT_GATE            (reached stand)
  -> TURNAROUND         (timer runs; runway is free)
  -> READY_TO_DEPART    (waits here for a runway slot, then reserves it)
  -> DEPARTED           (visual paths: TaxiOut, then Takeoff;
                         gate released when TaxiOut ends, i.e. when the
                         departing plane is on the runway;
                         runway released when Takeoff ends)
```

Mapping note (fact about M1): M1's `TAXI_OUT` and `TAKEOFF` become part of `DEPARTED` on the simulation side, but the aircraft still moves through both visual paths before `DEPARTED` is final. The reservation manager only cares that the gate and runway are free at the right steps above.

Need owner decision: if using `ARCHITECTURE.md` names causes too much rename work in M1, we can instead accept M1 names for the presentation and use `ARCHITECTURE.md` names only in the simulation layer. Pick one before coding.

### 3.5 Two gates and paths

- Gate 1 = current stand at (18, 0.7, 12). Gate 2 = second stand at (-18, 0.7, 12), mirrored across the runway. Gate index 0 maps to gate 1; gate index 1 maps to gate 2.
- Each gate needs its own departure and arrival taxi paths. `Landing` and `Takeoff` stay shared because the runway is shared.
- Store paths per gate in a simple export or dictionary: `gate_id -> {gate_paths}`. Do not hard-code node lookups by name inside the flight manager.
- **Runway clear point.** After landing, the aircraft is still on the runway until it has moved off the strip (x beyond about 6, plus wing clearance). Proposal: split the arrival taxi into `RunwayExit` (from the end of `Landing` to a clear point off the runway, for example x = 8 or x = -8) and `TaxiIn` (from the clear point to the gate). The flight manager releases the runway when `RunwayExit` ends. This also makes the release point easy to test.
- Departure sequence per gate: stand → that gate's `TaxiOut` → runway start (0, 0.7, -30) → shared `Takeoff`.

### 3.6 Shared runway and reserve/release

The runway is the bottleneck. It is held for the whole time an aircraft is on or using the strip, because both landing and departure paths cross it.

**Runway rules (decided):**
1. **Arrival:** hold the runway from the start of `Landing` until the aircraft is clear of the runway on `TaxiIn` (end of `RunwayExit`). The aircraft waits in `GATE_ASSIGNED` until it holds the runway.
2. **Departure:** hold the runway from the start of `TaxiOut` until the end of `Takeoff`. `TaxiOut` backtracks on the runway, so the hold starts before the plane leaves the gate.
3. Reserve the runway **before** the aircraft leaves the gate. It waits in `READY_TO_DEPART` until `reserve_runway` returns `OK`.
4. Only **one** aircraft may hold the runway at a time. This covers landing and takeoff together (one shared slot).
5. The runway is **not** held during `AT_GATE` and `TURNAROUND`. Another aircraft may land or depart while a plane is parked.
6. Release the runway exactly once when the aircraft clears the strip (arrival) or finishes `Takeoff` (departure).

**Gate rules (decided):**
1. A gate can hold only one flight.
2. Reserve the gate before the flight starts its arrival (from `REQUESTED` / `GATE_ASSIGNED`).
3. A flight cannot hold more than one gate.
4. **Release the gate once the departing plane is on the runway** (at the end of `TaxiOut`, before `Takeoff` starts). The gate is then free for a new flight while the departing plane is still taking off.
5. Release always happens, exactly once, even on error or cancel. Prefer the manager's ownership check: a non-owner release is rejected and changes nothing.
6. A failed reserve must not change state. The flight stays in its wait state and can retry.

**Real API to use (`ReservationManager`, from the arena branch):**

```gdscript
var manager := ReservationManager.new(2)   # 2 gates, 1 runway

var code: int = manager.reserve_gate(flight_id)          # AUTO_GATE = lowest free gate
if code == ReservationManager.Result.OK:
    var gate_index: int = manager.gate_of(flight_id)     # 0 or 1

code = manager.reserve_runway(flight_id)                 # Result.OK or RUNWAY_OCCUPIED, etc.
manager.release_gate(flight_id)                          # or with explicit gate_index
manager.release_runway(flight_id)
manager.release_all(flight_id)                           # bulk helper if needed

manager.gate_owner(gate_index)        # StringName of holder, or NO_AIRCRAFT
manager.is_gate_free(gate_index)      # bool
manager.runway_owner()                # StringName, or NO_AIRCRAFT
manager.is_runway_free()              # bool
```

Important: results are `int` codes, not `bool`. The flight manager must compare with `ReservationManager.Result.OK` and can log failures with `ReservationManager.result_to_string(code)`.

### 3.7 Flight requests and the departure sequence

- In M2 a request is simply a flight entering `REQUESTED`. The flight manager creates it.
- **Arrival:** the flight manager calls `reserve_gate(flight_id)` (auto pick). On `OK`, set `GATE_ASSIGNED`. It then tries `reserve_runway(flight_id)`. On `OK`, start `Landing`. If `RUNWAY_OCCUPIED`, stay in `GATE_ASSIGNED` and retry when `runway_released` fires.
- **Arrival clear:** at the end of `RunwayExit`, call `release_runway(flight_id)` and continue `TaxiIn`.
- **At gate:** on reaching the stand, set `AT_GATE`, then `TURNAROUND` and start the flight's timer. On timer timeout, set `READY_TO_DEPART`.
- **Departure:** before starting `TaxiOut`, call `reserve_runway(flight_id)`. On `OK`, start `TaxiOut` and set `DEPARTED` (in-flight). On `RUNWAY_OCCUPIED`, stay in `READY_TO_DEPART` and retry on `runway_released`.
- **On the runway:** at the end of `TaxiOut`, call `release_gate(flight_id)` (the plane is now on the runway) and start `Takeoff`.
- **Takeoff done:** at the end of `Takeoff`, call `release_runway(flight_id)`. The flight is now fully complete; hide or remove the aircraft after the remaining step.
- No UI button in M2. A simple `spawn_flight()` test call is enough. The UI comes in M3.

### 3.8 How systems communicate

- **Reservation manager → flight manager (real signals):**
  - `gate_reserved(gate_index: int, aircraft_id: StringName)`
  - `gate_released(gate_index: int, aircraft_id: StringName)`
  - `runway_reserved(aircraft_id: StringName)`
  - `runway_released(aircraft_id: StringName)`
  - `reservation_rejected(kind: ResourceKind, index: int, aircraft_id: StringName, reason: Result)`
- **Flight manager → reservation manager:** direct method calls from 3.6.
- **Flight manager → Aircraft:** `follow_path(path, speed)` call, and `path_finished` signal back.
- **Flight manager → presentation:** it may update a small label or gate marker in M3. In M2, keep it headless-testable.
- Keep message payloads as plain `int`, `StringName`, and `String`. No scene nodes in payloads. This matches `ARCHITECTURE.md`.

---

## 4. Integration plan for the reservation manager (`origin/arena/e6694a68-airport-empire`)

Facts:
- The branch exists on the remote at commit `c7e9108`. It adds `scripts/simulation/reservation_manager.gd` and `tests/test_reservation_manager.gd` only.
- The manager's interface is in 3.6 and 3.8. It matches what M2 needs, except it has no gate unlock (M3).
- Neither the manager nor its tests are merged into `m1-movement` yet. I did not run them in this docs task.
- The remote branch name is `arena/e6694a68-airport-empire`, not `arena3/reservation-manager`.

Integration steps (when we are allowed to implement M2):

1. **Review before merge.** Read the branch as code review only. Check: pure simulation (no 3D nodes — true from the file), typed GDScript, the rules in 3.6, and tests. It is already standalone (`RefCounted`).
2. **Verify it runs.** Run `tests/test_reservation_manager.gd` headless on Godot 4.8. Record the pass/fail output. Do not merge if tests fail.
3. **Merge or cherry-pick only those two files** onto the M2 branch. Do not edit them while merging. If the manager needs changes (for example a locked-gate check in M3), propose them separately to its owner.
4. **Connect the flight manager.** Use the real API from 3.6. No wrapper is needed if the flight layer uses `StringName` IDs and integer gate indices. If the flight layer wants string gate IDs, keep the conversion in one small table.
5. **Isolated test first.** Run the manager's tests, then the flight-manager tests from section 5, then connect movement.
6. **Keep M1 demo separate.** M1's `FlightController` and `scenes/Airport.tscn` nodes stay unchanged. M2 uses a new controller node; if anything fails, M1 still runs.
7. **One integrator.** Only Freebuff (main developer) edits `scenes/Airport.tscn` for the integration. The arena agent must not edit that scene. This follows `ARCHITECTURE.md` rule 6.
8. **Reject unsafe code.** If the branch has bugs or writes visuals, report and ask for fixes. Do not silently rewrite their work (`ARCHITECTURE.md` rules 4 and 5).

Assumption to confirm: the owner wants the two arena files merged into M2 as written. If the owner wants a different branch name or a new review first, do that.

---

## 5. Required tests for M2

Use headless Godot 4.8 runs, like M1 used. Do not claim tests were run unless they were. Tests cover simulation rules and the M1 safety path.

### 5.1 Reservation manager tests (manager exists; add any missing cases)

The arena branch already covers: one holder per gate and runway, one gate per aircraft, auto assignment, owner-only release, rejected calls do not change state, rejection signal, `release_all`, `clear_all`, randomized invariants. M2 should add or verify these timing-related checks inside the flight flow:

### 5.2 Runway hold and gate release tests (new for M2 — required)

1. **Arrival hold:** after `reserve_runway` succeeds, the runway is held through `Landing` and during `RunwayExit`; it becomes free exactly when `RunwayExit` ends.
2. **Departure hold:** the runway is held from the start of `TaxiOut` until the end of `Takeoff`; it is not free during `TaxiOut` (backtracking on the runway).
3. **Runway reserved before leaving the gate:** while another flight holds the runway, a flight in `READY_TO_DEPART` does not start `TaxiOut`. It stays at the gate. When the runway is released, it reserves the runway and then starts `TaxiOut`.
4. **Runway is free during turnaround:** while a flight is in `AT_GATE` or `TURNAROUND` and holds a gate, the runway is free and another flight can land or take off.
5. **Gate released once the departing plane is on the runway:** at the end of `TaxiOut` (start of `Takeoff`), `gate_owner(gate_index)` is `NO_AIRCRAFT` and the gate can be reserved by a new flight. The gate is still held during `TaxiOut` and during `TURNAROUND`.
6. **Gate released exactly once:** after `DEPARTED`, the gate is free and no second gate release happens.
7. **Runway released exactly once:** after `Takeoff` ends, `is_runway_free()` is true, and a second release call returns `RUNWAY_NOT_RESERVED` without changing state.

### 5.3 Multi-flight flow tests (headless scene)

8. Two flights run at the same time: each gets its own gate, each aircraft reaches the right stand, and no two aircraft are ever on the runway at the same time.
9. A flight that waits for the runway (arrival or departure) does not move until the slot is free.
10. Timer timing matches the configured `turnaround_seconds` (like M1's ≈5.02 s check).
11. No flight stays stuck: after all paths end, every flight is `DEPARTED` and both gates are free and the runway is free.
12. A failed reserve (for example `NO_FREE_GATE`) leaves the flight in its current wait state, and it can retry later.

### 5.4 M1 regression tests

13. M1 demo still prints `M1 complete` once after 5 cycles with unchanged timing (same headless check as M1).
14. `scenes/Airport.tscn` still opens and runs; `Camera3D`, `Ground`, `DirectionalLight3D`, `Runway`, `WorldEnvironment`, and `Markings` are unchanged.

Manual checks (not automated): open in Godot 4.8 editor, then run on Android when possible. Watch both gates and the runway.

---

## 6. How M1 stays working

1. **Do not change M1 files for M2 work unless required.** `scripts/aircraft.gd`, `scripts/flight_controller.gd`, `scenes/Aircraft.tscn` stay as they are. If an `Aircraft` needs a `flight_id` field, add it as an optional property that defaults to empty, so M1 behaves the same.
2. **Do not change M1's paths or nodes.** `Landing`, `TaxiIn`, `TaxiOut`, `Takeoff`, `Aircraft`, and `FlightController` keep their names and positions in the scene. New M2 nodes and paths go under new names.
3. **Keep the M1 demo runnable.** The M1 `FlightController` is the demo. M2 gets a separate controller (for example a new simulation node) that is disabled or absent in M1 mode. A small switch decides which one runs.
4. **Never let M2 overwrite `M1 complete`.** If both run together, they will fight over the same one `Aircraft` node. Use different scenes or a mode switch, not both at once.
5. **Do not merge the arena manager into M1 files.** It is its own file in `scripts/simulation/`. M1 does not import or use it.
6. **Regression check before merge (test 13 above).** Run the M1 headless check on the branch that contains M2 changes. If it fails, M2 is not ready.
7. **Single writer for `Airport.tscn`.** Only one agent edits it per task. M2 adds new nodes and paths before anyone touches existing ones.

---

## 7. M2–M5 roadmap

Assumption: each milestone keeps the previous one working and adds one layer. Milestones map to `ARCHITECTURE.md` first-loop steps.

| Milestone | Theme | What it adds | Done when |
|---|---|---|---|
| **M2** | Airport management | Multiple aircraft, 2 gates at (18,0.7,12) and (-18,0.7,12), 1 shared runway, flight IDs (`StringName`), flight requests, reserve/release with the real `ReservationManager`, states, runway hold rules and gate release on departure | Two flights can be handled at once; rules in 3.6 and tests in 5.2–5.3 pass; M1 demo still works |
| **M3** | Economy, progression & saving | Money, reward on completed flight (paid once), second gate unlock cost (paid once, with locked-gate check in the progression layer), simple HUD with touch buttons, assign flight to free gate, **save/load** of essential progress with a version | The full first-loop steps 1–9 work by hand on screen; save and load restore progress; a bad save starts a new game safely |
| **M4** | Scheduling & passengers | Timed flight request schedule, turn-around/queue changes, aggregate passenger counts (no per-person nodes), data files for gates/aircraft/flights, balance values in `data/` | Flights arrive on a schedule; passengers as totals only; values are editable in data files |
| **M5** | Expansion | Only after approval: more gates, aircraft types, multiple airports, or contracts. Each needs its own proposal | Owner approves a separate scope; existing loop still works |

Rules for the roadmap:
- **Gate unlock and save/load both belong in M3.** The reservation manager has no lock concept, so the lock check lives in the progression layer and is checked before asking the manager for a gate. Saving stores money, unlocked gates, and progress counters.
- **M3 comes after M2.** Money and saving need a completed flight and gate ownership to be reliable with two gates.
- **Do not skip saving.** M3 is where `ARCHITECTURE.md` step 9 is required.
- **Expansion stays out until approved.** Multiple airports, contracts, detailed passengers, and online features are out of scope for the first playable loop.
- **Each milestone gets its own branch and its own review.** No milestone merges into `main` without owner approval.

---

## 8. Open questions for the owner/architect

1. Which state-name set should we use — `ARCHITECTURE.md` names or M1 names? One set only. (Recommend: `ARCHITECTURE.md` names in the simulation layer.)
2. Should M2 run as a new scene/controller, or as a mode inside `Airport.tscn`? (Recommend: new controller node, M1 demo unchanged.)
3. Do we approve splitting arrival taxi into `RunwayExit` (runway to clear point, x = 8 / -8) and `TaxiIn` (clear point to gate)? (Recommend: yes; it gives a clean runway release point.)
4. Do we merge `origin/arena/e6694a68-airport-empire` as written after tests run? (Recommend: review, run tests, then merge only the two files.)

Decided (not open): gate 2 is at (-18, 0.7, 12); one shared runway slot covers the full `TaxiOut`–`Takeoff` hold and the `Landing`–`RunwayExit` hold; gate unlock and save/load are in M3.

---

*This document is the only change in branch `docs/m2-architecture`. No M2 code was written.*

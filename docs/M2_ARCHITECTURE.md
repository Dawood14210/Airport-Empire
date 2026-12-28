# M2 Architecture — Airport Management (planning document)

Status: **planning only**. No M2 code exists yet. Nothing in this file is a promise to build; it is a design to review and approve first.

Base: branch `m1-movement`, commit `c53a6e4`.
Related rules: `ARCHITECTURE.md`.

How to read this file:
- **Fact** = I checked it in the repository or on the remote.
- **Assumption** = an idea or a guess. It must be confirmed before we rely on it.

---

## 1. Verified repository findings (facts)

I checked these on `m1-movement` at `c53a6e4`.

1. Tracked files are small: `project.godot`, `ARCHITECTURE.md`, `README.md`, `scenes/Airport.tscn`, `scenes/Aircraft.tscn`, `scripts/aircraft.gd`, `scripts/flight_controller.gd`, plus `.uid`, `.gitignore`, `.gitattributes`, `.editorconfig`, and icon files.
2. `project.godot` sets Godot features `4.8` and `GL Compatibility`. The main scene is `uid://dutyosumpaj6u` (`scenes/Airport.tscn`).
3. Remote branches on `origin` are only `main` and `m1-movement`. **There is no `arena3/reservation-manager` branch on the remote.**
4. There is no `tests/` folder, no `docs/` folder (until this file), no `scripts/simulation/` folder, and no files in `data/` or `assets/` (the folders exist on disk but are empty and untracked).
5. `scripts/aircraft.gd` (`class_name Aircraft`):
   - Has one `signal path_finished`.
   - Moves one node along one `Path3D` with a fixed speed.
   - Reports only "I reached the end of the path".
   - Has no flight ID and no knowledge of gates.
6. `scripts/flight_controller.gd` (`class_name FlightController`):
   - Owns a state machine: `IDLE, LANDING, TAXI_IN, PARKING, TAXI_OUT, TAKEOFF, COMPLETE`.
   - Constant `CYCLES_TO_RUN = 5`, `PARKING_SECONDS = 5.0`, `AIRCRAFT_SPEED = 10.0`.
   - Uses one `Aircraft`, one `Timer` (5 s, one-shot), and four exported path links (`landing_path`, `taxi_in_path`, `taxi_out_path`, `takeoff_path`).
   - Starts the cycle in `_ready()` and prints `M1 complete` after 5 cycles. It never stops the node in other ways.
7. `scenes/Airport.tscn` has one gate stand at (18, 0.7, 12) with one `StandMarker`, one `Taxiway` box, one `Aircraft` instance, and four paths that all serve that single stand:
   - `Landing`: (0,8,-45) → (0,0.7,-30) → (0,0.7,12)
   - `TaxiIn`: (0,0.7,12) → (18,0.7,12)
   - `TaxiOut`: (18,0.7,12) → (0,0.7,12) → (0,0.7,-30)
   - `Takeoff`: (0,0.7,-30) → (0,0.7,20) → (0,10,50)
   - All paths sit at y = 0.7 on the ground. The aircraft starts at (0,8,-45).
8. The M1 state names in code do not match the state names suggested in `ARCHITECTURE.md` (`REQUESTED, GATE_ASSIGNED, LANDING, TAXIING, AT_GATE, TURNAROUND, READY_TO_DEPART, DEPARTED`). M1 has no `REQUESTED`, no `GATE_ASSIGNED`, no `READY_TO_DEPART`, and no `DEPARTED`.
9. M1 has no money, no gates model, no flight ID, no save, and no UI. `README.md` still says the status is "Planning" and does not pin the Godot version (only `project.godot` does).
10. M1 was run headless on Godot 4.8 during its own task: 5 cycles, parking about 5.02 s per cycle, `M1 complete` printed once. It was not yet run on Android or watched on screen.

---

## 2. Weaknesses in the current M1 design (facts and risks)

These are the gaps that prevent M2 directly. They are not bugs in M1 — M1 was built for one aircraft and one cycle limit.

1. **Single global path set.** All four paths end at or start from the one stand at (18, 0.7, 12). A second gate needs its own paths, or a path that is split at the gate.
2. **One `Aircraft` at a time.** `FlightController` keeps one `_aircraft` field and one `Timer`. Two aircraft need two separate moving objects and two separate timers.
3. **No flight identity.** `Aircraft` and `FlightController` have no `flight_id`. A reservation manager will need a key to identify a flight.
4. **No gap between aircraft.** If two aircraft used the same `Landing` path at once, they would overlap visually and on the shared runway. Nothing prevents that today.
5. **State names differ from `ARCHITECTURE.md`.** We must decide one set of names before adding reservations. Mixing two sets will confuse all agents.
6. **Controller mixes simulation and presentation.** `FlightController` is a 3D node that owns state and also drives visual movement. `ARCHITECTURE.md` asks to keep rules separate from visual nodes.
7. **Hard-coded values are scattered.** `CYCLES_TO_RUN`, `PARKING_SECONDS`, `AIRCRAFT_SPEED` are constants in the controller. `ARCHITECTURE.md` asks for values in data files. This is acceptable for M1, but M2 should start using data.
8. **M1 demo auto-runs and stops after 5 cycles.** That is correct for M1. M2 must not break it, and must not blindly inherit the 5-cycle limit.
9. **Toml-like scene writing risk.** `scenes/Airport.tscn` is one shared file. Many agents editing it at once causes merge conflicts (`ARCHITECTURE.md` rule 6).

---

## 3. M2 design — Airport Management

Goal of M2 (from `ARCHITECTURE.md` first loop, first half): handle **multiple aircraft**, **2 gates**, and **1 shared runway**, with clear flight identity, requests, and resource reservation. No money, UI, saving, or passengers in this milestone. Those come in M3–M4.

### 3.1 Plain-language model

Think of the airport as three small offices:

- **Reservation manager** — decides who may use a gate and the runway. It is the only owner of "who owns what". It does not move anything on screen.
- **Flight manager (controller)** — keeps the list of flights and their state. It moves each flight forward through its stages.
- **Aircraft (visual node)** — only draws and moves. It reports "I reached the end of the path". It does not decide anything.

These three talk through **signals** and **method calls** with plain data. A signal is a Godot message ("something happened"). A method call is a direct ask ("reserve gate 2 for flight F1").

### 3.2 Data: flight and gate

Use simple dictionaries or plain classes first. Do not make a resource file for every field yet.

Flight:
- `flight_id: String` — unique key, for example `"F001"`.
- `state: String` — see 3.4.
- `assigned_gate_id: String` — empty when unassigned.
- `aircraft_type: String` — placeholder for M4; can be `"small"` in M2.

Gate:
- `gate_id: String` — `"G1"`, `"G2"`.
- `is_unlocked: bool` — both are unlocked in M2 (no economy yet).
- `occupied_by_flight_id: String` — empty when free.
- `turnaround_seconds: float` — placeholder, can be 5.0 like M1.

### 3.3 Multiple aircraft

- Add a way to spawn more than one `Aircraft` scene. A simple `spawn(count: int)` on the presentation side is enough; no pooling yet.
- Each `Aircraft` is bound to one `flight_id` and one path at a time. The binding is done by the flight manager, not by the aircraft.
- A flight manager holds `flight_id -> Aircraft` and `flight_id -> Timer`. No global "current aircraft".
- Fixed speed 10.0 units/s stays as the reference speed for M2 so tests are predictable.

### 3.4 States (proposed — must be approved)

Adopt the `ARCHITECTURE.md` names for the shared simulation layer, and keep the presentation stages as internal path steps:

```text
REQUESTED
  -> GATE_ASSIGNED      (reservation manager gave a gate and a runway slot)
  -> LANDING            (visual path: Landing)
  -> TAXIING            (visual path: TaxiIn)
  -> AT_GATE            (reached stand)
  -> TURNAROUND         (timer runs)
  -> READY_TO_DEPART
  -> DEPARTED           (visual paths: TaxiOut, then Takeoff; then gate + runway released)
```

Mapping note (fact about M1): M1's `TAXI_OUT` and `TAKEOFF` become part of `DEPARTED` on the simulation side, but the aircraft still moves through both visual paths before `DEPARTED` is final. A short "in departure" sub-step is fine inside the flight manager; the reservation manager only cares that the gate and runway are free after the last step.

Need owner decision: if using `ARCHITECTURE.md` names causes too much rename work in M1, we can instead accept M1 names for the presentation and use `ARCHITECTURE.md` names only in the simulation layer. Pick one before coding.

### 3.5 Two gates and paths

- Gate 1 = current stand at (18, 0.7, 12). Gate 2 = a second stand, for example at (-18, 0.7, 12), mirrored across the runway. Position is a proposal, not a fact — approve before building.
- Each gate needs its own `TaxiIn` and `TaxiOut` path data. `Landing` and `Takeoff` stay shared because the runway is shared.
- Store paths per gate in a simple export or dictionary: `gate_id -> {taxi_in_path, taxi_out_path}`. Do not hard-code node lookups by name inside the flight manager.
- After the runway, `Landing` ends at the runway exit point. From there, the aircraft takes that gate's `TaxiIn`. On departure: gate `TaxiOut` → runway start → shared `Takeoff`.

### 3.6 Shared runway and reserve/release

The runway is the bottleneck. Rules to enforce (facts from `ARCHITECTURE.md` rules, extended for one runway):

1. Only **one** aircraft may be in `LANDING` on the runway at a time.
2. Only **one** aircraft may take off on the shared `Takeoff` path at a time.
3. A gate can hold only one flight.
4. Reserve **before** motion starts. Release **always**, even on cancel or error.
5. A locked gate (M3+) cannot be reserved.
6. A failed reserve must not change state. The flight stays `REQUESTED` and can retry.

Recommended API of the reservation manager (this is a proposal, not existing code):

```
reserve_gate(flight_id: String) -> Dictionary   # {ok: bool, gate_id: String, reason: String}
reserve_runway(flight_id: String) -> Dictionary # {ok: bool, reason: String}
release_gate(flight_id: String) -> void
release_runway(flight_id: String) -> void
is_gate_free(gate_id: String) -> bool
is_runway_free() -> bool
```

Assumption: a single runway slot covers both landing and takeoff. In a later milestone we can split the runway into "landing slot" and "takeoff slot" if traffic needs it. Not now.

### 3.7 Flight requests

- In M2 a request is simply a flight entering `REQUESTED`. The flight manager creates it.
- The flight manager asks the reservation manager for a gate. If `ok`, it sets `GATE_ASSIGNED` and then reserves a runway slot. If the runway is busy, the flight waits in `GATE_ASSIGNED` (or a small `WAIT_FOR_RUNWAY` flag) and retries on `runway_released`.
- No UI button in M2. A simple `spawn_flight()` test call is enough. The UI comes in M3.

### 3.8 How systems communicate

- **Reservation manager → flight manager:** signals `gate_reserved(flight_id, gate_id)`, `gate_released(flight_id, gate_id)`, `runway_reserved(flight_id)`, `runway_released(flight_id)`, and maybe `reservation_failed(flight_id, reason)`.
- **Flight manager → reservation manager:** direct method calls from 3.6.
- **Flight manager → Aircraft:** `follow_path(path, speed)` call, and `path_finished` signal back.
- **Flight manager → presentation:** it may update a small label or gate marker in M3. In M2, keep it headless-testable.
- Keep all message payloads as plain `String` keys. No scene nodes in payloads. This matches `ARCHITECTURE.md`.

---

## 4. Integration plan for a separate reservation manager on `arena3/reservation-manager`

Facts first:
- Remote branches today are only `main` and `m1-movement`. **The `arena3/reservation-manager` branch does not exist on remote yet.**
- No files from Arena Agent 3 exist in this repo.
- Therefore we know nothing yet about their API, file names, or correctness. We must not assume it works.

Integration steps (when that branch appears):

1. **Review before merge.** Read `arena3/reservation-manager` as code review only. Check: pure simulation (no 3D nodes), one writer for each file, the five rules in 3.6, typed GDScript where practical, and tests if present.
2. **Compare API with 3.6.** If their method names differ, either we adapt the flight manager with a thin wrapper or agree on a rename. Do not rename both sides at once.
3. **Keep it separate.** The reservation manager should not be merged into `FlightController`. It lives in `scripts/simulation/` as its own file, used by the flight manager.
4. **Isolated test first.** Run their tests (or our small headless test from section 5) against the branch alone, before connecting movement.
5. **Connect behind a switch.** Add a small flag or adapter so M1's `FlightController` still runs unchanged when the new path is off. If anything fails, M1 demo remains intact.
6. **One integrator.** Only Freebuff (main developer) edits `scenes/Airport.tscn` for the integration. Arena Agent 3 must not edit that scene. This follows `ARCHITECTURE.md` rule 6.
7. **Reject unsafe code.** If their branch has bugs or writes visuals, report and ask for fixes. Do not silently rewrite their work (rule 5 and the reviewer role in `ARCHITECTURE.md`).

Assumption to confirm: Arena Agent 3 will work in `scripts/simulation/reservation_manager.gd` (or agreed name), use plain data, and add tests under `tests/`. Confirm with the team before they finish.

---

## 5. Required tests for M2

Use headless Godot 4.8 runs, like M1 used. Do not claim tests were run unless they were. Tests should cover simulation rules and the M1 safety path.

Reservation manager tests (pure logic, no scene):
1. Reserve an empty gate → success and gate is marked occupied.
2. Reserve the same gate for a second flight → fails and gate still belongs to the first flight.
3. Release a gate → it becomes free and can be reserved again.
4. Reserve a locked gate → fails (needed when M3 adds locks).
5. Reserve runway when free → success; second flight → fails.
6. Release runway → second flight succeeds.
7. Double release does nothing bad (idempotent).
8. Release for an unknown `flight_id` does not crash and does not free someone else's gate.
9. Two flights cannot get the same gate, and one flight cannot get two gates.

Flight flow tests (headless scene):
10. Two flights run at the same time: each gets its own gate, each aircraft reaches the right stand, and no two aircraft are on the runway at the same time.
11. Gate is released exactly once after `DEPARTED`.
12. Runway is released exactly once after takeoff.
13. A flight that waits for the runway does not move until the slot is free.
14. Timer timing matches the configured `turnaround_seconds` (like M1's ≈5.02 s check).
15. No flight stays stuck: after all paths end, every flight is `DEPARTED` and both gates are free.

Regression tests for M1:
16. M1 demo still prints `M1 complete` once after 5 cycles with unchanged timing (same headless check as M1).
17. `scenes/Airport.tscn` still opens and runs; `Camera3D`, `Ground`, `DirectionalLight3D`, `Runway`, `WorldEnvironment`, and `Markings` are unchanged.

Manual checks (not automated): open in Godot 4.8 editor, then run on Android when possible. Watch both gates and the runway.

---

## 6. How M1 stays working

1. **Do not change M1 files for M2 work unless required.** `scripts/aircraft.gd`, `scripts/flight_controller.gd`, `scenes/Aircraft.tscn` stay as they are. If an `Aircraft` needs a `flight_id` field, add it as an optional property that defaults to empty, so M1 behaves the same.
2. **Do not change M1's paths or nodes.** `Landing`, `TaxiIn`, `TaxiOut`, `Takeoff`, `Aircraft`, and `FlightController` keep their names and positions in the scene. New M2 nodes go under new names.
3. **Keep the M1 demo runnable.** The M1 `FlightController` is the demo. M2 gets a separate controller (for example `scripts/simulation/airport_controller.gd` or a new scene node) that is disabled or absent in M1 mode. A small switch decides which one runs.
4. **Never let M2 overwrite `M1 complete`.** If both run together, they will fight over the same one `Aircraft` node. Use different scenes or a mode switch, not both at once.
5. **Regression check before merge (test 16 above).** Run the M1 headless check on the branch that contains M2 changes. If it fails, M2 is not ready.
6. **Single writer for `Airport.tscn`.** Only one agent edits it per task. M2 adds new nodes and paths before anyone touches existing ones.

---

## 7. M2–M5 roadmap

Assumption: each milestone keeps the previous one working and adds one layer. Milestones map to `ARCHITECTURE.md` first-loop steps.

| Milestone | Theme | What it adds | Done when |
|---|---|---|---|
| **M2** | Airport management | Multiple aircraft, 2 gates, 1 shared runway, flight IDs, flight requests, reserve/release, states, reservation manager integration | Two flights can be handled at once; rules in section 3.6 pass tests; M1 demo still works |
| **M3** | Economy & simple playable loop | Money, reward on completed flight (paid once), gate purchase/unlock cost (paid once), simple HUD with touch buttons, assign flight to free gate | The full first-loop steps 1–8 work by hand on screen |
| **M4** | Scheduling & passengers | Timed flight request schedule, turn-around/queue changes, aggregate passenger counts (no per-person nodes), data files for gates/aircraft/flights, balance values in `data/` | Flights arrive on a schedule; passengers as totals only; values are editable in data files |
| **M5** | Save/load & expansion | Versioned save file for money, unlocked gates, progress counters; safe handling of missing/bad saves; unlock second gate as progression; then decide on expansion (more gates, more aircraft types) | Save and load restore progress; bad save starts a new game safely; expansion approved separately |

Rules for the roadmap:
- **M3 comes after M2.** Money only makes sense once a completed flight can be detected with two gates.
- **Do not skip saving forever.** M5 is where it becomes required by `ARCHITECTURE.md` step 9.
- **Expansion stays out until approved.** Multiple airports, contracts, detailed passengers, online features are out of scope for the first playable loop.
- **Each milestone gets its own branch and its own review.** No milestone merges into `main` without owner approval.

---

## 8. Open questions for the owner/architect

1. Which state-name set should we use — `ARCHITECTURE.md` names or M1 names? One set only.
2. Where is gate 2 placed? Proposal: (-18, 0.7, 12), mirrored. Needs approval.
3. Should M2 run as a new scene/controller, or as a mode inside `Airport.tscn`? (Recommend: new controller node, M1 demo unchanged.)
4. What will `arena3/reservation-manager` look like, and who reviews it before merge? (Recommend: Freebuff reviews first, no edits to `Airport.tscn` by Agent 3.)
5. Should the runway be one shared slot for landing and takeoff in M2? (Recommend: yes.)

---

*This document is the only change in branch `docs/m2-architecture`. No M2 code was written.*

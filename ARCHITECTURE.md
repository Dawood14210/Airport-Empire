# Airport Empire — Architecture & Agent Rules

> This document is the shared source of truth for every human contributor and AI agent working on Airport Empire. Read it before proposing or changing project structure.

## 1. Product direction

Airport Empire is a mobile-first airport management simulator. The player begins with a small airport and gradually grows it by handling flights efficiently and investing earned money in airport capacity.

The long-term vision may include airline contracts, passenger systems, airport expansion, multiple airports, and deeper economic simulation. Those features are **not part of the first prototype**.

## 2. First playable milestone

The first milestone is complete only when this loop works reliably:

1. A flight request becomes available.
2. The player assigns it to an available gate.
3. The aircraft arrives and lands.
4. The aircraft taxis to its assigned gate.
5. A simple turnaround timer completes.
6. The aircraft departs and the gate becomes available.
7. The player receives money.
8. The player can spend money to unlock a second gate.
9. The game can save and reload the essential progress.

Use simple placeholder shapes if necessary. The loop must be playable and understandable before investing time in detailed art.

### Explicitly out of scope for this milestone

- Multiple airports or maps.
- Detailed individual passenger simulation.
- Complex airline leasing or contract systems.
- Large aircraft fleets and advanced aircraft specifications.
- Real-world air-traffic-control complexity.
- Online multiplayer, accounts, or cloud saves.
- Ads, in-app purchases, and monetisation.
- High-detail 3D art and cinematic effects.

Do not quietly add these features. Propose them separately for approval after the core loop is stable.

## 3. Technology baseline

- Engine: Godot 4.x.
- Language: GDScript.
- Initial renderer: Compatibility, with Android performance in mind.
- Initial target: Android; desktop builds may be used during development.
- Use one agreed Godot minor version for the whole team. Record the exact version in the project README and do not mix Godot 3 and Godot 4 APIs.

Before adding a plugin or external dependency, verify that it supports the pinned Godot version and Android export. Do not add monetisation SDKs during the prototype milestone.

## 4. Architectural principles

### Separate simulation from presentation

Gameplay rules must not depend on visual nodes. The simulation should be testable without requiring aircraft models, animations, or detailed airport scenery.

- **Simulation/model layer:** flight state, gate availability, turnaround, money, and progression.
- **Presentation layer:** airport scene, aircraft visuals, HUD, menus, and feedback.
- **Persistence layer:** saving and loading player progress.
- **Data layer:** definitions and balancing values for gates, aircraft, and flight requests.

Visual scripts may display model state and send player commands. They should not independently calculate or own core economy rules.

### Prefer small, understandable systems

Use clear names, short functions, typed GDScript where practical, and explicit signals for communication between independent systems. Avoid introducing design patterns or frameworks without a concrete need.

Do not create a large manager/autoload for every feature. Add an autoload only when a system genuinely needs a single shared lifetime or access point.

## 5. Suggested initial project structure

This is a starting layout, not a reason to create empty folders prematurely. Adjust it only when implementation needs justify the change.

```text
res://
  scenes/
    main/
    airport/
    aircraft/
    ui/
  scripts/
    simulation/
    economy/
    progression/
    save/
  data/
    aircraft/
    gates/
    flights/
  assets/
    models/
    materials/
    textures/
    audio/
  tests/
```

Keep each scene and its closely related script together when that makes ownership clearer. Avoid multiple agents editing the same `.tscn` file at the same time.

## 6. Core data concepts

Use simple data structures first. These are conceptual fields, not a mandate to implement every class immediately.

### Flight

- `flight_id`: unique identifier.
- `aircraft_type`: aircraft definition key.
- `assigned_gate_id`: gate identifier, or empty when unassigned.
- `state`: current flight/aircraft state.
- `arrival_reward` or `flight_reward`: configured reward.

### Gate

- `gate_id`: unique identifier.
- `is_unlocked`: whether the player owns access to it.
- `occupied_by_flight_id`: current flight, or empty.
- `turnaround_duration`: simple service duration.

### Player progress

- `money`: current spendable balance.
- `unlocked_gate_ids`: gates available to the player.
- `completed_flights`: progress statistic if needed.

Keep balancing values in data resources or another simple data-driven format rather than scattering unexplained constants through scripts.

## 7. State and rule ownership

Use a clearly defined state progression. The initial implementation may simplify physical movement, but it must prevent impossible state changes.

Suggested conceptual states:

```text
REQUESTED
  -> GATE_ASSIGNED
  -> LANDING
  -> TAXIING
  -> AT_GATE
  -> TURNAROUND
  -> READY_TO_DEPART
  -> DEPARTED
```

Rules:
- A locked or occupied gate cannot be assigned.
- A flight cannot be assigned to more than one gate.
- A gate cannot serve two flights simultaneously.
- A flight cannot depart before its turnaround is complete.
- A completed flight must award its reward once, not repeatedly.
- Invalid player actions must leave the simulation in a valid state.

For the first prototype, aircraft movement can be simplified to clear timed stages. Do not attempt a complex taxiway traffic simulation until the basic loop is fun and stable.

## 8. Economy and progression

- Keep rewards and gate costs configurable.
- Check that the player has enough money before purchases.
- Deduct a purchase cost exactly once.
- Never allow a failed purchase to create a negative balance.
- Award flight income exactly once when the defined completion condition is reached.
- Keep the initial economy small and easy to rebalance.

Do not invent final prices or reward values before the first balancing pass. Use clearly named temporary values and document that they are placeholders.

## 9. Saving and loading

Add persistence after the core loop works, then test it before expanding the game.

The save data should contain only essential player progress at first, such as:
- Save format version.
- Money.
- Unlocked gates.
- Any progress counters needed to restore the session.

Requirements:
- Handle a missing save file by starting a new game.
- Handle malformed or incompatible data safely.
- Include a save version so future updates can migrate data.
- Do not store temporary visual or animation state unless required to restore gameplay.
- Test both saving and loading after changes to the data format.

## 10. Mobile and performance rules

- Design UI for touch input and readable text on small screens.
- Test on an actual Android device early, not only in the editor.
- Prefer a small number of visible aircraft and decorative people.
- Do not simulate every passenger as an individual node. Use aggregate passenger counts or queues unless a later feature truly needs visible individuals.
- Avoid expensive effects and unnecessarily complex 3D scenes.
- Keep the Compatibility renderer as the initial baseline unless device testing demonstrates a reason to change it.

## 11. AI-agent collaboration protocol

Every agent must follow these rules:

1. Read this file and the current README before starting a task.
2. Work on one clearly defined task at a time.
3. State which files it intends to create or modify before making broad changes.
4. Do not change architecture, engine version, folder conventions, or data formats without proposing the change first.
5. Do not overwrite another agent's work.
6. Do not edit the same scene file concurrently with another agent.
7. Do not claim code was tested unless it was actually run in the target Godot version.
8. Report files changed, decisions made, tests performed, and known limitations.
9. Keep changes small enough to review.
10. Treat this document as project guidance, not as permission to make unrelated changes.

### Suggested workflow

- Lead architect: defines scope, interfaces, task breakdown, and reviews integration.
- Main developer: implements approved gameplay tasks and integrates changes.
- Visual contributor: creates UI and visual assets without changing simulation rules.
- Code reviewer: inspects diffs and reports bugs or risks; does not silently rewrite the implementation.
- Specialist: handles isolated research or prototypes only when assigned.
- Independent advisor: challenges scope and technical decisions.
- Project owner: runs the game, tests on target devices, and approves milestones.

Only one agent should be the primary writer for a given task. Other agents should review or work on separate files.

## 12. Definition of done

A task is not complete merely because code was generated. It is complete when:

- The project opens in the pinned Godot version.
- The changed feature runs without relevant errors.
- The expected behaviour has been tested.
- Existing gameplay still works.
- The changed files and any setup steps are documented.
- Any new asset or dependency has a recorded source and licence.
- The reviewer has checked the change.

## 13. Change control

If an agent believes this architecture should change, it must provide:

- The problem with the current approach.
- The proposed change.
- Files and systems affected.
- Compatibility or migration risks.
- Why the change is worth its cost.

Wait for project-owner approval before implementing structural changes.

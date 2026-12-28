# Airport Empire

A mobile-first airport management simulator built with **Godot 4** and **GDScript**.

## Project goal

Start with a small, reliable airport-management prototype. The first version should prove that managing arriving flights, gates, aircraft turnaround, departures, and airport income is enjoyable before expanding into a larger airport tycoon game.

## Current prototype loop

1. Receive a flight request.
2. Assign the flight to an available gate.
3. Handle the aircraft's arrival and landing.
4. Move the aircraft to its assigned gate.
5. Complete a simple turnaround.
6. Dispatch the aircraft for departure.
7. Receive income.
8. Use the money to unlock or build another gate.

## Technology

- Engine: Godot 4.x
- Language: GDScript
- Renderer: Compatibility (initial mobile target)
- Initial platform: Android
- Source control: Git / GitHub

The exact Godot minor version will be pinned in the project before implementation begins. All contributors and AI agents must use that same version and its matching documentation.

## Repository guide

- `ARCHITECTURE.md` — project rules, system boundaries, data flow, and implementation conventions.
- `.gitignore` — files and generated folders that should not be committed.

## Development rules

- Keep the first playable version deliberately small.
- Keep simulation rules separate from visual presentation.
- Use data-driven definitions for aircraft, gates, and flight requests where practical.
- Make one focused change at a time and test it in Godot before merging.
- Do not add plugins, assets, or dependencies without checking compatibility and licensing.
- Record the source and licence of every external asset.

## Current status

**Planning / repository setup.** The game project files and the first playable loop have not yet been implemented.

# Space physics

3D spaceship flight in a solar system, built around the physics: gravity,
orbits, atmosphere, landing, walking and weapons. Built one small step at a
time: see `docs/roadmap.md`.

## Working on it

Before a non-trivial change, propose a plan and wait for agreement. Explain
unfamiliar techniques briefly.

## Language

GDScript. Use C++ (GDExtension) only after measuring a real performance problem
that cannot be fixed in GDScript, and agree it first.

## Layout

- `godot/`: the Godot 4.6 project
  - `core/`: simulation rules, in plain classes (`RefCounted` or `Resource`)
  - `data/`: bodies, stations, objects, weapons
  - `tests/`: headless tests
  - everything else: scenes, rendering, input, UI
- `docs/`: roadmap, and one design file per system in `docs/systems/`

## Rules

- `core/` has no nodes, scenes, input or UI, and never loads a file from
  outside `core/` and `data/`. Godot value types such as `Quaternion` are fine.
- Scenes send commands to the core and read state back. Rules live in `core/`.
- Simulation positions are separate `float` values (double precision), not
  `Vector3` (single precision). Distances are in metres, time in seconds.
- Use static types in GDScript. Refer to scripts with `preload`, so that tests
  run on a fresh clone without opening the editor.
- New logic in `core/` comes with a test.
- Update the system's design file when its behaviour changes.
- Run the `reviewer` subagent before committing. Commit only when asked.

## Run the tests

See `README.md`.

# Orbit map

A flat view of where the ship is going. M shows or hides it while seated and not
docked; the ship is still flown underneath. N switches between the two views.
Both keys are read by their letter, unlike the flight keys.

## The predicted path

The path with the engine off, around the body the ship flies about
(`orbits.md`), or the sun outside every influence.

- With one body pulling, it is an ellipse or a hyperbola, found directly from
  position and velocity. Nothing is simulated ahead.
- Air and every other body's pull are ignored. It says so when the path dips
  into air, and around the sun, where planets nearby bend the real path.
- It stops at the ground or at the edge of the body's influence.
- Marked, with the time to reach them: highest and lowest points, impact, and
  leaving the influence.
- There is none while landed or docked, or when moving straight towards or away
  from the centre.
- Around a spinning body, it is the real path, spin ignored, as in the orbit
  readouts. Low down (below 40 km; 200 km on full-size Cradle) with assist on, the
  engines hold the ship to the turning ground, so the path is only what would happen without them.

## The two views

- **Around the body:** looks straight down on the path, so its shape is true.
  Shows the body, its air, and its moons if the view reaches them.
- **Whole system:** looks down on the planets' orbits. A body drawn too close to
  what it goes round is not named (in the full-size system, the inner planets). A path that is small on
  screen is not labelled.
- An orbit seen almost edge-on is left out.

## In code

`godot/core/orbit_path.gd` finds the path; `godot/orbit_map.gd` draws it.

## Later

Zooming and moving the view, planning burns ahead, and showing where another
planet will be on arrival.

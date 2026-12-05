# Landing and take-off

The ship can come down to a planet's surface, stand on its landing gear and
leave again. The surfaces are smooth spheres.

## Vertical thrusters (Left Shift up, Left Ctrl down)

They push along the ship's own up, and are ignored in cruise.

| | Assist on | Assist off |
|---|---|---|
| Effect | Target vertical speed, 20 m/s | Thrust, 15 m/s^2 |
| Released | Vertical drift is removed | Gravity acts |

With assist on, a descent on the thrusters slows near the ground: at most
`height x 0.25` m/s, never less than 3 m/s. Diving nose first is not slowed.

## Touching the ground

On a spinning body, speeds here are relative to the turning ground (`orbits.md`).

Height is measured from the bottom of the gear, 4 m below the ship's centre. A
contact is good if all three hold:

- at most 5 m/s downwards;
- at most 2 m/s sideways;
- tilted at most 15 degrees from level.

Otherwise it is a hard landing: the ship stops, and the screen says why. There
is no damage. This also means that the ground no longer lets a fast ship slide.

## Landed

The ship is landed when it rests on the ground, slow and level enough, without
up thrust.

- It stays put: throttle, steering, cruise and down thrust are ignored.
- It settles flat on its gear.
- Up thrust takes off.
- The player can stand up, walk inside and go outside (`surface.md`).

## Help with assist on

Below 100 m, the ship levels itself while the pilot is not pitching or rolling,
once it has stopped turning in those directions.
Releasing the controls therefore also cancels a nose-up or nose-down attitude
there.

## Cruise

Cruise still stops 1 km above a planet. Lower than that, it cannot descend. The last kilometre is flown normally.

## In Godot

- The rules are in `godot/core/ship.gd` (`landed_on`, `landing_fault`).
- `godot/ground.gd` draws the surface below 20 km of altitude (or 1% of the
  radius if more: 64 km on full-size Cradle; only 6 or 7 km on the giants, whose
  horizon would otherwise lie past the stars), replacing the planet's sphere,
  whose flat faces are up to 30 m off in the small system. Rings of vertices are
  computed around the point under the ship, metres apart there and kilometres
  apart far away, and rebuilt after 40 m of travel (about 13 ms on the
  test machine). Colour patches and rocks help judge height and speed. Rocks
  are only decoration: the ship does not collide with them.
- The landing legs in `main.tscn` must match `ground_clearance` on `Ship`.

## Later

Terrain and hills, re-entry, damage.

## Open questions

- Should a hard landing damage the ship?
- The ground is rebuilt every 40 m near the surface. At very high unassisted
  speeds that is every few frames, which may stutter.
- The outside camera can go below the ground when the ship is nose up close to
  it.

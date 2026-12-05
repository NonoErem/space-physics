# Flight

The ship has a real velocity. A **flight assist** (G) chooses how it is flown.

| | Assist on (default) | Assist off |
|---|---|---|
| Feel | Arcade: goes where the nose points | Newtonian |
| Throttle | Target speed, fraction of 100 m/s | Thrust, fraction of 25 m/s^2 |
| Zero throttle | Brakes to a stop and hovers | Coasts |
| Gravity | Cancelled by the engines | Acts fully |
| Air | Held against by the engines | Slows the ship (`atmosphere.md`) |

## State and controls

- Position (m) and velocity (m/s) in double precision, orientation (quaternion,
  single precision).
- Controls: throttle 0 to 1, pitch, yaw, roll -1 to 1, and "stop turning".
  Out-of-range values are clamped, NaN counts as 0.
- The ship has an angular velocity, relative to itself: see Turning.
- Axes follow Godot: +X right, +Y up, -Z forward.
- Negative or non-finite ship limits count as 0. A zero, negative or non-finite
  time step does nothing.
- A step that would overflow leaves the position unchanged.
- Ship state set from outside `step` must be finite, with a unit orientation.
- Paths are approximate: call `step` with a small, fixed `dt`.

## Turning

Thrusters change the turn rate at a limited angular acceleration (pitch 2.4,
yaw 1.6, roll 4 rad/s^2), up to a highest rate (1.2, 0.8, 2 rad/s). An
acceleration of 0 means that axis starts and stops instantly.

| | Assist on, or cruise | Assist off |
|---|---|---|
| Steering held | Sets the turn rate | Raises it, up to the highest rate |
| Released | The ship stops turning | The ship keeps turning |
| Stop key (C) | Stops all turning | Stops all turning |

- Switching assist on, or cruising, brakes a spin at the same acceleration.
- Landing, docking and the first contact of a hard landing end all turning. A
  landed ship does not turn.
- Self-levelling near the ground waits until pitch and roll have stopped.
- The three axes are independent. A real body's axes disturb each other,
  depending on how its mass is spread.
- The screen shows the turn rate with assist off above 1 degree per second.

## Assisted flight

- Speed along the nose moves towards the target at the ship's acceleration.
- Sideways velocity (left over from unassisted flight) is removed at that same
  acceleration, so switching assist back on in orbit takes a while to stop.
- If gravity were stronger than the engines, the ship would sink. Neither
  planet is.

## Unassisted flight

- Forward thrust and vertical thrusters only: to slow down, turn around and
  burn.
- No top speed. Orbits and slingshots work.
- Integrated with velocity Verlet, which keeps orbits stable.

## Gravity

- Each planet pulls with `surface gravity x (radius / distance)^2`, and the
  pulls add up. Values are in `godot/data/planets.json` (Cradle 9.8, Ember 6.0).
- Planets orbit the sun, the moon orbits Cradle, and all three spin: see
  `orbits.md`, which also explains what speeds are relative to.
- The display shows the strongest pull, vertical and horizontal speed, and the
  speed of a circular orbit at the current distance.

## Orbit readouts and guide

While seated and airborne, the screen shows, for the planet pulling hardest:
the nose angle above the level surface, the bank angle, and the lowest and
highest points the path would reach with the engine off (that planet's gravity
only). A path staying above 1 km, and above any air, counts as being in orbit.

With assist off, a guide lists what to correct: wings (within 10 degrees), nose
(within 4), heading against the direction of travel, spin aside (within 10), throttle and
the speed still needed. A roll, nose or
heading correction ends with C, since the ship would otherwise keep turning. While the wings are off, only they are advised, since
the pitch and yaw keys turn the ship about its own axes. The advised nose angle assumes full throttle. It is the
one at which thrust holds up what sideways speed does not yet, and removes
vertical speed over about 4 s, so it starts high and ends level. Below 3 km, and
still slow, it also climbs. On a planet with air, see `atmosphere.md`. The maths is
in `godot/core/orbit_guide.gd`.

## Ground

The ship can reach the surface and land: see `landing.md`, which also covers
the vertical thrusters. The whole path of each step is checked, so it cannot
pass through a planet.

## Cruise drive

- A faster mode for travel between planets, whatever the assist setting.
  Throttle is then a fraction of cruise speed (500 km/s). Gravity is ignored.
- Above normal top speed (in cruise or just after), turn rates are reduced.
- The cruise acceleration applies when the speed or the target speed is above
  normal top speed. Near a planet, acceleration is therefore normal.
- After leaving cruise, the whole velocity slows to normal top speed at the
  cruise rate. Only then does the assist setting apply again. Tapping cruise
  twice therefore brakes from any speed.
- Leaving cruise with assist off sets the throttle to zero.
- Cruise does not go below the minimum altitude (1 km). Lower than that, it
  cannot descend at all: it holds the present altitude or climbs.
- Near a planet, cruise speed is capped at `(altitude - minimum altitude) x
  approach rate`, never below normal top speed. It is also capped near a
  station (see `docking.md`).
- The time to arrival on screen is a rough figure, shown only when heading at
  the target, in cruise or with assist on.

## In Godot

The model is `godot/core/ship.gd`. `godot/ship_node.gd` steps it on each physics
frame. The test scene `godot/main.tscn` reads the keyboard, by physical key
position (QWERTY names), while the player sits in the pilot seat (see
`interior.md`): Up/Down arrows throttle, A/D yaw, Q/E roll, S/W nose
up/down, C stop turning, Left Shift/Ctrl thrust up/down, Space cruise, G flight assist, X throttle off and leave cruise, T
target marker, M the orbit map (`map.md`), comma/period time warp (`time_warp.md`), H gravity aboard (`cabin.md`), F dock and undock.
Switching assist sets the throttle to zero and leaves cruise. Ship limits can be
tuned in the inspector on the `Ship` node.

Large distances use a floating origin: the ship stays at the centre of the
scene, never turning, and the world is drawn and turned around it. Planets beyond 100 km are drawn closer
and proportionally smaller (`godot/view_math.gd`).

The `Ship` transform is read once at start, then reset. Move the ship only
through the model. An unusable start transform is reported and replaced by the origin.

## Later

Stations in orbit, boost, strafing, reverse, collisions
between ships. Docking is described in `docking.md`.

## Open questions

- Is holding an attitude by hand with assist off too hard? An attitude hold
  switch would help.

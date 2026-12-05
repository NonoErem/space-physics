# The sun and orbits

Every body pulls every other, the sun included. Planets go round the sun and
moons round planets because of where they start and how fast.

| | Radius | Surface gravity | Orbits | At | Speed, time to go round |
|---|---|---|---|---|---|
| Sun | 1,000 km | 98 m/s^2 | | | |
| Cradle | 100 km | 9.8 | Sun | 30,000 km | 1.8 km/s, 29 h |
| Ember | 60 km | 6.0 | Sun | 45,000 km | 1.5 km/s, 53 h |
| Thimble | 20 km | 1.6 | Cradle | 600 km | 400 m/s, 2 h 36 min |

Values are in `godot/data/planets.json`. The planets' orbits are tilted by 40
degrees, so that the sun is well up in the sky where the game starts. Ember
starts about 29,000 km from Cradle; the distance changes as both move.

## The full-size system

`godot/main_full.tscn` flies in a second system with the real sizes and
distances of our own, under other names, from `data/planets_full.json` and
`data/stations_full.json`. It is the scene the game starts in (F5); `main.tscn`
is the small one most tests use. The rest of this file describes the small
system unless it says otherwise.

| | After | Radius | Gravity | Distance (million km) | Stretch | Turns in | Cruise from start |
|---|---|---|---|---|---|---|---|
| Sun | the Sun | 696,000 km | 274 | | | | |
| Cinder | Mercury | 2,440 km | 3.7 | 57.9 | 0.21 | 59 days | 66 s |
| Veil, air | Venus | 6,052 km | 8.9 | 108.2 | 0.01 | 243 days, backwards | 65 s |
| Cradle, air | Earth | 6,371 km | 9.8 | 149.6 | 0.02 | 24 h | |
| Thimble | the Moon | 1,737 km | 1.6 | 0.38 from Cradle | 0.05 | one orbit | 33 s |
| Ember | Mars | 3,390 km | 3.7 | 227.9 | 0.09 | 24 h 40 min | 76 s |
| Anvil, air | Jupiter | 69,911 km | 24.8 | 778.6 | 0.05 | 9 h 55 min | 82 s |
| Kiln | Io | 1,822 km | 1.8 | 0.42 from Anvil | 0.004 | one orbit | 82 s |
| Quarry | Ganymede | 2,634 km | 1.4 | 1.07 from Anvil | 0.001 | one orbit | 92 s |
| Loom, air | Saturn | 58,232 km | 10.4 | 1,433.5 | 0.06 | 10 h 39 min | 107 s |
| Murk, air | Titan | 2,575 km | 1.35 | 1.22 from Loom | 0.03 | one orbit | 100 s |
| Stray | a dwarf, made up | 1,188 km | 0.62 | 4,488 | 0.6 | 6.4 days | 109 s |

Gravity is at the surface, in m/s^2. "Stretch" is the eccentricity.

- The planets and moons lie in one plane; Stray's orbit leans 17 degrees out of
  it and takes it from 1,800 to 7,200 million km.
- Cradle has 100 km of air; ships follow its spin fully below 150 km and not at
  all above 200 km.
- Anvil and Loom have a solid surface for now, under 500 km of air. Their ground
  turns at 12 and 10 km/s.
- Anvil pulls almost as hard as the engines push (25 m/s^2): assist can still
  lift off, but the unassisted vertical thrusters (15 m/s^2) cannot.
- The game starts 115 km above Cradle.
- Cruise reaches 50 million km/s, far faster than light. Its speed is still
  capped near bodies and stations, but it does not steer round them.
- Low orbit around Cradle needs 7.8 km/s: about 5 minutes of full thrust from
  above the air.
- The sun pulls Thimble's orbit about by a few percent, as it does the Moon's.
- Not retuned for this size: the cannon (its shells cannot orbit Cradle and are
  forgotten 2,000 km away), the orbit guide, assisted climbing (17 minutes to
  leave the air nose up), terrain, and the sky, blue in every air.

## Motion

- No paths are worked out ahead. Each step, every body is moved by the pull of
  all the others (velocity Verlet: its errors do not build up into orbits that
  slowly grow or shrink). Bodies do not collide.
- A body starts on an ellipse about its parent: given its size, how stretched it
  is and where it starts. After that the others disturb it, a little.
- The pulls are two-way. The sun swings about the middle of the system, and a
  planet about the middle it shares with its moons. The sun's swing is a few
  metres a second.
- The system as a whole stays put: speeds away from every influence are measured
  against its middle, not the sun.
- A long step is split so that the quickest orbit gets at least 500 parts, more
  if it is stretched.
- A tidally locked moon spins evenly while its orbit is not quite even, so its
  face rocks a little.

## Spin

| | One turn | Ground speed at the equator |
|---|---|---|
| Cradle | 1 h | 175 m/s |
| Ember | 2 h | 52 m/s |
| Thimble | 2 h 36 min (one orbit: the same face towards Cradle) | 13 m/s |

The sun does not spin. The game starts on Cradle's equator with the nose
pointing east, so there are about 30 minutes each of day and night.

- The ground and the air turn with the body. A landed ship rides along.
- **Assist and cruise follow the turning ground** low down: fully below 20 km,
  fading to not at all at 40 km. A body may set its own two heights with
  `corotation` in the data. The speed on screen, hovering, top speed and
  touchdown limits are all relative to it, and the ship turns with it.
- **Unassisted physics does not change.** The ship keeps its real momentum; the
  air and ground move around it. Switching assist off while hovering keeps the
  speed the ground gave.
- **Orbits ignore spin.** The orbit readouts and guide measure against the
  non-turning planet. Launching eastward starts with the ground's speed;
  westward has to cancel it first. The guide's heading advice is about
  this non-spinning motion, so after lift-off it asks you to head east.

Not included: tilted axes or seasons chosen as such, and planets bulging from
their spin.

## Frames: what speeds are measured against

Each orbiting body has an influence: `nearest distance x (mu / (3 x parent
mu))^(1/3)`, the nearest distance being `orbit_distance x (1 - eccentricity)`.
About 2,100 km for Cradle, 1,900 km for Ember, 78 km for Thimble. Inside one,
everything is measured relative to that body (the smallest, if inside two), and
it carries the ship along: assist hovers over it, cruise, landing, instruments
and the orbit guide use it, and a landed ship rides it. The sun, which the others
swing about a little, does the same within one radius of its surface. Outside
them all, speeds are relative to the system's centre (the map and the orbit
readouts are about the sun).

With assist on, entering an influence makes the engines match that body's
speed: about 70 s for a planet, 20 s for the moon. Leaving a planet's influence
on any side starts the same long change back to the system's centre.

Unassisted flight feels the pull of every body. Beside a moving body, the pull
on the body itself is subtracted, which leaves the tide. Crossing an edge changes
nothing physically.

**Known problem:** these bodies are faster than assisted top speed. Flying out
of the front of an influence with assist on, the ship brakes, the body catches it
again, and this repeats. Thimble's edge is close enough to meet this; a
planet's is some 2,000 km out. Cruise or unassisted flight gets away. Left as it
is for now.

An orbit reaching beyond the influence is shown as an escape.

## The stars

4,000 points in fixed directions (`godot/stars.gd`): scenery, not places one can
go. They turn as the ship turns, hide behind bodies, and fade out in a daytime
sky.

## The sun

Its light comes from where it is, as seen from the ship, so a distant planet's
day side can look somewhat off. It does not burn and cannot be landed on: within
about 1,000 km of its surface its pull beats the engines, and only cruise (which
still works on its surface) gets away.

## Rules for data

A spinning body has `spin_period` (s) and `spin_axis`, or if it orbits,
`tidally_locked`, and may set `corotation: [full, none]` in metres (see Spin).
An orbiting body has `parent` (listed earlier, with gravity), `orbit_distance`
(half the longest width of the ellipse), `orbit_angle` (where it starts),
optionally `orbit_tilt`, `eccentricity` (0, a circle, to 0.95) and
`periapsis_angle` (where it comes nearest, as `orbit_angle`; angles in degrees),
and may have air. It is
rejected if its influence reaches its parent (or the parent's air, or within
the height where ships stop following a spinning parent), reaches beyond the parent's influence, is too small
to carry a ship near it (less than twice its radius, or inside its own air, or,
if it spins, less than the height where ships stop following it), or overlaps that of another
body with the same parent.

A station gives `body` and `offset`, and travels with that body. The offset must
be outside the body and inside its influence. A station does not turn with a
spinning body, so it must be 500 m above the height where ships stop following
it (40.5 km by default).

## In code

- `godot/core/bodies.gd`: moves all the bodies. `prepare(planets, dt)` works out
  the next step, `advance(planets, dt)` takes it, `balance(planets)` sets the
  starting velocities once, so that the system as a whole does not drift.
- `godot/core/planet.gd`: `orbit()` sets the starting ellipse; `motion(dt)` is
  the prepared step, which what flies beside the body follows. List a parent
  before its children.
- `godot/core/ship.gd` flies each step in the reference body's frame, then adds
  the body's movement. `vx, vy, vz` are world velocities; `relative_velocity()`
  is what the pilot sees and `orbital_velocity()` ignores spin.
  `match_reference()` puts a ship at rest as the pilot sees it.
- The caller advances the bodies after stepping the ship (`time_warp.gd`).

## Later

Stations in orbit, heat near the sun, bodies colliding.

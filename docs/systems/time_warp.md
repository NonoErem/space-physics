# Time warp

Time can run at 1, 10, 100, 1000, 10,000 or 100,000 times normal speed, the last
two only while landed or docked. The keys at the QWERTY
comma and period positions make it slower and faster (`;` and `:` on AZERTY),
from anywhere in the ship. Walking inside stays at normal speed.

## When it may run fast

| | x10 | x100 and x1000 | x10,000 and x100,000 |
|---|---|---|---|
| Player aboard (`surface.md`) | needed | needed | needed |
| Landed or docked | no | no | needed |
| Pitch, yaw, roll, stop key | released | released | released |
| Vertical thrusters | allowed | released | released |
| Throttle, assist, cruise | allowed | throttle 0, assist off, cruise over | any |
| Turning | not turning | not turning | |
| Height | any, in air or on the way down | well clear | |

Turning and height only matter for a flying ship, not a landed or docked one,
and neither do throttle, assist and cruise. Docked, the keys are not read.

So at x10 one can take off, climb out of the air, cruise and land. Steering by
hand is left to normal speed: the ship would turn ten times as fast on screen.

"Well clear" is at least 5 km above every surface, or above its air. Closing on
one, there must also be 10 s at the present speed plus the engines' stopping
distance before getting that low, so that switching assist on stops the ship.
Where a body pulls harder than the engines (near the sun) is never clear.

Stations are not checked: flying past one, warp carries the ship out of docking
range at once.

When a condition stops holding, time returns to normal (not one step down) and
the screen says why. Docking and undocking also return it to normal. Asking for
more speed when it is not allowed says what is in the way.

At x100,000 a second is a little over a day: in the full-size system Cinder goes
round the Sun in about 75 s, which the map's whole-system view shows (landed; there
is no map while docked). Days and nights pass about once a second on Cradle, and
nearly three times a second on Anvil. Shells and the cannon's target are removed
at x10,000 and above.

Only the ship, the bodies and the cannon's shells run faster. Whoever walks in
the cabin, and loose things there, stay at normal speed and feel what the ship
did in its last step. So with the gravity generator off, a thrust moves them only
a tenth as much as it should, and a short jolt is usually missed. Neither weapon
can be fired; clicking says so.

## How it works

Up to x1000, instead of one long step, the game runs many short ones each frame,
and checks the conditions after each.

- **x10:** ten steps of the normal length (1/60 s). Flight, drag and contact with
  the ground are exactly as at normal speed. About 1 ms per physics step on a
  test machine. Low over the ground its mesh (`landing.md`) is
  rebuilt often, at 13 ms each: about every third frame at 100 m/s, and for faster
  flight possibly every frame (not measured).
- **x100 and x1000:** steps of up to 0.5 s. Orbits stay steady, and nothing is
  skipped over: after 50 minutes of low orbit, x1000 ended within 10 m of normal
  speed. At x1000 this costs about 2.5 ms per physics step in the small system and
  6 ms in the full-size one (12 bodies).
- **x10,000 and x100,000:** one step per frame, up to 28 minutes of game time. A
  resting ship is only carried and turned with its body, which is exact however
  long the step. The bodies split it themselves (`orbits.md`). Under 1 ms
  per frame.

## In code

`godot/core/time_warp.gd` holds the rules and steps the ship and planets.

## Later

Faster speeds in open space (needing longer steps), and "warp to" a point on the
map.

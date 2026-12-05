# Weapons

A hand gun and the ship's cannon.

Only the mechanics of a shot: no damage, ammunition, reloading or sound.

## Hand gun: data

`godot/data/weapons.json`: the mass of the projectile (kg), its muzzle speed
relative to the shooter (m/s), its drag area (m^2) and the time between shots (s).

| Weapon         | Projectile | Speed   | Recoil on 80 kg |
|----------------|------------|---------|-----------------|
| Pistol         | 8 g        | 400 m/s | 0.04 m/s        |
| Heavy launcher | 100 g      | 300 m/s | 0.38 m/s        |

## The path of a shot (`core/projectile.gd`)

A shot is far too fast for Godot's collision bodies: at 400 m/s it covers 6.7 m
between two physics steps. So the core computes its path, in steps of at most
1/240 s, and the scene casts a ray along each stretch to find what it hits.

It starts with the shooter's velocity plus the muzzle speed, in the ship's
frame. What then acts on it:

- outside a landed ship: gravity towards the planet's centre (weaker with
  height), the planet's spin (Coriolis and centrifugal) and air that thins with
  height;
- in the cabin: the same as for any loose object (see `interior.md`), in cabin
  air. With the generator off, shots curve in a turning ship.

Gravity is integrated with velocity Verlet; drag, which slows the shot in
proportion to the square of its speed, is applied after each step.

## Recoil and impact

Momentum is kept: the shooter gains `projectile mass x muzzle speed / own mass`
backwards. Standing, the floor takes it up; floating aboard or in the middle of a
jump, it changes the player's velocity. A shot that hits a loose object stops in
it, and the two then move together with the momentum they had. Anything else
stops it. The ship does not move
when shot from inside.

## In the game

- Q draws or puts away the gun, 1 and 2 choose it, click fires. On foot, aboard
  or outside. Drawing puts down what is held, and is refused if there is no room
  for it; E or sitting puts the gun away.
- Nothing can be fired during time warp.
- The barrel is turned onto whatever is under the crosshair, so a shot misses it
  only by what happens in flight. With nothing within 300 m, it is set to cross
  the line of sight at 100 m.
- Outside, three targets stand 25, 50 and 100 m from a line 10 m behind the
  ship's centre.
- The screen reports the last shot: what it hit, how far, how long it flew, its
  speed there, and how far below and beside the line of aim it arrived.
- A shot above the air, climbing faster than the speed of escape, is reported as
  gone for good (both guns can on Thimble).
- Time warp removes the shots in flight; take-off removes everything shot
  outside.

## Ship's cannon

`godot/data/ship_weapons.json`: 1 kg shells at 1,000 m/s along the nose, 5 a
second. The ship masses 20 t, so each shot changes its speed by 0.05 m/s
backwards.

### Rules (`core/gunnery.gd`, `core/shell.gd`)

- A shell keeps the ship's velocity, plus the swing of the nose if the ship is
  turning, plus the muzzle speed.
- It coasts in the world, not in the ship's frame, under the same gravity as the
  ship (all bodies, carried along with the one whose influence it is in) and
  under air as dense as it meets. It can go into orbit.
- The recoil is applied to the ship at its next step. Assisted engines cancel it
  at once; with assist off it adds up. Landed, the gear takes it. With the
  gravity generator off, loose things aboard feel the push.
- The target is a 100 kg ball of 10 m radius, put 500 m ahead moving as the ship
  does. Nothing holds it up afterwards: it falls, and is gone if it reaches a
  surface.
- A shell stops in the target or the ship (from 1 s after leaving) and shares its
  momentum. Passing within reach is checked along the whole step, in time warp
  too.
- Shells are forgotten on reaching a surface, after 2 hours, or 2,000 km away.
  At most 10 (2 s of fire): stepping many made time warp stutter.
- No firing docked, in cruise or in time warp. Shells in flight keep going
  through time warp, unlike the hand gun's, except that at x10,000 and above they
  and the target are removed and no new target can be placed.

### In the game

- From the seat, hold the left mouse button to fire; B puts out a new target.
- The open ring marks where the nose points.
- The screen shows the recoil so far, the target, the last shell and its path:
  the orbit with its lowest and highest points, or when it will come down. The
  path is worked out without air, and around one body only.

## Not done

- Only the planet one stands on pulls a shot outside: not its moon, its parent
  or the sun.
- A hand gun's shot coming back round does not hit the shooter.
- Shells pass through stations, and through the player outside.
- A shell does not turn or push the ship off its centre.
- The air's drag does not depend on the wind or on how the shot is turned.

# On the surface

Landed, the player can leave the ship and walk around it under the planet's
gravity.

## Going out and back

- F at the back of the cabin steps out behind the ship, once it has landed and
  settled level (within 0.0002 rad).
- F within 12 m of the ship's centre gets back in.
- While the player is out, the ship cannot take off, time stays normal, and the
  flight keys, seat, docking and map are not available.

## Moving

| | Value |
|---|---|
| Walking speed | 3 m/s |
| Grip: change of speed on the ground | 0.8 x gravity |
| Jump (Space) | 3 m/s upwards |
| Farthest from the ship | 1 km |

Nothing steers in mid-air. The same legs therefore give:

| Body | Gravity | Jump height | Time off the ground | To full walking speed |
|---|---|---|---|---|
| Cradle | 9.8 m/s^2 | 0.46 m | 0.6 s | 0.4 s |
| Ember | 6.0 m/s^2 | 0.75 m | 1.0 s | 0.6 s |
| Thimble | 1.6 m/s^2 | 2.8 m | 3.8 s | 2.3 s |

The screen shows gravity, air, the last jump and the distance to the ship. Air
does not affect the player, and the planet's spin is not felt.

## Objects

Going out puts a rack beside the ship, to the right of where one comes out.

| Object | Mass | Fastest fall on Cradle | Thrown at | Notes |
|---|---|---|---|---|
| Ball | 0.43 kg | 20 m/s | 15 m/s | Bounces and rolls |
| Crate | 10 kg | 25 m/s | 5.5 m/s | Stacks |
| Heavy block | 50 kg | 93 m/s | 2.4 m/s | Hardly moves when pushed |
| Sheet | 0.2 kg | 3.2 m/s | 15 m/s | Falls slowly in air |

- E on a stand takes a new one; E on an object picks it up; E again puts it
  down. A click throws it where the player looks (the first click after Esc only
  takes the mouse back).
- A held object touches nothing and weighs nothing to carry.
- It is let go from the hands' place, or else straight ahead. Where neither is
  free (nose against the ship), it stays held and the screen says so. Getting
  back in then removes it.
- The same arm everywhere: at most 15 m/s, and 150 J for heavier things.
  Gravity and air change what happens next.
- Without air (Ember, Thimble) everything falls alike.
- The player pushes objects by walking into them, no harder than their grip,
  so less in low gravity, and not in mid-air. They can be stood on; the
  player's weight does not press on them.
- At most 20 objects; taking another removes the oldest. Objects farther than
  1.1 km are removed, and all of them, with the rack, when the ship takes off.

Simplifications: air drag is the same whichever way an object faces, so the
sheet does not glide or flutter. A thrown object does not push the thrower back.

## Gun

Q draws a gun, and targets stand behind where one comes out (`weapons.md`).

## In code

- `godot/core/surface.gd`: the rules and values.
- A landed ship and its ground stand still in the ship's frame, so Godot's
  physics works there directly, with down along -Y. `godot/outdoors.gd` gives it
  the ground, as a height map 2.2 km across that follows the planet's curve, and the ship's
  hull, wings and legs. They are on their own physics layer, apart from the
  cabin's walls.
- The space under the back of the hull, between and including the rear feet, is
  closed off: there the headroom is about the player's height or less, and one
  could jam.
- Walking into something aslant slides along it. Speed that goes nowhere is
  mostly lost (at most 0.6 m/s is kept).
- `godot/core/object_kind.gd`: the objects' drag, throwing and pushing rules;
  values in `godot/data/objects.json`.
- `godot/loose_body.gd` is a Godot `RigidBody3D`, which falls, bounces, slides,
  tumbles and stacks; `godot/loose_objects.gd` is the rack and the hands.
- Godot's continuous collision detection stops all bouncing, so the ball goes
  without it and is bounced off the ground by the game when it comes in fast.
- Anything else that gets below the ground is lifted back: the thin sheet
  otherwise often fell through.
- `godot/ground.gd` draws the ground. Its rocks are decoration: one walks
  through them. They appear only within 200 m of the ship.

## Down on small bodies

"Down" on foot is the ship's down, the same everywhere around it, while real down
points to the planet's centre. The ground therefore acts as a slope falling away
from the ship, of about distance / radius: 0.6 degrees at 200 m on the 20 km
Thimble of the small system and 2.9 degrees at 1 km, next to nothing on full-size
bodies. The drawn ground also parts from the solid one out there, since its
triangles grow with distance: by up to some 20 cm at 1 km on that Thimble. It would matter for long walks on very small bodies, and the fix then
is to point gravity at the planet's centre, separately for the player, loose objects and
bullets.

## Later

Perhaps shadows, solid rocks, hills, a spacesuit and oxygen.

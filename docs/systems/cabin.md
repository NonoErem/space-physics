# Gravity aboard

The ship has an artificial gravity generator. H switches it, from anywhere
aboard. A ball and a crate in the cabin show what is felt.

## Generator on

9.8 m/s^2 towards the floor, whatever the ship does.

## Generator off

Plain mechanics, seen from inside the ship. A thing in the cabin accelerates by:

- gravity where it is, minus gravity at the ship's centre (the tides);
- minus what pushes the ship: engines, air, ground or dock;
- the effects of the cabin turning (Euler, Coriolis and centrifugal).

No rule asks what the ship is doing. It follows that:

| Ship | Inside |
|---|---|
| Coasting, orbiting or falling | Floats. Gravity is still there, but pulls everything alike |
| Thrusting | Thrown back: 2.5 g, or 3 g with the vertical thrusters too |
| Turning at speed with assist | Thrown sideways, up to the cap of about 4 g: the flight computer turns the velocity with the nose |
| Hovering with assist | The planet's weight |
| Landed or docked | The planet's weight at that height. On Cradle's equator, 9.5: its spin takes 0.3 |
| Turning | Things drift outwards and curve |

Tides are tiny: low over Cradle, 2 m from the centre, about 0.0003 m/s^2, or
half a metre in a minute from rest.

## Moving without the generator

- Within 0.35 m of something solid, W A S D, Space (up) and Left Ctrl (down)
  push off, at up to 1.5 m/s. Out of reach, one drifts on and can only swim in
  the air, feebly (0.3 m/s^2).
- C holds on: stops, within reach.
- Mouse look stays as before; the player stays upright in the ship's frame.
- With weight towards the floor (0.5 m/s^2 or more), one walks and jumps as
  outside.
- Objects are solid. Floating, bumping into one, or being hit, gives both the
  same impulse in opposite directions, and throwing pushes the thrower back.
  Standing, one pushes no harder than one's grip and is not moved.

## Objects

E picks up and puts down, a click throws (as in `surface.md`, which has their
masses). Cabin air slows them. Going outside or sitting down lets go.

## Not simulated

- The cruise drive moves the ship without any push on those aboard (it is
  fiction).
- Pushes are capped at about 4 g and turn changes at 10 rad/s^2, so that a hard
  landing does not hurl things through the walls.
- The slow turning that goes with a planet's spin or the assist levelling does
  not enter the fictitious forces. It would be far too weak to see.
- Air in the cabin does not turn or slosh by itself.
- The player does not spin, only drifts.
- Pushed hard against a wall, one may be unable to move: arms give 4 m/s^2.
- Pushing off a loose object is not possible; only the ship counts.

## In code

- `godot/core/ship.gd` notes the push of each step: the change of velocity that
  gravity alone does not explain. This covers engines, air and ground alike.
- `godot/core/cabin.gd`: the formula, and pushing off.
- `godot/cabin_body.gd` applies it to a Godot `RigidBody3D`, and puts back
  anything carried through a wall within one step.

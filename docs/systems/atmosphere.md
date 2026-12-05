# Atmosphere

Cradle has air. Ember and Thimble do not.

| | Cradle |
|---|---|
| Top | 12 km above the surface |
| `terminal_speed` | 130 m/s |
| Fall from high up, near the ground | about 150 m/s |

Values are in `godot/data/planets.json`: `atmosphere_height` and
`terminal_speed`, given together, on a body with gravity. An orbiting body's air
must fit inside its influence (`orbits.md`).

## Rules

- Density is `(1 - altitude / height)^2`: 1 at the ground, 0.25 half way up, 0
  from the top.
- Unassisted flight is slowed by `drag x density x speed^2`, against the
  velocity, with `drag = surface gravity / terminal_speed^2`.
- The air turns with the planet, and drag is against the speed through it.
- Assist and cruise are not affected: the engines hold their speed.
- At orbit speed the drag is large, so a path dipping well into the air does
  not stay an orbit.

## Orbit guide

- It climbs towards 3 km over the top at any speed (up to 400 m/s), easing off
  as it gets there. At rest in the air that means nose 60 degrees up.
- It advises starting above 14 km, and says when the ship is still in the air.
- Reaching orbit speed with the low point still in the air, it carries on, up to
  1.25 times that speed, before saying the path dips too low.
- Resuming it when already near orbit speed in or just above the air can still
  fail; climb higher with assist and start again.
- A path counts as an orbit only if it stays above the air.
- The lowest and highest points ignore drag; ends inside the air are marked.

## Display

Inside the air the sky turns blue on the way down, darker where the sun is
below the horizon. From outside, a haze rings the planet
(`godot/haze.gdshader`). It is bright on the sunlit side and fades out on the
way down, as the sky fades in. The screen shows the air density as a percentage.

## Not included

Re-entry heating, damage, wings and lift, wind, and a hazy look on distant
ground.

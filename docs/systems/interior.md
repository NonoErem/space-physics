# Ship interior

The player walks inside the ship in first person, and flies it from the seat.

## Rules

- The ship has artificial gravity: 9.8 m/s^2 towards its floor, whatever the
  ship does outside. H switches it off (`cabin.md`).
- The player starts on foot in the cabin.
- R sits down when within 1.5 m of the seat. R stands up again, except while
  docked.
- Flight keys, docking and target selection work only from the seat.
- On standing up, the ship keeps its throttle, cruise and assist settings, and
  the steering is released. With assist off it therefore keeps any turn it had
  (the screen says to sit down to stop it) and, with throttle on, keeps
  accelerating.
- Landed, F at the back of the cabin goes outside (`surface.md`).
- Time warp works seated or standing (`time_warp.md`).
- Seated, M shows the orbit map (`map.md`).
- On foot, Q draws a gun (`weapons.md`).
- Holding the right mouse button magnifies the view 10 times, anywhere but
  docked or on the map; looking turns as much slower. Far things are their real
  size, so a moon as ours is only half a degree wide without it.
- Seated, V switches between the cockpit window and the outside view. The choice
  is remembered.

## Windows

| Where | Windows | Size |
|---|---|---|
| Front | one, ahead of the seat | 3.5 x 1.5 m |
| Left and right | two each | 2.8 x 1.4 m |
| Back | one | 2.4 x 1.4 m |
| Ceiling | one skylight | 2 x 5 m |
| Floor | one, ahead of where one starts | 1.8 x 2.8 m |

They are openings without visible glass. Every wall is still one solid shape, so
nobody and nothing passes through: a shot at a window stops there, leaving its
mark in the opening. The pilot's camera looks forward only, so the
others are mostly seen on foot. The hull seen from outside shows no windows.

## Controls (physical keys, QWERTY names)

| Key | On foot | Seated |
|---|---|---|
| W A S D | Walk | Flight controls (see `flight.md`) |
| Mouse | Look | Hold the left button: cannon |
| Right button, held | Zoom 10 times | Zoom 10 times |
| R | Sit, near the seat | Stand up |
| F | Go outside, at the back | Dock and undock |
| E, click | Take, put down, throw | E rolls |
| Q, 1, 2 | Gun: draw, choose | Q rolls |
| B | Nothing | Target for the cannon |
| H | Gravity generator | Gravity generator |
| V | Nothing | Cockpit or outside view |
| Esc / click | Free / capture the mouse | Mouse is already free |

## In Godot

- The ship never moves or turns in the scene. `main.gd` turns the `World` node
  (planets, station, dust, sun) the opposite way to the ship's orientation. The
  interior therefore stands still, and walking in it needs no moving-platform
  tricks. Anything outside the ship must be a child of `World`.
- `godot/interior.gd` builds the cabin from boxes, in the ship's frame.
  `godot/character.gd` is a `CharacterBody3D`.
- The side, back, ceiling and floor windows are rectangles listed at the top of
  `interior.gd`; each wall is cut into the pieces around them.
- The interior is on render layer 2, which the sun skips: there are no shadows,
  so it would otherwise shine through the walls.
- Cameras inside need a near distance around 0.1 m or more. At 0.05 m, with the
  2000 km far limit, nothing is drawn at all.
- The interior (4 x 2.6 x 10 m) and the placeholder hull seen from outside are
  separate shapes. Only one is visible at a time.

Walking is movement and presentation. What is felt aboard is in `core/cabin.gd`.

## Later

Walking in stations, doors, other things to use on board,
real models.

## Open questions

- Should standing up with assist off cut the throttle?
- Should the player be able to get up while docked?

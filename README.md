# Space physics

A small 3D space flight project made with Godot 4.6 and GDScript, built around
the physics: gravity and orbits, atmosphere, landing, walking inside and outside
the ship, loose objects and weapons.

## Run it

Open `godot/project.godot` with Godot 4.6 and press F5. The keys are shown on
screen; their names follow your keyboard layout.

## Run the tests

Each file in `godot/tests/` ending in `_test.gd` runs headless. With `godot`
being your Godot 4.6 console executable, in PowerShell, from this folder:

```powershell
godot --headless --path godot --import
Get-ChildItem godot/tests/*_test.gd | ForEach-Object { godot --headless --fixed-fps 60 --path godot --script "res://tests/$($_.Name)"; if ($LASTEXITCODE) { Write-Host "FAILED: $($_.Name)" } }
```

A test exits with code 0 when it passes.

## Where things are

- `godot/core/`: the simulation, with no scene or input code
- `godot/data/`: bodies, stations, objects and weapons, in JSON
- `docs/systems/`: one design file per system
- `docs/roadmap.md`: what comes next

## Licence

MIT: see `LICENSE`.

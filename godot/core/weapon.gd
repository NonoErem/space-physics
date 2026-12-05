# What a gun fires. No damage or ammunition: only the mechanics of a shot.
extends RefCounted

var name := ""
var projectile_mass := 0.01  # kg
var muzzle_speed := 0.0      # m/s, relative to the shooter
var drag_area := 0.0         # m^2: drag coefficient x area facing the air
var interval := 0.0          # s between shots


# The speed a shooter of this mass gains backwards: the momentum the projectile
# takes forwards.
func recoil_speed(shooter_mass: float) -> float:
	return projectile_mass * muzzle_speed / shooter_mass if shooter_mass > 0.0 else 0.0

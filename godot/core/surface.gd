# On foot on a planet: when the player may leave the ship, and how walking and
# jumping work under its gravity. Distances here are small and measured from the
# landed ship, with y up.
extends RefCounted

const Ship := preload("res://core/ship.gd")

const WALK_SPEED := 3.0  # m/s
const JUMP_SPEED := 3.0  # m/s upwards, the same legs everywhere
# Feet push sideways with at most this share of the weight, so low gravity makes
# starting, stopping and turning slow.
const GRIP := 0.8
const RANGE := 1000.0      # m from the ship, as far as the player may go
const BOARD_RANGE := 12.0  # m from the ship's centre, near enough to get in
# The ship has settled flat enough for the ground around it to be level in its
# frame: this tilt is 0.2 m of height at RANGE.
const LEVEL_ENOUGH := 0.0002  # rad


static func can_go_out(ship: Ship) -> bool:
	return ship.docked_at == null and ship.landed_on != null and ship.landed_on.surface_gravity > 0.0 \
			and ship.tilt(ship.landed_on) < LEVEL_ENOUGH


# Leaves the ship, if that is possible now. Returns whether it did.
static func step_out(ship: Ship) -> bool:
	if ship.crew_outside or not can_go_out(ship):
		return false
	ship.crew_outside = true
	return true


# Gets back in from (x, z) beside the ship. Returns whether it did.
static func get_in(ship: Ship, x: float, z: float) -> bool:
	if not ship.crew_outside or not can_get_in(x, z):
		return false
	ship.crew_outside = false
	return true


# The nearest place to (x, z) the player may be.
static func within_range(at: Vector2) -> Vector2:
	return at.limit_length(RANGE)


static func can_get_in(x: float, z: float) -> bool:
	return Vector2(x, z).length() <= BOARD_RANGE


# Sideways velocity after dt on the ground, trying to move at wanted.
static func walk(velocity: Vector2, wanted: Vector2, gravity: float, dt: float) -> Vector2:
	return velocity.move_toward(wanted, GRIP * gravity * dt)


# How high a jump takes the feet, and for how long they are off level ground.
static func jump_height(gravity: float) -> float:
	return JUMP_SPEED * JUMP_SPEED / (2.0 * gravity) if gravity > 0.0 else INF


static func jump_time(gravity: float) -> float:
	return 2.0 * JUMP_SPEED / gravity if gravity > 0.0 else INF


# How far the ground curves down, this far over it from the point under the ship:
# negative, in metres.
static func ground_drop(radius: float, distance: float) -> float:
	var near := minf(absf(distance), radius)
	# The same as sqrt(r^2 - d^2) - r, without losing precision.
	return -near * near / (sqrt(radius * radius - near * near) + radius)

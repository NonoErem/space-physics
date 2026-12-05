# Inside the ship: how loose things accelerate there, and how one moves when
# floating. Positions and velocities are in the ship's frame, from its centre.
#
# With the gravity generator on, the floor pulls and nothing else is felt. Off,
# it is plain mechanics seen from inside the ship: what gravity does to a thing,
# less what happens to the ship around it. Nothing here asks whether the ship is
# in orbit, landed or thrusting.
extends RefCounted

const Ship := preload("res://core/ship.gd")
const Planet := preload("res://core/planet.gd")

const GENERATOR_GRAVITY := 9.8  # m/s^2 towards the floor
const STANDARD_GRAVITY := 9.8   # one g, for the readout
# Floating, one moves by pushing off something within this distance.
const REACH := 0.35        # m
const PUSH := 4.0          # m/s^2, what arms and legs give
const FLOAT_SPEED := 1.5   # m/s, as fast as one pushes off
# Out of reach one can only swim in the air: feeble, but never stranded.
const SWIM := 0.3          # m/s^2
# A floor this pushed against, or more, can be walked on.
const WALKABLE := 0.5      # m/s^2

var generator := true  # artificial gravity


# The acceleration of a thing at `at`, moving at `velocity`, in the cabin.
func acceleration(ship: Ship, planets: Array[Planet], at: Vector3, velocity: Vector3) -> Vector3:
	if generator:
		return Vector3(0.0, -GENERATOR_GRAVITY, 0.0)
	var into_ship := ship.orientation.inverse()
	var result := -(into_ship * Vector3(ship.push_x, ship.push_y, ship.push_z))
	# Tides: gravity is not quite the same here as at the ship's centre. The two
	# are subtracted in double precision.
	if not ship.drive_active:
		result += into_ship * _tide(ship, planets, ship.orientation * at)
	# The cabin turns around things that try to go straight ("fictitious forces":
	# Euler, Coriolis and centrifugal).
	var turn := Vector3(ship.turn_x, ship.turn_y, ship.turn_z)
	result -= ship.spin_up.cross(at)
	result -= 2.0 * turn.cross(velocity)
	result -= turn.cross(turn.cross(at))
	return result


# The weight felt at the ship's centre, in g.
func weight(ship: Ship, planets: Array[Planet]) -> float:
	return acceleration(ship, planets, Vector3.ZERO, Vector3.ZERO).length() / STANDARD_GRAVITY


# Velocity after dt of pushing off, towards `wanted` (a direction of length 1 at
# most). Without a wish, one drifts on, unless holding on, which stops. With
# nothing in reach, there is nothing to hold and one only swims.
static func push_off(velocity: Vector3, wanted: Vector3, hold: bool, dt: float,
		reachable := true) -> Vector3:
	if hold and reachable:
		return velocity.move_toward(Vector3.ZERO, PUSH * dt)
	if wanted == Vector3.ZERO:
		return velocity
	# Only the speed along the wish is added to: nothing else is slowed.
	var along := wanted.normalized()
	var missing := FLOAT_SPEED * minf(wanted.length(), 1.0) - velocity.dot(along)
	return velocity + along * clampf(missing, 0.0, (PUSH if reachable else SWIM) * dt)


func _tide(ship: Ship, planets: Array[Planet], offset: Vector3) -> Vector3:
	var here := ship.gravity(planets)
	var there := Ship.new()
	there.x = ship.x + offset.x
	there.y = ship.y + offset.y
	there.z = ship.z + offset.z
	var g := there.gravity(planets)
	return Vector3(g[0] - here[0], g[1] - here[1], g[2] - here[2])

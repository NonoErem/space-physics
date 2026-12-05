# The flight computer for orbits: where the ship points relative to a planet,
# where its path goes if the engine stops now, and what angle to hold to reach
# orbit. It only reads the ship.
extends RefCounted

const Ship := preload("res://core/ship.gd")
const Planet := preload("res://core/planet.gd")

# A path that stays this high, and above any air, counts as an orbit.
const SAFE_ALTITUDE := 1000.0
# How quickly the advised angle tries to remove vertical speed, in seconds.
const SETTLE_TIME := 4.0
const MAX_AIM := PI / 3.0
# Without air: below this altitude, and still slow, the advice also gains height.
const CLIMB_ALTITUDE := 3000.0
const CLIMB_TIME := 8.0  # s
const CLIMB_SPEED := 150.0  # m/s at most
# With air: until this far above its top, the advice gains height at any speed,
# faster, and easing off gently enough to level out there.
const AIR_MARGIN := 3000.0
const AIR_CLIMB_TIME := 10.0  # s
const AIR_CLIMB_SPEED := 400.0  # m/s at most
# With air, a path can still be too low on reaching orbit speed, and a little more
# speed puts it right. Past this many times that speed, it is not worth going on.
const AIR_OVERSPEED := 1.25
# Cosine of the widest angle from east that still counts as heading east (26 deg).
const EAST_ALIGNMENT := 0.9


# Angles are in radians, relative to the level surface below the ship:
# - pitch: nose above level (negative: below);
# - bank: positive when the right wing is high, PI when upside down;
# - drift: positive when the ship is moving to the right of where it points;
# - aim: the pitch to hold, at full thrust, to build speed without falling.
# lowest and highest are altitudes in metres on the path with the engine off
# (highest is INF when escaping, lowest is negative when it meets the ground).
# in_orbit is true when that whole path stays above SAFE_ALTITUDE and the air.
# lowest and highest ignore drag. in_air is true while inside the atmosphere.
# too_fast means more speed will not help any longer.
# eastward: low over a spinning planet, and moving roughly the way it turns.
static func read(ship: Ship, planet: Planet, thrust_acceleration: float) -> Dictionary:
	var rx := ship.x - planet.x
	var ry := ship.y - planet.y
	var rz := ship.z - planet.z
	var r := sqrt(rx * rx + ry * ry + rz * rz)
	if r == 0.0 or planet.radius <= 0.0 or planet.surface_gravity <= 0.0:
		return {}
	var up := Vector3(rx / r, ry / r, rz / r)
	var nose := ship.orientation * Vector3.FORWARD
	var right := ship.orientation * Vector3.RIGHT
	var roof := ship.orientation * Vector3.UP

	# Relative to the planet, which moves if it orbits something.
	var vx := ship.vx - planet.vx
	var vy := ship.vy - planet.vy
	var vz := ship.vz - planet.vz
	var vertical := (vx * rx + vy * ry + vz * rz) / r
	var speed_squared := vx * vx + vy * vy + vz * vz
	var horizontal := sqrt(maxf(speed_squared - vertical * vertical, 0.0))
	var mu := planet.surface_gravity * planet.radius * planet.radius
	var needed := sqrt(mu / r)

	# Two-body orbit: energy and angular momentum give the nearest and farthest
	# points of the path.
	var energy := speed_squared / 2.0 - mu / r
	var momentum := r * horizontal
	var eccentricity := sqrt(maxf(1.0 + 2.0 * energy * momentum * momentum / (mu * mu), 0.0))
	var nearest := momentum * momentum / (mu * (1.0 + eccentricity))
	var farthest := INF
	if energy < 0.0:
		farthest = -mu / (2.0 * energy) * (1.0 + eccentricity)
	elif vertical >= 0.0:
		nearest = r  # leaving: it will not come back down
	var lowest := nearest - planet.radius
	if planet.influence > 0.0 and farthest > planet.influence:
		farthest = INF  # the path leaves its influence

	var level_nose := nose - up * nose.dot(up)
	var velocity := Vector3(vx, vy, vz)
	var level_velocity := velocity - up * velocity.dot(up)
	var drift := 0.0
	if horizontal > 20.0 and level_nose.length() > 0.1:
		var forward := level_nose.normalized()
		drift = atan2(level_velocity.dot(forward.cross(up)), level_velocity.dot(forward))

	var turning := planet.surface_velocity(ship.x, ship.y, ship.z)
	var east := Vector3(turning[0], turning[1], turning[2])
	var eastward := planet.corotation(ship.x, ship.y, ship.z) > 0.0 and east.length() > 1.0 			and level_velocity.normalized().dot(east.normalized()) > EAST_ALIGNMENT

	# Upward acceleration needed: gravity, less what the sideways speed already
	# provides, less a correction towards the wanted vertical speed: none, except
	# early on when low.
	var climb := 0.0
	var height := r - planet.radius
	var has_air := planet.atmosphere_height > 0.0
	if has_air:
		climb = clampf((planet.atmosphere_height + AIR_MARGIN - height) / AIR_CLIMB_TIME,
				0.0, AIR_CLIMB_SPEED)
	elif horizontal < needed * 0.6:
		climb = clampf((CLIMB_ALTITUDE - height) / CLIMB_TIME, 0.0, CLIMB_SPEED)
	var wanted := mu / (r * r) - horizontal * horizontal / r - (vertical - climb) / SETTLE_TIME
	var aim := 0.0
	if thrust_acceleration > 0.0:
		aim = clampf(asin(clampf(wanted / thrust_acceleration, -1.0, 1.0)), -MAX_AIM, MAX_AIM)

	return {
		"pitch": asin(clampf(nose.dot(up), -1.0, 1.0)),
		"bank": atan2(right.dot(up), roof.dot(up)),
		"drift": drift,
		"eastward": eastward,
		"aim": aim,
		"vertical": vertical,
		"horizontal": horizontal,
		"needed": needed,
		"lowest": lowest,
		"highest": farthest - planet.radius,
		"in_orbit": lowest >= maxf(SAFE_ALTITUDE, planet.atmosphere_height) and farthest < INF,
		"in_air": height < planet.atmosphere_height,
		"too_fast": horizontal >= needed * (AIR_OVERSPEED if has_air else 1.0),
	}

# The path a ship follows with the engine off around one body. With a single
# body pulling, it is an ellipse or a hyperbola, so it is worked out directly,
# without simulating ahead. Air and the pull of other bodies are ignored.
extends RefCounted

const Ship := preload("res://core/ship.gd")
const Planet := preload("res://core/planet.gd")

const POINTS := 240  # segments along the path
# The path to show for a ship, as {body, path, dips_into_air}. body is the one it
# flies about, or the sun outside every influence (null if nothing pulls). path
# is as read() gives it, and {} while landed or docked.
static func for_ship(ship: Ship, planets: Array[Planet]) -> Dictionary:
	var body := ship.reference_body(planets)
	if body == null:
		for planet in planets:
			if planet.parent == null and planet.surface_gravity > 0.0:
				body = planet
				break
	var path := {}
	if body != null and ship.landed_on == null and ship.docked_at == null:
		var v := PackedFloat64Array([ship.vx - body.vx, ship.vy - body.vy, ship.vz - body.vz])
		path = read(ship.x - body.x, ship.y - body.y, ship.z - body.z, v[0], v[1], v[2],
				body.surface_gravity * body.radius * body.radius, body.radius, body.influence)
	return {
		"body": body,
		"path": path,
		"dips_into_air": not path.is_empty() and body.atmosphere_height > 0.0
				and path["lowest"] < body.radius + body.atmosphere_height,
	}


# Without an edge, an escaping path is cut this many times farther out than the
# ship or the lowest point of the path.
const OPEN_REACH := 20.0


# The ellipse a body is on about its parent right now, ignoring everything else:
# as read() gives it, and {} without a parent.
static func of_body(planet: Planet) -> Dictionary:
	var parent: Planet = planet.parent
	if parent == null:
		return {}
	return read(planet.x - parent.x, planet.y - parent.y, planet.z - parent.z, planet.vx - parent.vx,
			planet.vy - parent.vy, planet.vz - parent.vz, parent.mu() + planet.mu(), 0.0)


# r and v are the ship's position (m) and velocity (m/s) relative to the body's
# centre. mu is surface gravity x radius^2. ground is the body's radius, and
# edge the radius of its influence (0: none).
#
# Returns {} when there is no such path: nothing pulls, the ship is at or below
# the ground, or it moves straight towards or away from the centre (or not at
# all). Otherwise:
# - points: [x, y, z, x, y, z, ...] from the ship onwards, relative to the centre;
# - normal: [x, y, z], unit length; the ship goes round it anticlockwise;
# - period: seconds, INF if the path does not close;
# - lowest: the nearest to the centre it comes from now on, in metres;
# - end: "orbit" (it closes), "ground", "edge" or "open";
# - periapsis, apoapsis, ground, edge: only those still ahead on the path, each
#   {x, y, z, radius, time}, time being seconds from now.
static func read(rx: float, ry: float, rz: float, vx: float, vy: float, vz: float,
		mu: float, ground: float, edge := 0.0) -> Dictionary:
	var r := sqrt(rx * rx + ry * ry + rz * rz)
	var speed_squared := vx * vx + vy * vy + vz * vz
	var hx := ry * vz - rz * vy
	var hy := rz * vx - rx * vz
	var hz := rx * vy - ry * vx
	var h := sqrt(hx * hx + hy * hy + hz * hz)
	if not (mu > 0.0 and is_finite(mu) and r > ground and is_finite(r + speed_squared)
			and h > 1e-6 * r * maxf(sqrt(speed_squared), 1.0)):
		return {}

	# The eccentricity vector points at the lowest point of the path.
	var radial := rx * vx + ry * vy + rz * vz
	var k := speed_squared - mu / r
	var ex := (k * rx - radial * vx) / mu
	var ey := (k * ry - radial * vy) / mu
	var ez := (k * rz - radial * vz) / mu
	var e := sqrt(ex * ex + ey * ey + ez * ez)
	# P points to the lowest point, Q a quarter turn further on.
	var px := rx / r
	var py := ry / r
	var pz := rz / r
	if e > 1e-9:
		px = ex / e
		py = ey / e
		pz = ez / e
	var nx := hx / h
	var ny := hy / h
	var nz := hz / h
	var qx := ny * pz - nz * py
	var qy := nz * px - nx * pz
	var qz := nx * py - ny * px
	var p := h * h / mu
	# Exactly parabolic paths (by their energy) would divide by zero below. A
	# nearly straight one also has e close to 1, but must keep it.
	var energy := speed_squared * r / mu - 2.0  # negative: it comes back
	if absf(energy) < 1e-6:
		e = 1.0 + (1e-6 if energy >= 0.0 else -1e-6)
	elif absf(e - 1.0) < 1e-12:
		return {}  # too close to a straight line to work out
	var closed := e < 1.0
	var now := atan2(rx * qx + ry * qy + rz * qz, rx * px + ry * py + rz * pz)
	var period := TAU * sqrt(pow(p / (1.0 - e * e), 3.0) / mu) if closed else INF
	var lowest := p / (1.0 + e)
	var highest := p / (1.0 - e) if closed else INF

	# Where the path ends, as an angle still to go from now.
	var end := "orbit" if closed else "open"
	var to_go := TAU
	if not closed:
		var reach := edge if edge > r else OPEN_REACH * maxf(r, lowest)
		to_go = _angle_at(reach, p, e) - now
	if lowest < ground:
		var hit := -_angle_at(ground, p, e)  # on the way down
		var ahead := _ahead(now, hit, closed)
		if ahead >= 0.0 and ahead < to_go:
			to_go = ahead
			end = "ground"
	if edge > r and highest > edge:
		var ahead := _ahead(now, _angle_at(edge, p, e), closed)
		if ahead >= 0.0 and ahead <= to_go:
			to_go = ahead
			end = "edge"

	var nearest := minf(r, p / (1.0 + e * cos(now + to_go)))
	var to_lowest := _ahead(now, 0.0, closed)
	if to_lowest >= 0.0 and to_lowest <= to_go:
		nearest = lowest

	var frame := PackedFloat64Array([px, py, pz, qx, qy, qz])
	var result := {
		"points": _points(now, to_go, p, e, frame),
		"normal": PackedFloat64Array([nx, ny, nz]),
		"period": period if end == "orbit" else INF,
		"end": end,
		"lowest": nearest,
	}
	var marks := {"periapsis": 0.0, "apoapsis": PI}
	if end == "ground" or end == "edge":
		marks[end] = now + to_go
	for mark: String in marks:
		var angle: float = marks[mark]
		if mark == "apoapsis" and not closed:
			continue
		# A circle has no highest or lowest point worth naming.
		if (mark == "periapsis" or mark == "apoapsis") and e < 1e-4:
			continue
		var ahead := _ahead(now, angle, closed)
		if mark == end:
			ahead = to_go
		if ahead < 0.0 or ahead > to_go + 1e-9:
			continue
		var distance := p / (1.0 + e * cos(angle))
		var time := _time(angle, p, e, mu) - _time(now, p, e, mu)
		if closed:
			time = fposmod(time, period)
		var at := _at(distance * cos(angle), distance * sin(angle), frame)
		result[mark] = {"x": at[0], "y": at[1], "z": at[2], "radius": distance, "time": time}
	return result


# The angle from the lowest point at which the path is this far out, 0 to PI.
static func _angle_at(distance: float, p: float, e: float) -> float:
	if e == 0.0:
		return PI
	return acos(clampf((p / distance - 1.0) / e, -1.0, 1.0))


# How much angle is left until a point of the path; negative if it is behind on
# a path that does not close.
static func _ahead(now: float, angle: float, closed: bool) -> float:
	return fposmod(angle - now, TAU) if closed else angle - now


# Seconds from the lowest point to an angle (Kepler's equation).
static func _time(angle: float, p: float, e: float, mu: float) -> float:
	if e < 1.0:
		var a := p / (1.0 - e * e)
		var eccentric := atan2(sqrt(1.0 - e * e) * sin(angle), e + cos(angle))
		return (eccentric - e * sin(eccentric)) * sqrt(a * a * a / mu)
	var b := p / (e * e - 1.0)
	var hyperbolic := asinh(sqrt(e * e - 1.0) * sin(angle) / (1.0 + e * cos(angle)))
	return (e * sinh(hyperbolic) - hyperbolic) * sqrt(b * b * b / mu)


static func _points(now: float, to_go: float, p: float, e: float,
		frame: PackedFloat64Array) -> PackedFloat64Array:
	var points := PackedFloat64Array()
	if e < 1.0:
		# Evenly spaced in "eccentric" angle, or a long ellipse would be drawn
		# with very few points at its far end.
		var a := p / (1.0 - e * e)
		var flat := sqrt(1.0 - e * e)
		var from := atan2(flat * sin(now), e + cos(now))
		var span := TAU
		if to_go < TAU:
			var last := now + to_go
			span = fposmod(atan2(flat * sin(last), e + cos(last)) - from, TAU)
		for i in POINTS + 1:
			var angle := from + span * i / POINTS
			points.append_array(_at(a * (cos(angle) - e), a * flat * sin(angle), frame))
	else:
		for i in POINTS + 1:
			var angle := now + to_go * i / POINTS
			var distance := p / (1.0 + e * cos(angle))
			points.append_array(_at(distance * cos(angle), distance * sin(angle), frame))
	return points


# From coordinates in the plane of the path to [x, y, z].
static func _at(along: float, across: float, frame: PackedFloat64Array) -> PackedFloat64Array:
	return PackedFloat64Array([along * frame[0] + across * frame[3],
			along * frame[1] + across * frame[4], along * frame[2] + across * frame[5]])

# A sun, planet or moon: a sphere, moved by the pull of the others (see
# bodies.gd). A body with a parent starts in an orbit around it. It may also
# spin, taking its ground and air round with it.
extends RefCounted

# Ships near a spinning body are held to its ground by their flight computer:
# fully up to the first height above the surface, not at all from the second.
# These are the usual heights; a body may have its own.
const COROTATION_FULL := 20000.0  # m
const COROTATION_NONE := 40000.0  # m

var name := ""
var x := 0.0  # metres, double precision, like the ship
var y := 0.0
var z := 0.0
var radius := 0.0
var surface_gravity := 0.0  # m/s^2 at the surface
# Air, which slows unassisted ships. A height of 0 means there is none.
var atmosphere_height := 0.0  # m above the surface
var drag := 0.0  # 1/m: air at ground density slows by drag x speed^2

# Spin: rate is 0 without it. The axis has unit length.
var spin_rate := 0.0   # rad/s, right-handed about the axis
var spin_angle := 0.0  # rad, turned since the start
var corotation_full := COROTATION_FULL  # m above the surface, see above
var corotation_none := COROTATION_NONE
var axis_x := 0.0
var axis_y := 1.0
var axis_z := 0.0

var vx := 0.0  # m/s
var vy := 0.0
var vz := 0.0

# Orbiting bodies only. The orbit as it starts: the others disturb it.
var parent: RefCounted
var orbit_distance := 0.0  # half the longest width of the ellipse
var orbit_angle := 0.0     # rad, where it starts, from +X towards -Z
var orbit_tilt := 0.0      # rad, the orbit's plane turned about the X axis
var eccentricity := 0.0    # 0 for a circle, towards 1 ever more stretched
var periapsis_angle := 0.0  # rad, where it comes nearest, as orbit_angle
var orbit_rate := 0.0      # rad/s, on average
# Within this distance this body's gravity dominates its parent's, and a ship's
# speed is measured relative to it. 0 without a parent.
var influence := 0.0

# The step prepared by bodies.gd: how far it moves (3) and its velocity after (3).
var next_step := PackedFloat64Array()
var next_dt := NAN  # the length of that step, NAN if none is prepared


func _init(planet_name := "", px := 0.0, py := 0.0, pz := 0.0, planet_radius := 0.0,
		gravity := 0.0) -> void:
	name = planet_name
	x = px
	y = py
	z = pz
	radius = planet_radius
	surface_gravity = gravity


# Surface gravity x radius^2: how strongly the body pulls from afar.
func mu() -> float:
	return surface_gravity * radius * radius


func speed_squared() -> float:
	return vx * vx + vy * vy + vz * vz


# Puts this body in orbit around another: gives it the position and velocity of
# that ellipse. Call once, after construction, and after the parent has been put
# in its own orbit.
func orbit(around: RefCounted, distance: float, angle: float, tilt := 0.0, stretch := 0.0,
		periapsis := 0.0) -> void:
	parent = around
	orbit_distance = distance
	orbit_angle = angle
	orbit_tilt = tilt
	eccentricity = stretch
	periapsis_angle = periapsis
	var parent_mu: float = around.mu()
	var both := parent_mu + mu()
	orbit_rate = sqrt(both / (distance * distance * distance))
	var nearest := distance * (1.0 - stretch)
	influence = nearest * pow(mu() / (3.0 * parent_mu), 1.0 / 3.0) if parent_mu > 0.0 else 0.0
	var from_nearest := angle - periapsis
	var width := distance * (1.0 - stretch * stretch)  # the semi-latus rectum
	var away := width / (1.0 + stretch * cos(from_nearest))
	var speed := sqrt(both / width) if width > 0.0 else 0.0
	var outward := speed * stretch * sin(from_nearest)
	var sideways := speed * (1.0 + stretch * cos(from_nearest))
	var offset := _in_orbit_plane(away * cos(angle), away * sin(angle))
	var velocity := _in_orbit_plane(outward * cos(angle) - sideways * sin(angle),
			outward * sin(angle) + sideways * cos(angle))
	x = around.x + offset[0]
	y = around.y + offset[1]
	z = around.z + offset[2]
	vx = around.vx + velocity[0]
	vy = around.vy + velocity[1]
	vz = around.vz + velocity[2]
	next_dt = NAN


# From coordinates in the starting plane of the orbit to [x, y, z]. At no tilt
# it is the XZ plane, going from +X towards -Z.
func _in_orbit_plane(along: float, across: float) -> PackedFloat64Array:
	return PackedFloat64Array([along, across * sin(orbit_tilt), -across * cos(orbit_tilt)])


# Makes the body spin, one turn every period seconds, about the given axis.
func set_spin(period: float, ax: float, ay: float, az: float) -> void:
	# Scaled first, so that squaring cannot overflow or vanish.
	var largest := maxf(absf(ax), maxf(absf(ay), absf(az)))
	if not (period > 0.0 and largest > 0.0 and is_finite(TAU / period)
			and is_finite(ax) and is_finite(ay) and is_finite(az)):
		return
	var a := ax / largest
	var b := ay / largest
	var c := az / largest
	var length := sqrt(a * a + b * b + c * c)
	spin_rate = TAU / period
	axis_x = a / length
	axis_y = b / length
	axis_z = c / length


# Spins so as to keep the same face towards the parent. Call after orbit().
func lock_to_parent() -> void:
	if parent != null:
		set_spin(TAU / orbit_rate, 0.0, cos(orbit_tilt), sin(orbit_tilt))


# How fast the ground (or air) at a point moves around the body's centre, as
# [x, y, z] in m/s.
func surface_velocity(px: float, py: float, pz: float) -> PackedFloat64Array:
	var rx := px - x
	var ry := py - y
	var rz := pz - z
	return PackedFloat64Array([spin_rate * (axis_y * rz - axis_z * ry),
			spin_rate * (axis_z * rx - axis_x * rz), spin_rate * (axis_x * ry - axis_y * rx)])


# The vector (a, b, c) turned about the spin axis by an angle, as [x, y, z].
func turned(a: float, b: float, c: float, angle: float) -> PackedFloat64Array:
	var cross_x := axis_y * c - axis_z * b
	var cross_y := axis_z * a - axis_x * c
	var cross_z := axis_x * b - axis_y * a
	var s := sin(angle)
	var half := sin(angle / 2.0)
	var d := 2.0 * half * half  # 1 - cos(angle), exact for small angles
	return PackedFloat64Array([
		a + s * cross_x + d * (axis_y * cross_z - axis_z * cross_y),
		b + s * cross_y + d * (axis_z * cross_x - axis_x * cross_z),
		c + s * cross_z + d * (axis_x * cross_y - axis_y * cross_x),
	])


# How much of the spin a flight computer follows at a point: 0 to 1.
func corotation(px: float, py: float, pz: float) -> float:
	if spin_rate == 0.0:
		return 0.0
	return clampf((corotation_none - altitude(px, py, pz)) / (corotation_none - corotation_full), 0.0, 1.0)


# Takes the step bodies.gd prepared, and spins for as long.
func apply_step() -> void:
	if is_nan(next_dt):
		return
	spin_angle = fposmod(spin_angle + spin_rate * next_dt, TAU)
	x += next_step[0]
	y += next_step[1]
	z += next_step[2]
	vx = next_step[3]
	vy = next_step[4]
	vz = next_step[5]
	next_dt = NAN


# What the prepared step of dt will do, without doing it: [dx, dy, dz] moved and
# [vx, vy, vz] after. A body nothing was prepared for carries on straight.
func motion(dt: float) -> PackedFloat64Array:
	if next_dt != dt:
		return PackedFloat64Array([vx * dt, vy * dt, vz * dt, vx, vy, vz])
	return next_step


# Gives the planet air. terminal_speed (m/s) is the speed at which drag at ground
# level equals gravity. A ship falling from high up is still slowing down when it
# arrives, so it lands somewhat faster. Needs gravity.
func set_atmosphere(height: float, terminal_speed: float) -> void:
	atmosphere_height = height
	drag = surface_gravity / (terminal_speed * terminal_speed)


# How thick the air is at a point: 1 at the surface, 0 at the top and beyond.
func air_density(px: float, py: float, pz: float) -> float:
	if atmosphere_height <= 0.0:
		return 0.0
	var thinness := clampf(altitude(px, py, pz) / atmosphere_height, 0.0, 1.0)
	return (1.0 - thinness) * (1.0 - thinness)


# Distance from a point to the surface. Negative inside the planet.
func altitude(px: float, py: float, pz: float) -> float:
	var dx := px - x
	var dy := py - y
	var dz := pz - z
	return sqrt(dx * dx + dy * dy + dz * dz) - radius

# A sun, planet or moon: a sphere. A body with a parent follows a fixed circle
# around it, as fast as the parent's gravity requires, and is carried along if
# the parent moves. It does not pull the parent. A body without a parent stays
# in place. A body may also spin, taking its ground and air round with it.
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

# Orbiting bodies only.
var parent: RefCounted
var orbit_distance := 0.0  # from the parent's centre
var orbit_angle := 0.0     # rad, from +X towards -Z
var orbit_tilt := 0.0      # rad, the orbit's plane turned about the X axis
var orbit_rate := 0.0      # rad/s
var vx := 0.0              # m/s, zero without a parent
var vy := 0.0
var vz := 0.0
# Within this distance this body's gravity dominates its parent's, and a ship's
# speed is measured relative to it. 0 without a parent.
var influence := 0.0


func _init(planet_name := "", px := 0.0, py := 0.0, pz := 0.0, planet_radius := 0.0,
		gravity := 0.0) -> void:
	name = planet_name
	x = px
	y = py
	z = pz
	radius = planet_radius
	surface_gravity = gravity


# Puts this body in orbit around another. Call once, after construction, and
# after the parent has been put in its own orbit.
func orbit(around: RefCounted, distance: float, angle: float, tilt := 0.0) -> void:
	parent = around
	orbit_distance = distance
	orbit_angle = angle
	orbit_tilt = tilt
	var parent_mu: float = around.surface_gravity * around.radius * around.radius
	orbit_rate = sqrt(parent_mu / (distance * distance * distance))
	var mu := surface_gravity * radius * radius
	influence = distance * pow(mu / (3.0 * parent_mu), 1.0 / 3.0) if parent_mu > 0.0 else 0.0
	advance(0.0)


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


# Spins, and moves along the orbit, by dt seconds. Advance a parent before the
# bodies that orbit it.
func advance(dt: float) -> void:
	if not is_finite(dt):
		return
	spin_angle = fposmod(spin_angle + spin_rate * dt, TAU)
	if parent == null:
		return
	orbit_angle = fposmod(orbit_angle + orbit_rate * dt, TAU)
	var offset := orbit_offset(orbit_angle)
	var velocity := _orbit_velocity(orbit_angle)
	x = parent.x + offset[0]
	y = parent.y + offset[1]
	z = parent.z + offset[2]
	vx = parent.vx + velocity[0]
	vy = parent.vy + velocity[1]
	vz = parent.vz + velocity[2]


# What advance(dt) on this body and its parents would do, without doing it:
# [dx, dy, dz, vx, vy, vz].
func motion(dt: float) -> PackedFloat64Array:
	if parent == null:
		return PackedFloat64Array([0.0, 0.0, 0.0, 0.0, 0.0, 0.0])
	var of_parent: PackedFloat64Array = parent.motion(dt)
	var next := orbit_angle + orbit_rate * dt
	var from := orbit_offset(orbit_angle)
	var to := orbit_offset(next)
	var velocity := _orbit_velocity(next)
	return PackedFloat64Array([
		of_parent[0] + to[0] - from[0], of_parent[1] + to[1] - from[1], of_parent[2] + to[2] - from[2],
		of_parent[3] + velocity[0], of_parent[4] + velocity[1], of_parent[5] + velocity[2],
	])


# At right angles to the plane of the orbit, going round it anticlockwise.
func orbit_normal() -> Vector3:
	return Vector3(0.0, cos(orbit_tilt), sin(orbit_tilt))


# From the parent to this body at an orbit angle, as [x, y, z]. At no tilt the orbit lies in
# the XZ plane, going from +X towards -Z.
func orbit_offset(angle: float) -> PackedFloat64Array:
	var along := orbit_distance * cos(angle)
	var across := orbit_distance * sin(angle)
	return PackedFloat64Array([along, across * sin(orbit_tilt), -across * cos(orbit_tilt)])


# Velocity around the parent at an orbit angle.
func _orbit_velocity(angle: float) -> PackedFloat64Array:
	var speed := orbit_distance * orbit_rate
	return PackedFloat64Array([-speed * sin(angle), speed * cos(angle) * sin(orbit_tilt),
			-speed * cos(angle) * cos(orbit_tilt)])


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

# A projectile in flight, in the ship's frame (metres from its centre). It moves
# too fast for Godot's collision bodies, so its path is computed here and the
# scene checks each stretch of it for hits.
#
# Where it is fired decides what acts on it: see on_planet() and in_cabin().
extends RefCounted

const Ship := preload("res://core/ship.gd")
const Planet := preload("res://core/planet.gd")
const Cabin := preload("res://core/cabin.gd")
const ObjectKind := preload("res://core/object_kind.gd")

const MOST_STEP := 1.0 / 240.0  # s, long flights are cut into steps this short

# Position and velocity, in double precision.
var x := 0.0
var y := 0.0
var z := 0.0
var vx := 0.0
var vy := 0.0
var vz := 0.0
var mass := 0.01
var drag_area := 0.0
var age := 0.0  # s in flight

var _field: Callable  # (position, velocity as PackedFloat64Array) -> acceleration
var _air: Callable    # (position) -> kg/m^3
var _planet: Planet   # outside only
var _centre := 0.0    # y of its centre
var _spin_x := 0.0    # its turning, in the ship's frame, rad/s
var _spin_y := 0.0
var _spin_z := 0.0


# Outside a landed ship: gravity towards the planet's centre, which lies below
# ground_height, with the air thinning upwards. The ship's frame turns with the
# planet, so the shot also drifts as if pushed (Coriolis, centrifugal).
func on_planet(planet: Planet, ground_height: float, orientation: Quaternion) -> void:
	var centre := ground_height - planet.radius
	var spin := orientation.inverse() * (Vector3(planet.axis_x, planet.axis_y, planet.axis_z) * planet.spin_rate)
	var mu := planet.surface_gravity * planet.radius * planet.radius
	_planet = planet
	_centre = centre
	_spin_x = spin.x
	_spin_y = spin.y
	_spin_z = spin.z
	_field = func(at: PackedFloat64Array, v: PackedFloat64Array) -> PackedFloat64Array:
		var ry := at[1] - centre
		var distance := sqrt(at[0] * at[0] + ry * ry + at[2] * at[2])
		var pull := mu / (distance * distance * distance)
		var wx: float = spin.x
		var wy: float = spin.y
		var wz: float = spin.z
		# w x r, then w x (w x r)
		var ax := wy * at[2] - wz * ry
		var ay := wz * at[0] - wx * at[2]
		var az := wx * ry - wy * at[0]
		return PackedFloat64Array([
			-pull * at[0] - 2.0 * (wy * v[2] - wz * v[1]) - (wy * az - wz * ay),
			-pull * ry - 2.0 * (wz * v[0] - wx * v[2]) - (wz * ax - wx * az),
			-pull * at[2] - 2.0 * (wx * v[1] - wy * v[0]) - (wx * ay - wy * ax),
		])
	_air = func(at: PackedFloat64Array) -> float:
		var ry := at[1] - centre
		var distance := sqrt(at[0] * at[0] + ry * ry + at[2] * at[2])
		# The planet thins its air the same way all round: ask at that distance.
		return ObjectKind.AIR_DENSITY * planet.air_density(planet.x, planet.y + distance, planet.z)


# In the cabin: what core/cabin.gd says, in cabin air.
func in_cabin(cabin: Cabin, ship: Ship, planets: Array[Planet]) -> void:
	_planet = null
	_field = func(at: PackedFloat64Array, v: PackedFloat64Array) -> PackedFloat64Array:
		var a := cabin.acceleration(ship, planets, Vector3(at[0], at[1], at[2]), Vector3(v[0], v[1], v[2]))
		return PackedFloat64Array([a.x, a.y, a.z])
	_air = func(_at: PackedFloat64Array) -> float:
		return ObjectKind.AIR_DENSITY


func speed() -> float:
	return sqrt(vx * vx + vy * vy + vz * vz)


func position() -> Vector3:
	return Vector3(x, y, z)


func velocity() -> Vector3:
	return Vector3(vx, vy, vz)


# Height above the ground's curve. Outside only.
func altitude() -> float:
	var ry := y - _centre
	return sqrt(x * x + ry * ry + z * z) - _planet.radius


func below_ground() -> bool:
	return _planet != null and altitude() < 0.0


# Above the air, climbing, and too fast for the planet to bring it back. The
# speed that counts includes what the planet's turning gives it.
func escaping() -> bool:
	if _planet == null or altitude() <= _planet.atmosphere_height:
		return false
	var ry := y - _centre
	var wx := vx + _spin_y * z - _spin_z * ry
	var wy := vy + _spin_z * x - _spin_x * z
	var wz := vz + _spin_x * ry - _spin_y * x
	var distance := sqrt(x * x + ry * ry + z * z)
	var escape := sqrt(2.0 * _planet.surface_gravity * _planet.radius * _planet.radius / distance)
	return x * vx + ry * vy + z * vz > 0.0 and sqrt(wx * wx + wy * wy + wz * wz) > escape


# The impulse (kg m/s) given to an object it stops in: the two then move
# together, keeping their momentum.
func impulse_into(body_mass: float, body_velocity: Vector3) -> Vector3:
	if body_mass <= 0.0:
		return Vector3.ZERO
	return (velocity() - body_velocity) * (mass * body_mass / (mass + body_mass))


# How far below (negative: above) and beside the line of aim a point is, in
# metres. "Below" is across the line, towards the frame's -Y.
static func miss(from: Vector3, aim: Vector3, at: Vector3) -> Vector2:
	var line := aim.normalized()
	var up := Vector3.UP - line * line.y
	if up.length_squared() < 1e-6:  # aimed straight up or down
		up = Vector3.BACK - line * line.z
	up = up.normalized()
	var path := at - from
	return Vector2(-path.dot(up), absf(path.dot(line.cross(up))))


func advance(dt: float) -> void:
	if not is_finite(dt) or dt <= 0.0 or not _field.is_valid():
		return
	var steps := ceili(dt / MOST_STEP - 1e-9)
	var h := dt / steps
	for i in steps:
		_step(h)
	age += dt


# Velocity Verlet, then drag.
func _step(h: float) -> void:
	var a: PackedFloat64Array = _field.call(PackedFloat64Array([x, y, z]), PackedFloat64Array([vx, vy, vz]))
	x += vx * h + 0.5 * a[0] * h * h
	y += vy * h + 0.5 * a[1] * h * h
	z += vz * h + 0.5 * a[2] * h * h
	var guess := PackedFloat64Array([vx + a[0] * h, vy + a[1] * h, vz + a[2] * h])
	var after: PackedFloat64Array = _field.call(PackedFloat64Array([x, y, z]), guess)
	vx += 0.5 * (a[0] + after[0]) * h
	vy += 0.5 * (a[1] + after[1]) * h
	vz += 0.5 * (a[2] + after[2]) * h
	var density: float = _air.call(PackedFloat64Array([x, y, z]))
	if density > 0.0:
		var kept := 1.0 / (1.0 + 0.5 * density * drag_area / mass * speed() * h)
		vx *= kept
		vy *= kept
		vz *= kept

# Something coasting in the world: a cannon shell, or the target to shoot at. It
# is under the same gravity as the ship, and under air as dense as it meets, in
# double precision world coordinates. Step it before the planets are advanced.
extends RefCounted

const Ship := preload("res://core/ship.gd")
const Planet := preload("res://core/planet.gd")
const Bodies := preload("res://core/bodies.gd")
const ObjectKind := preload("res://core/object_kind.gd")

var x := 0.0  # metres
var y := 0.0
var z := 0.0
var vx := 0.0  # m/s
var vy := 0.0
var vz := 0.0
var mass := 1.0       # kg
var drag_area := 0.0  # m^2
var age := 0.0        # s


# Moves on by dt, as Ship.step does: in the frame of the body whose pull rules
# here, then along with it.
func step(dt: float, planets: Array[Planet]) -> void:
	if not is_finite(dt) or dt <= 0.0:
		return
	Bodies.prepare(planets, dt)
	var body := Ship.reference_at(x, y, z, planets)
	var motion := PackedFloat64Array([0.0, 0.0, 0.0, 0.0, 0.0, 0.0])
	var frame := PackedFloat64Array([0.0, 0.0, 0.0])  # the body's own fall
	if body != null:
		motion = body.motion(dt)
		vx -= body.vx
		vy -= body.vy
		vz -= body.vz
		frame = Ship.gravity_at(body.x, body.y, body.z, planets)
	var a := Ship.gravity_at(x, y, z, planets)
	var ax := a[0] - frame[0]
	var ay := a[1] - frame[1]
	var az := a[2] - frame[2]
	x += vx * dt + 0.5 * ax * dt * dt
	y += vy * dt + 0.5 * ay * dt * dt
	z += vz * dt + 0.5 * az * dt * dt
	var after := Ship.gravity_at(x, y, z, planets)
	vx += 0.5 * (ax + after[0] - frame[0]) * dt
	vy += 0.5 * (ay + after[1] - frame[1]) * dt
	vz += 0.5 * (az + after[2] - frame[2]) * dt
	_drag(planets, dt)
	x += motion[0]
	y += motion[1]
	z += motion[2]
	vx += motion[3]
	vy += motion[4]
	vz += motion[5]
	age += dt


# The planet whose ground this is below, or null.
func below_ground(planets: Array[Planet]) -> Planet:
	for planet in planets:
		if planet.altitude(x, y, z) < 0.0:
			return planet
	return null


# The air moves and spins with its planet. As in Ship, it can slow the thing to
# the air's speed but never turn it round.
func _drag(planets: Array[Planet], dt: float) -> void:
	for planet in planets:
		var density := ObjectKind.AIR_DENSITY * planet.air_density(x, y, z)
		if density <= 0.0 or mass <= 0.0:
			continue
		var air := planet.surface_velocity(x, y, z)
		var a := vx - air[0]
		var b := vy - air[1]
		var c := vz - air[2]
		var kept := 1.0 / (1.0 + 0.5 * density * drag_area / mass * sqrt(a * a + b * b + c * c) * dt)
		vx = air[0] + a * kept
		vy = air[1] + b * kept
		vz = air[2] + c * kept

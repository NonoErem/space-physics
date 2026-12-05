# Ship flight and landing. Axes follow Godot's convention: +X right, +Y up, -Z forward.
#
# Two ways of flying:
# - Assisted (and in cruise): arcade handling. The ship goes where its nose
#   points, and the engines cancel gravity and any sideways drift.
# - Unassisted: Newtonian. Throttle is thrust, and gravity and air do the rest.
#
# Low over a spinning body, assist and cruise hold the ship to its turning
# ground. Unassisted physics is unchanged, but air and ground move.
#
# Near an orbiting planet or moon everything above happens relative to it, and
# it carries the ship with it. vx, vy, vz are always the velocity in the world;
# use relative_velocity() for what the pilot sees. The caller moves the bodies
# (Bodies.advance) after stepping the ship.
#
# step() expects valid state: finite values and a unit-length orientation. Code
# that sets these directly (such as loading a save) must check them.
extends RefCounted

const ShipLimits := preload("res://core/ship_limits.gd")
const Planet := preload("res://core/planet.gd")
const Bodies := preload("res://core/bodies.gd")
const Station := preload("res://core/station.gd")

# What was wrong with the last contact with the ground.
enum Fault { NONE, TOO_FAST, SLIDING, TILTED }

const MASS := 20000.0  # kg, for what pushes the ship by momentum
const GROUND_TOLERANCE := 0.05  # m, this close counts as on the ground
const LONG_STEP := 1.0  # s, longer is only taken at rest, in much faster time
# Limits on what a step reports as felt aboard: contacts with the ground change
# speed or turning at once, which would otherwise be enormous for one step.
const MOST_PUSH := 40.0  # m/s^2
const MOST_SPIN_UP := 10.0  # rad/s^2

# Position in metres and velocity in m/s. Kept as separate floats, which are
# double precision. Vector3 is single precision and would lose accuracy.
var x := 0.0
var y := 0.0
var z := 0.0
var vx := 0.0
var vy := 0.0
var vz := 0.0
var orientation := Quaternion.IDENTITY  # ship space to world space
# Angular velocity in rad/s, about the ship's own axes: +X pitches the nose up,
# +Y turns it left, +Z raises the right wing.
var turn_x := 0.0
var turn_y := 0.0
var turn_z := 0.0
var docked_at: Station                  # null when flying
var landed_on: Planet                   # null unless standing on its gear
var crew_outside := false               # nobody aboard to take off with
var landing_fault := Fault.NONE         # cleared on leaving the ground
# True in cruise, and afterwards until the ship is back to normal top speed.
var drive_active := false
# What the last step did to the ship that those aboard can feel (see cabin.gd).
# The push is the acceleration given by everything but gravity: engines, air and
# ground, in m/s^2 in world axes. 0 while the cruise drive moves the ship.
var push_x := 0.0
var push_y := 0.0
var push_z := 0.0
var spin_up := Vector3.ZERO  # change of turn rate, rad/s^2, ship axes
# A change of velocity from outside, such as a cannon's recoil, for the next step.
var _kick := PackedFloat64Array([0.0, 0.0, 0.0])
# The acceleration of the frame being flown in: a body's, during its step.
var _frame_pull := PackedFloat64Array([0.0, 0.0, 0.0])
# Where a landed ship stands, from its body's centre: see _ride().
var _stand := PackedFloat64Array()
# True while velocity is being measured against the turning ground.
var _in_ground_frame := false

# Length of the velocity. Setting it points the velocity along the nose.
var speed: float:
	get:
		return _length(vx, vy, vz)
	set(value):
		var forward := _forward(orientation)
		vx = forward[0] * value
		vy = forward[1] * value
		vz = forward[2] * value


# Advances the ship by dt seconds. Does nothing if dt is not a positive, finite
# number. Paths are approximate, so call this with a small, fixed dt (1/60).
#
# throttle is 0 to 1: a fraction of top speed when assisted, of thrust when not.
# pitch, yaw and roll are -1 to 1; positive means nose up, nose right, right
# wing down. Out-of-range values are clamped and NaN counts as 0.
#
# With cruise on, throttle is a fraction of cruise speed and gravity is ignored.
# Near a planet or station the cruise speed is capped by distance, and cruise
# does not go below min_altitude.
#
# lift is -1 to 1, the vertical thrusters (positive is up); ignored in cruise.
# A landed ship stays put until lift is positive.
#
# With assist (and in cruise), the steering sets the turn rate and the ship
# stops turning when released. Without it, the steering pushes the turn rate and
# the ship keeps turning until pushed back, or stop_turning is true.
func step(throttle: float, pitch: float, yaw: float, roll: float, limits: ShipLimits, dt: float,
		cruise := false, planets: Array[Planet] = [], stations: Array[Station] = [],
		assist := true, lift := 0.0, stop_turning := false) -> void:
	if not is_finite(dt) or dt <= 0.0:
		return
	Bodies.prepare(planets, dt)  # where they are about to be
	if docked_at != null:
		_feel_held(planets)
		spin_up = Vector3.ZERO
		if docked_at.body != null:
			_carry(docked_at.body.motion(dt), 0.0, 0.0, 0.0)  # with the station
		return
	var body := reference_body(planets)
	if body == null:
		_fly_and_feel(throttle, pitch, yaw, roll, limits, dt, cruise, planets, stations, assist, lift,
				stop_turning)
		return
	# Fly in the body's frame, where it stands still, then move along with it.
	var motion := body.motion(dt)
	_set_velocity(vx - body.vx, vy - body.vy, vz - body.vz)
	# The body falls freely, so what pulls it is not felt beside it (only the
	# difference, the tide, is). Its own pull on its centre is zero.
	_frame_pull = _gravity_at(body.x, body.y, body.z, planets)
	_fly_and_feel(throttle, pitch, yaw, roll, limits, dt, cruise, planets, stations, assist, lift,
			stop_turning)
	_frame_pull = PackedFloat64Array([0.0, 0.0, 0.0])
	_carry(motion, vx, vy, vz)


# Changes the velocity at the start of the next step, so that it is felt aboard.
# On the ground the gear takes it up; docked, the dock does.
func kick(dvx: float, dvy: float, dvz: float) -> void:
	if docked_at == null and is_finite(dvx + dvy + dvz):
		_kick[0] += dvx
		_kick[1] += dvy
		_kick[2] += dvz


# _fly(), noting what it did that gravity alone would not have.
func _fly_and_feel(throttle: float, pitch: float, yaw: float, roll: float, limits: ShipLimits,
		dt: float, cruise: bool, planets: Array[Planet], stations: Array[Station],
		assist: bool, lift: float, stop_turning: bool) -> void:
	var turning := Vector3(turn_x, turn_y, turn_z)
	var was_x := vx
	var was_y := vy
	var was_z := vz
	var before := _felt_gravity(planets)
	_set_velocity(vx + _kick[0], vy + _kick[1], vz + _kick[2])
	_kick = PackedFloat64Array([0.0, 0.0, 0.0])
	_fly(throttle, pitch, yaw, roll, limits, dt, cruise, planets, stations, assist, lift, stop_turning)
	spin_up = ((Vector3(turn_x, turn_y, turn_z) - turning) / dt).limit_length(MOST_SPIN_UP)
	if drive_active:
		_set_push(0.0, 0.0, 0.0)  # the drive moves space, not the ship through it
		return
	var after := _felt_gravity(planets)
	if landed_on != null and dt > LONG_STEP:
		# The ground turns far during such a step: the changes of velocity over it
		# say nothing about what is felt at any moment.
		_set_push(-after[0], -after[1], -after[2])
		return
	_set_push((vx - was_x) / dt - (before[0] + after[0]) / 2.0,
			(vy - was_y) / dt - (before[1] + after[1]) / 2.0,
			(vz - was_z) / dt - (before[2] + after[2]) / 2.0)


# Held still, as by a dock: pushed as hard as gravity pulls.
func _feel_held(planets: Array[Planet]) -> void:
	var g := gravity(planets)
	if docked_at.body != null:
		var of_body := _gravity_at(docked_at.body.x, docked_at.body.y, docked_at.body.z, planets)
		g = PackedFloat64Array([g[0] - of_body[0], g[1] - of_body[1], g[2] - of_body[2]])
	_set_push(-g[0], -g[1], -g[2])


func _set_push(a: float, b: float, c: float) -> void:
	var strength := _length(a, b, c)
	if not is_finite(strength):
		return
	var kept := 1.0 if strength <= MOST_PUSH else MOST_PUSH / strength
	push_x = a * kept
	push_y = b * kept
	push_z = c * kept


# Moves along with a body: its motion(), plus the velocity relative to it.
func _carry(motion: PackedFloat64Array, own_vx: float, own_vy: float, own_vz: float) -> void:
	if is_finite(x + motion[0]) and is_finite(y + motion[1]) and is_finite(z + motion[2]):
		x += motion[0]
		y += motion[1]
		z += motion[2]
	_set_velocity(own_vx + motion[3], own_vy + motion[4], own_vz + motion[5])


# The body the ship is flying relative to, or null (the world, in which the
# system's centre is at rest). Inside a planet's influence a moon's is smaller,
# and wins. The central body moves a little too: close to it, it is returned, so
# that it does not slide into a ship resting on it.
func reference_body(planets: Array[Planet]) -> Planet:
	return reference_at(x, y, z, planets)


# The same, for anything at a point.
static func reference_at(px: float, py: float, pz: float, planets: Array[Planet]) -> Planet:
	var found: Planet = null
	var central: Planet = null
	for planet in planets:
		if planet.parent == null:
			if planet.speed_squared() > 0.0 and planet.altitude(px, py, pz) <= planet.radius:
				central = planet
		elif planet.altitude(px, py, pz) + planet.radius <= planet.influence \
				and (found == null or planet.influence < found.influence):
			found = planet
	return central if found == null else found


# Velocity as the pilot sees it and assist holds it, as [x, y, z]: relative to
# the reference body and, low over a spinning one, to its turning ground.
func relative_velocity(planets: Array[Planet]) -> PackedFloat64Array:
	var v := orbital_velocity(planets)
	var ground := _frame_velocity(nearest_planet(planets))
	return PackedFloat64Array([v[0] - ground[0], v[1] - ground[1], v[2] - ground[2]])


# Velocity relative to the reference body's centre, whatever it spins: what
# decides an orbit.
func orbital_velocity(planets: Array[Planet]) -> PackedFloat64Array:
	var body := reference_body(planets)
	if body == null:
		return PackedFloat64Array([vx, vy, vz])
	return PackedFloat64Array([vx - body.vx, vy - body.vy, vz - body.vz])


# The velocity of the frame assist uses near a planet, around its centre.
func _frame_velocity(planet: Planet) -> PackedFloat64Array:
	if planet == null:
		return PackedFloat64Array([0.0, 0.0, 0.0])
	var share := planet.corotation(x, y, z)
	var ground := planet.surface_velocity(x, y, z)
	return PackedFloat64Array([ground[0] * share, ground[1] * share, ground[2] * share])


func relative_speed(planets: Array[Planet]) -> float:
	var v := relative_velocity(planets)
	return _length(v[0], v[1], v[2])


# Sets the ship at rest as the pilot sees it, such as at the start of a game.
func match_reference(planets: Array[Planet]) -> void:
	var body := reference_body(planets)
	var ground := _frame_velocity(nearest_planet(planets))
	if body == null:
		_set_velocity(ground[0], ground[1], ground[2])
	else:
		_set_velocity(body.vx + ground[0], body.vy + ground[1], body.vz + ground[2])


# step() in a frame where the reference body stands still.
func _fly(throttle: float, pitch: float, yaw: float, roll: float, limits: ShipLimits, dt: float,
		cruise: bool, planets: Array[Planet], stations: Array[Station],
		assist: bool, lift: float, stop_turning: bool) -> void:
	var vertical_input := _input(lift, -1.0)
	if landed_on != null:
		_stop_dead()
		if vertical_input <= 0.0 or crew_outside:
			_level(landed_on, _limit(limits.level_rate) * dt)  # settles on the gear
			_ride(landed_on, dt)
			return
		landed_on = null
		landing_fault = Fault.NONE
		cruise = false

	var max_speed := _limit(limits.max_speed)
	var normal_limit := max_speed * (1.0 + 1e-9)  # allows for rounding
	var near := nearest_planet(planets)
	var frame := _frame_velocity(near)
	var past := _length(vx - frame[0], vy - frame[1], vz - frame[2])
	if cruise:
		drive_active = true
	elif past <= normal_limit:
		drive_active = false
	# Steering is gentler above normal top speed, in cruise or just after it.
	var agility := 1.0
	if drive_active and past > normal_limit:
		agility = minf(_limit(limits.cruise_turn_factor), 1.0)

	# In ship space, positive yaw and roll are negative rotations about +Y and
	# +Z. Each axis is [rate, steering, highest rate, acceleration].
	var axes := [
		[turn_x, _input(pitch, -1.0), _limit(limits.max_pitch_rate) * agility, _limit(limits.pitch_acceleration)],
		[turn_y, -_input(yaw, -1.0), _limit(limits.max_yaw_rate) * agility, _limit(limits.yaw_acceleration)],
		[turn_z, -_input(roll, -1.0), _limit(limits.max_roll_rate) * agility, _limit(limits.roll_acceleration)],
	]
	var held := assist or drive_active
	var first := PackedFloat64Array()  # angles turned by half the step
	var whole := PackedFloat64Array()  # and by all of it
	var rates := PackedFloat64Array()
	for axis: Array in axes:
		first.append(_spun(axis[0], axis[1], axis[2], axis[3], held, stop_turning, dt / 2.0)[1])
		var after := _spun(axis[0], axis[1], axis[2], axis[3], held, stop_turning, dt)
		rates.append(after[0])
		whole.append(after[1])
	turn_x = rates[0]
	turn_y = rates[1]
	turn_z = rates[2]

	# Move along the heading halfway through the step, which follows a curve
	# more closely than the heading at either end.
	var before := _forward(orientation)
	var halfway := _forward(_turned(orientation, first[0], first[1], first[2], 1.0))
	orientation = _turned(orientation, whole[0], whole[1], whole[2], 1.0)
	# Near the ground, assist keeps the ship level unless the pilot steers.
	if assist and not drive_active and _input(pitch, -1.0) == 0.0 and _input(roll, -1.0) == 0.0 \
			and turn_x == 0.0 and turn_z == 0.0:
		var ground := nearest_planet(planets)
		if ground != null and height_above(ground, limits) <= _limit(limits.level_altitude):
			_level(ground, _limit(limits.level_rate) * dt)

	if assist or drive_active:
		# Fly in the turning frame, then turn the ship along with it.
		var share := 0.0 if near == null else near.corotation(x, y, z)
		_set_velocity(vx - frame[0], vy - frame[1], vz - frame[2])
		_in_ground_frame = true
		_step_assisted(_input(throttle, 0.0), vertical_input, limits, dt, cruise, planets, stations,
				before, halfway)
		_in_ground_frame = false
		if share > 0.0:
			_turn_about(near, share * near.spin_rate * dt)
			var now := _frame_velocity(near)
			_set_velocity(vx + now[0], vy + now[1], vz + now[2])
	else:
		_step_newtonian(_input(throttle, 0.0), vertical_input, limits, dt, planets, halfway)
	_settle(planets, limits, vertical_input)


# One axis of turning over t seconds: [rate at the end, angle turned]. input is
# -1 to 1, in the direction of the rate. held: the flight computer flies.
static func _spun(rate: float, input: float, top: float, acceleration: float, held: bool,
		stop: bool, t: float) -> PackedFloat64Array:
	var target := 0.0 if stop else input * top
	if acceleration == 0.0:
		return PackedFloat64Array([target, target * t])
	var strength := acceleration
	if not stop and not held:
		# The steering is a push: nothing changes when it is released.
		target = rate if input == 0.0 else signf(input) * top
		strength = acceleration * absf(input)
	var gap := target - rate
	if gap == 0.0:
		return PackedFloat64Array([rate, rate * t])
	# The rate changes for ramp seconds, then holds for the rest.
	var ramp := minf(t, absf(gap) / strength)
	var end := target
	if ramp >= t:
		var changed := rate + signf(gap) * strength * t
		end = minf(changed, target) if gap > 0.0 else maxf(changed, target)
	return PackedFloat64Array([end, (0.5 * rate + 0.5 * end) * ramp + end * (t - ramp)])


# How fast the ship is turning, in rad/s.
func turn_speed() -> float:
	return _length(turn_x, turn_y, turn_z)


# Ends any turning at once, as the ground or a dock does.
func _stop_dead() -> void:
	turn_x = 0.0
	turn_y = 0.0
	turn_z = 0.0


# The pull of all planets here, in m/s^2, as [x, y, z].
func gravity(planets: Array[Planet]) -> PackedFloat64Array:
	return _gravity_at(x, y, z, planets)


# Gravity as felt in the frame being flown in.
func _felt_gravity(planets: Array[Planet]) -> PackedFloat64Array:
	var g := gravity(planets)
	return PackedFloat64Array([g[0] - _frame_pull[0], g[1] - _frame_pull[1], g[2] - _frame_pull[2]])


# What a pilot needs to know about the reference body or, away from any, the
# one pulling hardest, or {} if none pulls: planet, gravity (m/s^2, its own),
# vertical and horizontal speed relative to its centre, spin aside (m/s, vertical
# is positive going up), and orbital, the speed of a circular orbit here.
func flight_data(planets: Array[Planet]) -> Dictionary:
	var strongest: Planet = null
	var pull := 0.0
	var reference := reference_body(planets)
	for planet in planets:
		var only: Array[Planet] = [planet]
		var g := gravity(only)
		var strength := _length(g[0], g[1], g[2])
		if planet == reference or (reference == null and strength > pull):
			strongest = planet
			pull = strength
	if strongest == null or pull == 0.0:
		return {}
	var distance := _length(x - strongest.x, y - strongest.y, z - strongest.z)
	var v := PackedFloat64Array([vx - strongest.vx, vy - strongest.vy, vz - strongest.vz])
	var vertical := 0.0
	if distance > 0.0:
		vertical = (v[0] * (x - strongest.x) + v[1] * (y - strongest.y) + v[2] * (z - strongest.z)) / distance
	return {
		"planet": strongest,
		"gravity": pull,
		"vertical": vertical,
		"horizontal": sqrt(maxf(v[0] * v[0] + v[1] * v[1] + v[2] * v[2] - vertical * vertical, 0.0)),
		"orbital": sqrt(pull * distance),
	}


# The planet whose surface is closest, or null.
func nearest_planet(planets: Array[Planet]) -> Planet:
	var nearest: Planet = null
	for planet in planets:
		if nearest == null or planet.altitude(x, y, z) < nearest.altitude(x, y, z):
			nearest = planet
	return nearest


# Height of the bottom of the landing gear above the surface.
func height_above(planet: Planet, limits: ShipLimits) -> float:
	return planet.altitude(x, y, z) - _limit(limits.ground_clearance)


# Angle between the ship's up and the planet's, in radians.
func tilt(planet: Planet) -> float:
	var n := _normal(planet)
	var up := _up(orientation)
	# Not the arc cosine, which cannot tell small angles from none.
	var across := _length(up[1] * n[2] - up[2] * n[1], up[2] * n[0] - up[0] * n[2], up[0] * n[1] - up[1] * n[0])
	return atan2(across, up[0] * n[0] + up[1] * n[1] + up[2] * n[2])


# Away from the planet's centre, as [x, y, z].
func _normal(planet: Planet) -> PackedFloat64Array:
	var nx := x - planet.x
	var ny := y - planet.y
	var nz := z - planet.z
	var distance := _length(nx, ny, nz)
	if distance == 0.0:
		return PackedFloat64Array([0.0, 1.0, 0.0])
	return PackedFloat64Array([nx / distance, ny / distance, nz / distance])


# Speed downwards (negative when climbing) and sideways over the surface.
func _surface_motion(planet: Planet) -> PackedFloat64Array:
	var n := _normal(planet)
	var ground := _ground_velocity(planet)
	var a := vx - ground[0]
	var b := vy - ground[1]
	var c := vz - ground[2]
	var radial := a * n[0] + b * n[1] + c * n[2]
	return PackedFloat64Array([-radial, _length(a - n[0] * radial, b - n[1] * radial, c - n[2] * radial)])


# The velocity of the ground below, in the terms vx, vy, vz are in right now.
func _ground_velocity(planet: Planet) -> PackedFloat64Array:
	if _in_ground_frame:
		return PackedFloat64Array([0.0, 0.0, 0.0])
	return planet.surface_velocity(x, y, z)


# Turns the ship about a body's spin axis: position, velocity and heading.
func _turn_about(planet: Planet, angle: float) -> void:
	if angle == 0.0:
		return
	var at := planet.turned(x - planet.x, y - planet.y, z - planet.z, angle)
	var v := planet.turned(vx, vy, vz, angle)
	x = planet.x + at[0]
	y = planet.y + at[1]
	z = planet.z + at[2]
	_set_velocity(v[0], v[1], v[2])
	var axis := Vector3(planet.axis_x, planet.axis_y, planet.axis_z).normalized()
	orientation = (Quaternion(axis, angle) * orientation).normalized()


# A landed ship goes round with the ground it stands on.
func _ride(planet: Planet, dt: float) -> void:
	_set_velocity(0.0, 0.0, 0.0)
	# Far from the system's centre, positions are only exact to a fraction of a
	# millimetre, and a slow spin's tiny turns would be lost, then jump. So the
	# place on the body is kept apart, and renewed if the ship was moved.
	var here := PackedFloat64Array([x - planet.x, y - planet.y, z - planet.z])
	if _stand.is_empty() or _length(here[0] - _stand[0], here[1] - _stand[1], here[2] - _stand[2]) > 0.01:
		_stand = here
	_turn_about(planet, planet.spin_rate * dt)
	_stand = planet.turned(_stand[0], _stand[1], _stand[2], planet.spin_rate * dt)
	x = planet.x + _stand[0]
	y = planet.y + _stand[1]
	z = planet.z + _stand[2]
	var ground := planet.surface_velocity(x, y, z)
	_set_velocity(ground[0], ground[1], ground[2])


func _contact_fault(planet: Planet, limits: ShipLimits) -> Fault:
	var motion := _surface_motion(planet)
	if motion[0] > _limit(limits.touchdown_speed):
		return Fault.TOO_FAST
	if motion[1] > _limit(limits.touchdown_drift):
		return Fault.SLIDING
	if tilt(planet) > _limit(limits.touchdown_tilt):
		return Fault.TILTED
	return Fault.NONE


# Called on reaching the ground outside cruise. A good contact keeps the speed
# along the surface; a bad one stops the ship on the ground and is remembered.
# No damage.
func _touch_ground(planet: Planet, limits: ShipLimits) -> void:
	var fault := _contact_fault(planet, limits)
	if fault == Fault.NONE:
		_remove_inward_velocity(planet)
		return
	if landing_fault == Fault.NONE:
		_stop_dead()  # only on arrival, so that a tilted ship can still be turned
	# Resting tilted must not hide why the arrival was bad.
	if landing_fault == Fault.NONE or fault != Fault.TILTED:
		landing_fault = fault
	var ground := _ground_velocity(planet)
	_set_velocity(ground[0], ground[1], ground[2])


# Lands the ship if it rests on the ground, slow and level enough.
func _settle(planets: Array[Planet], limits: ShipLimits, vertical_input: float) -> void:
	var planet := nearest_planet(planets)
	if drive_active:
		landing_fault = Fault.NONE
		return
	if planet == null:
		return
	var height := height_above(planet, limits)
	if height > 1.0:
		landing_fault = Fault.NONE
	if height > GROUND_TOLERANCE or vertical_input > 0.0 or _surface_motion(planet)[0] < -0.01:
		return
	# Not where no engine could lift it off again (the sun): cruise must stay usable.
	if planet.surface_gravity > maxf(_limit(limits.acceleration), _limit(limits.lift_acceleration)):
		return
	if _contact_fault(planet, limits) == Fault.NONE:
		if landing_fault == Fault.TILTED:
			landing_fault = Fault.NONE  # no longer true; the others describe the arrival
		landed_on = planet
		_stop_dead()
		var ground := _ground_velocity(planet)
		_set_velocity(ground[0], ground[1], ground[2])


# Turns the ship's up towards the planet's, by at most max_angle.
func _level(planet: Planet, max_angle: float) -> void:
	var n := _normal(planet)
	var up := orientation * Vector3.UP
	var target := Vector3(n[0], n[1], n[2]).normalized()
	var angle := up.angle_to(target)
	if not (angle > 1e-5 and max_angle > 0.0):
		return
	var axis := up.cross(target)
	if axis.length() < 1e-6:
		axis = orientation * Vector3.FORWARD  # upside down: roll over
	orientation = (Quaternion(axis.normalized(), minf(angle, max_angle)) * orientation).normalized()


func _step_assisted(throttle: float, vertical_input: float, limits: ShipLimits, dt: float, cruise: bool,
		planets: Array[Planet], stations: Array[Station],
		before: PackedFloat64Array, halfway: PackedFloat64Array) -> void:
	var max_speed := _limit(limits.max_speed)
	var speed_before := speed
	# Split the velocity into speed along the nose and drift across it.
	var along := vx * before[0] + vy * before[1] + vz * before[2]
	var drift_x := vx - before[0] * along
	var drift_y := vy - before[1] * along
	var drift_z := vz - before[2] * along
	var drift := _length(drift_x, drift_y, drift_z)
	if not (drift > 1e-9 * maxf(absf(along), 1.0)):
		drift_x = 0.0
		drift_y = 0.0
		drift_z = 0.0
		drift = 0.0

	var target := throttle * max_speed
	var acceleration := _limit(limits.acceleration)
	if cruise:
		target = throttle * maxf(_limit(limits.cruise_speed), max_speed)
	elif drive_active:
		# Slow to normal top speed first; normal braking takes over from there.
		target = max_speed
	if drive_active:
		var cap := _speed_cap(limits, planets, stations)
		target = minf(target, cap)
		# Not near a planet or station, where the cap keeps speeds normal.
		if speed > max_speed * (1.0 + 1e-9) or target > max_speed:
			acceleration = maxf(_limit(limits.cruise_acceleration), acceleration)
		along = minf(along, cap)

	var start := along
	var gap := target - start
	# The speed changes for ramp seconds, then holds for the rest of the step.
	var ramp := 0.0
	if gap != 0.0:
		ramp = minf(dt, absf(gap) / acceleration) if acceleration > 0.0 else dt
		along = target
		if ramp >= dt:
			# Rounding must not carry the speed past the target.
			var changed := start + signf(gap) * acceleration * dt
			along = minf(changed, target) if gap > 0.0 else maxf(changed, target)
	# Halved before adding, so that two huge speeds cannot overflow.
	var distance := (0.5 * start + 0.5 * along) * ramp + along * (dt - ramp)

	# The engines move the drift towards what the vertical thrusters ask for
	# (usually none) as fast as they can.
	var climb := 0.0 if drive_active else _climb_speed(vertical_input, limits, planets)
	var up := _up(orientation)
	var wanted_x := up[0] * climb
	var wanted_y := up[1] * climb
	var wanted_z := up[2] * climb
	var off_x := drift_x - wanted_x
	var off_y := drift_y - wanted_y
	var off_z := drift_z - wanted_z
	var off := _length(off_x, off_y, off_z)
	var kept := maxf(off - acceleration * dt, 0.0) / off if off > 0.0 else 0.0
	var new_drift_x := wanted_x + off_x * kept
	var new_drift_y := wanted_y + off_y * kept
	var new_drift_z := wanted_z + off_z * kept
	# They cancel gravity too, unless it is stronger than they are.
	if not drive_active:
		var g := _felt_gravity(planets)
		var pull := _length(g[0], g[1], g[2])
		if pull > acceleration:
			var excess := (1.0 - acceleration / pull) * dt
			new_drift_x += g[0] * excess
			new_drift_y += g[1] * excess
			new_drift_z += g[2] * excess

	var forward := _forward(orientation)
	var floor_planet := _move(
			halfway[0] * distance + (drift_x + new_drift_x) * 0.5 * dt,
			halfway[1] * distance + (drift_y + new_drift_y) * 0.5 * dt,
			halfway[2] * distance + (drift_z + new_drift_z) * 0.5 * dt,
			limits, planets)
	_set_velocity(forward[0] * along + new_drift_x, forward[1] * along + new_drift_y,
			forward[2] * along + new_drift_z)
	if floor_planet != null and not drive_active:
		_touch_ground(floor_planet, limits)
	elif floor_planet != null:
		_remove_inward_velocity(floor_planet)
		# Sliding with the nose down must not beat the throttle: the speed stays
		# at the target, or comes down to it at the engines' rate.
		var limit := maxf(target, speed_before - acceleration * dt)
		var now := speed
		if now > limit:
			_set_velocity(vx * limit / now, vy * limit / now, vz * limit / now)


# Velocity Verlet: keeps the energy of an orbit steady over many revolutions.
func _step_newtonian(throttle: float, vertical_input: float, limits: ShipLimits, dt: float,
		planets: Array[Planet], nose: PackedFloat64Array) -> void:
	var thrust := throttle * _limit(limits.acceleration)
	var up := _up(orientation)
	var lift := vertical_input * _limit(limits.lift_acceleration)
	var engine_x := nose[0] * thrust + up[0] * lift
	var engine_y := nose[1] * thrust + up[1] * lift
	var engine_z := nose[2] * thrust + up[2] * lift
	var g := _felt_gravity(planets)
	var ax := g[0] + engine_x
	var ay := g[1] + engine_y
	var az := g[2] + engine_z
	var floor_planet := _move(vx * dt + 0.5 * ax * dt * dt, vy * dt + 0.5 * ay * dt * dt,
			vz * dt + 0.5 * az * dt * dt, limits, planets)
	var after := _felt_gravity(planets)
	_set_velocity(
			vx + 0.5 * (ax + after[0] + engine_x) * dt,
			vy + 0.5 * (ay + after[1] + engine_y) * dt,
			vz + 0.5 * (az + after[2] + engine_z) * dt)
	_apply_drag(planets, dt)
	if floor_planet != null:
		_touch_ground(floor_planet, limits)


# Air slows the ship by drag x density x (speed through it)^2. It moves and
# spins with its planet. Assist and cruise hold their speed against it, so only
# unassisted flight calls this.
func _apply_drag(planets: Array[Planet], dt: float) -> void:
	for planet in planets:
		var resistance := planet.drag * planet.air_density(x, y, z)
		if resistance <= 0.0:
			continue
		var air := planet.surface_velocity(x, y, z)
		var a := vx - air[0]
		var b := vy - air[1]
		var c := vz - air[2]
		# This form can slow the ship but never turn it around, however long dt is.
		var kept := 1.0 / (1.0 + resistance * _length(a, b, c) * dt)
		_set_velocity(air[0] + a * kept, air[1] + b * kept, air[2] + c * kept)


# The assisted vertical speed asked for. Descending slows down near the ground.
func _climb_speed(vertical_input: float, limits: ShipLimits, planets: Array[Planet]) -> float:
	var climb := vertical_input * _limit(limits.lift_speed)
	var planet := nearest_planet(planets)
	var rate := _limit(limits.descent_rate)
	if climb >= 0.0 or planet == null or rate == 0.0:
		return climb
	return maxf(climb, -maxf(_limit(limits.settle_speed), height_above(planet, limits) * rate))


# Moves by (dx, dy, dz) without going below the floor: the ground, or in cruise
# min_altitude (or the present altitude, if already lower). On reaching it, the
# rest of the move slides along it. Returns the planet touched, or null.
func _move(dx: float, dy: float, dz: float, limits: ShipLimits, planets: Array[Planet]) -> Planet:
	# Finite inputs can still overflow; never store an unusable position.
	if not (is_finite(x + dx) and is_finite(y + dy) and is_finite(z + dz)):
		return null
	# Check the whole path, not only where it ends, so that a fast ship cannot
	# jump through a planet.
	var fraction := 1.0
	var touched: Planet = null
	for planet in planets:
		var lowest := _limit(limits.ground_clearance)
		if drive_active:
			lowest = clampf(planet.altitude(x, y, z), lowest, maxf(lowest, _limit(limits.min_altitude)))
		var sphere := planet.radius + lowest
		var free := _free_fraction(planet, sphere, dx, dy, dz)
		if free < fraction:
			fraction = free
			touched = planet
	x += dx * fraction
	y += dy * fraction
	z += dz * fraction
	if touched != null:
		# A straight move along the surface leads away from the planet, so this
		# cannot go through it.
		var rest := _without_inward(touched, dx * (1.0 - fraction), dy * (1.0 - fraction),
				dz * (1.0 - fraction))
		x += rest[0]
		y += rest[1]
		z += rest[2]
	return touched


# The vector (a, b, c) without its part pointing from the ship into the planet.
func _without_inward(planet: Planet, a: float, b: float, c: float) -> PackedFloat64Array:
	var nx := x - planet.x
	var ny := y - planet.y
	var nz := z - planet.z
	var distance := _length(nx, ny, nz)
	if distance == 0.0:
		return PackedFloat64Array([0.0, 0.0, 0.0])
	nx /= distance
	ny /= distance
	nz /= distance
	var inward := minf(a * nx + b * ny + c * nz, 0.0)
	return PackedFloat64Array([a - nx * inward, b - ny * inward, c - nz * inward])


# A head-on arrival stops the ship; a shallow one keeps its sideways speed.
func _remove_inward_velocity(planet: Planet) -> void:
	var kept := _without_inward(planet, vx, vy, vz)
	_set_velocity(kept[0], kept[1], kept[2])


func _set_velocity(new_x: float, new_y: float, new_z: float) -> void:
	if is_finite(new_x) and is_finite(new_y) and is_finite(new_z):
		vx = new_x
		vy = new_y
		vz = new_z


# Highest cruise speed allowed here. Never below max_speed. Without planets or
# stations there is no cap.
func _speed_cap(limits: ShipLimits, planets: Array[Planet], stations: Array[Station]) -> float:
	var room := INF  # distance left before the nearest thing to slow down for
	for planet in planets:
		room = minf(room, planet.altitude(x, y, z) - _limit(limits.min_altitude))
	for station in stations:
		room = minf(room, station.distance(x, y, z))
	if room == INF:
		return INF
	return maxf(_limit(limits.max_speed), maxf(room, 0.0) * _limit(limits.approach_rate))


# How much of the move (dx, dy, dz) can be made before entering the sphere of
# the given radius around the planet: 0 to 1.
func _free_fraction(planet: Planet, sphere: float, dx: float, dy: float, dz: float) -> float:
	var mx := x - planet.x
	var my := y - planet.y
	var mz := z - planet.z
	var length := _length(dx, dy, dz)
	if length == 0.0:
		return 1.0  # not moving
	var b := mx * (dx / length) + my * (dy / length) + mz * (dz / length)
	if b >= 0.0:
		return 1.0  # moving away: always allowed
	var c := mx * mx + my * my + mz * mz - sphere * sphere
	if c <= 0.0:
		return 0.0  # already at the limit and heading further in
	var discriminant := b * b - c
	if discriminant <= 0.0:
		return 1.0  # passes by
	# Distance to the sphere. Same as -b - sqrt(discriminant), but without
	# losing precision.
	return minf(c / (-b + sqrt(discriminant)) / length, 1.0)


# The first station close enough, while slow enough, to dock at now, or null.
func dockable_station(stations: Array[Station]) -> Station:
	if docked_at == null:
		for station in stations:
			var body := station.body
			var past := speed if body == null else _length(vx - body.vx, vy - body.vy, vz - body.vz)
			if station.can_dock(x, y, z, past):
				return station
	return null


# Docks if a station allows it, which stops the ship beside it. Returns whether
# it did.
func dock(stations: Array[Station]) -> bool:
	var station := dockable_station(stations)
	if station == null:
		return false
	docked_at = station
	_stop_dead()
	_kick = PackedFloat64Array([0.0, 0.0, 0.0])  # the dock takes it
	landed_on = null
	drive_active = false
	if station.body == null:
		_set_velocity(0.0, 0.0, 0.0)
	else:
		_set_velocity(station.body.vx, station.body.vy, station.body.vz)
	return true


func undock() -> void:
	docked_at = null


static func _input(value: float, low: float) -> float:
	return 0.0 if is_nan(value) else clampf(value, low, 1.0)


static func _limit(value: float) -> float:
	return value if is_finite(value) and value > 0.0 else 0.0


# Length of a vector, scaled first so that squaring cannot overflow.
static func _length(a: float, b: float, c: float) -> float:
	var largest := maxf(absf(a), maxf(absf(b), absf(c)))
	if largest == 0.0:
		return 0.0
	return largest * sqrt(pow(a / largest, 2) + pow(b / largest, 2) + pow(c / largest, 2))


# The nose direction as [x, y, z], brought to unit length in double precision so
# that rounding in the quaternion cannot change the speed.
static func _forward(q: Quaternion) -> PackedFloat64Array:
	var nose := q * Vector3.FORWARD
	var length := _length(nose.x, nose.y, nose.z)
	return PackedFloat64Array([nose.x / length, nose.y / length, nose.z / length])


# The ship's up as [x, y, z], at unit length in double precision.
static func _up(q: Quaternion) -> PackedFloat64Array:
	var up := q * Vector3.UP
	var length := _length(up.x, up.y, up.z)
	return PackedFloat64Array([up.x / length, up.y / length, up.z / length])


# The pull of all planets at a point, as [x, y, z].
static func gravity_at(px: float, py: float, pz: float, planets: Array[Planet]) -> PackedFloat64Array:
	return _gravity_at(px, py, pz, planets)


# Inverse square of the distance outside a planet. Inside it, the pull falls
# off evenly to zero at the centre.
static func _gravity_at(px: float, py: float, pz: float, planets: Array[Planet]) -> PackedFloat64Array:
	var total := PackedFloat64Array([0.0, 0.0, 0.0])
	for planet in planets:
		var dx := planet.x - px
		var dy := planet.y - py
		var dz := planet.z - pz
		var distance := _length(dx, dy, dz)
		if distance == 0.0 or planet.radius <= 0.0:
			continue
		var ratio := planet.radius / distance
		var strength := _limit(planet.surface_gravity) * (ratio * ratio if ratio < 1.0 else 1.0 / ratio)
		total[0] += dx / distance * strength
		total[1] += dy / distance * strength
		total[2] += dz / distance * strength
	return total


# Turns an orientation by an angular velocity (rad/s, ship space) over dt.
static func _turned(from: Quaternion, rate_x: float, rate_y: float, rate_z: float, dt: float) -> Quaternion:
	var magnitude := _length(rate_x, rate_y, rate_z)
	var angle := magnitude * dt
	if not (angle > 0.0) or not is_finite(angle):
		return from
	var axis := Vector3(rate_x / magnitude, rate_y / magnitude, rate_z / magnitude).normalized()
	# A quaternion repeats every two turns. Wrapping keeps huge angles in range.
	var delta := Quaternion(axis, fmod(angle, 2.0 * TAU))
	# delta is on the right because the rate is expressed in ship space.
	# Repeated multiplication drifts away from unit length, so normalize.
	return (from * delta).normalized()


# Rough time to reach min_altitude cruising straight at a planet, holding the
# current speed until the altitude cap slows the ship down. INF if stopped.
static func seconds_to_arrive(altitude: float, current_speed: float, limits: ShipLimits) -> float:
	var room := maxf(altitude - _limit(limits.min_altitude), 0.0)
	if current_speed <= 0.0:
		return INF
	var max_speed := _limit(limits.max_speed)
	var rate := _limit(limits.approach_rate)
	if rate == 0.0 or max_speed == 0.0 or current_speed <= max_speed:
		return room / current_speed
	var seconds := 0.0
	var capped_from := current_speed / rate  # room where slowing starts
	var capped_to := max_speed / rate        # room where normal speed is reached
	if room > capped_from:
		seconds += (room - capped_from) / current_speed
		room = capped_from
	if room > capped_to:
		# Speed is proportional to room here, so room shrinks exponentially.
		seconds += log(room / capped_to) / rate
		room = capped_to
	return seconds + room / max_speed

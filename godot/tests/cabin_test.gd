# Inside the ship with the gravity generator off. Run headless:
# godot --headless --path godot --script res://tests/cabin_test.gd
extends SceneTree

const Bodies := preload("res://core/bodies.gd")
const Ship := preload("res://core/ship.gd")
const ShipLimits := preload("res://core/ship_limits.gd")
const Planet := preload("res://core/planet.gd")
const PlanetList := preload("res://core/planet_list.gd")
const Cabin := preload("res://core/cabin.gd")
const Station := preload("res://core/station.gd")
const ObjectKind := preload("res://core/object_kind.gd")
const ErrorCounter := preload("res://tests/error_counter.gd")

const DT := 1.0 / 60.0

var _failures := 0
var _errors := ErrorCounter.new()
var _planets: Array[Planet] = []


func _initialize() -> void:
	OS.add_logger(_errors)
	for test: Callable in [_test_generator, _test_orbit, _test_far_from_planets, _test_engines,
			_test_ground, _test_hover, _test_turning, _test_cruise, _test_floating,
			_test_docked, _test_caps]:
		_planets = PlanetList.load_file("res://data/planets.json")
		if not test.call():
			_check(false, "%s did not finish" % test.get_method())
		if _errors.count > 0 or _errors.script_count > 0:
			break
	_check(_errors.count == 0 and _errors.script_count == 0,
			"%d engine error(s), %d script error(s)" % [_errors.count, _errors.script_count])
	print("OK" if _failures == 0 else "FAIL: %d check(s)" % _failures)
	quit(0 if _failures == 0 else 1)


func _check(passed: bool, what: String) -> void:
	if not passed:
		_failures += 1
		print("FAIL ", what)


func _limits() -> ShipLimits:
	var limits := ShipLimits.new(100.0, 25.0, 1.2, 0.8, 2.0)
	limits.pitch_acceleration = 2.4
	limits.yaw_acceleration = 1.6
	limits.roll_acceleration = 4.0
	limits.cruise_speed = 500000.0
	limits.cruise_acceleration = 50000.0
	limits.lift_speed = 20.0
	limits.lift_acceleration = 15.0
	limits.ground_clearance = 4.0
	return limits


# Above the top of a planet, at rest relative to its centre.
func _above(planet: Planet, height: float) -> Ship:
	var ship := Ship.new()
	ship.x = planet.x
	ship.y = planet.y + planet.radius + height
	ship.z = planet.z
	ship.vx = planet.vx
	ship.vy = planet.vy
	ship.vz = planet.vz
	return ship


func _in_orbit(planet: Planet, height: float) -> Ship:
	var ship := _above(planet, height)
	ship.vx += sqrt(planet.surface_gravity * planet.radius * planet.radius / (planet.radius + height))
	return ship


# Steps the ship, then the planets, as the game does.
func _fly(ship: Ship, seconds: float, throttle := 0.0, assist := false, cruise := false,
		lift := 0.0, roll := 0.0) -> void:
	var none: Array[RefCounted] = []
	for i in roundi(seconds / DT):
		ship.step(throttle, 0.0, 0.0, roll, _limits(), DT, cruise, _planets, [], assist, lift)
		Bodies.advance(_planets, DT)


func _felt(ship: Ship, at := Vector3.ZERO, velocity := Vector3.ZERO) -> Vector3:
	var cabin := Cabin.new()
	cabin.generator = false
	return cabin.acceleration(ship, _planets, at, velocity)


func _test_generator() -> bool:
	var ship := _above(_planets[1], 5000.0)
	_fly(ship, 0.1, 1.0)
	var cabin := Cabin.new()
	_check(cabin.acceleration(ship, _planets, Vector3(1, 0, 2), Vector3(3, 0, 0)) == Vector3(0, -9.8, 0),
			"the generator holds everything to the floor")
	_check(is_equal_approx(cabin.weight(ship, _planets), 1.0), "one g")
	return true


# Falling freely, with gravity far from zero: nothing is felt but the tides.
func _test_orbit() -> bool:
	var cradle := _planets[1]
	var ship := _in_orbit(cradle, 15000.0)
	_fly(ship, 30.0)
	var g := ship.gravity(_planets)
	_check(Vector3(g[0], g[1], g[2]).length() > 6.0, "gravity is still strong up there")
	_check(_felt(ship).length() < 1e-5, "yet nothing is felt at the centre: %s" % _felt(ship))
	# Towards and away from the planet: pulled apart. Across: pushed together.
	var up := Vector3(ship.x - cradle.x, ship.y - cradle.y, ship.z - cradle.z).normalized()
	var distance := cradle.altitude(ship.x, ship.y, ship.z) + cradle.radius
	var rate := cradle.surface_gravity * pow(cradle.radius / distance, 2) / distance
	var local_up := ship.orientation.inverse() * up
	var along := _felt(ship, local_up * 2.0)
	_check(absf(along.dot(local_up) - 4.0 * rate) < 0.05 * rate, "tide outwards: %s" % along)
	var side := local_up.cross(Vector3.RIGHT if absf(local_up.x) < 0.9 else Vector3.BACK).normalized()
	var across := _felt(ship, side * 2.0)
	_check(absf(across.dot(side) + 2.0 * rate) < 0.05 * rate, "tide inwards: %s" % across)
	return true


func _test_far_from_planets() -> bool:
	var ship := _above(_planets[1], 5.0e6)  # in no planet's influence
	ship.vx = 100.0
	_fly(ship, 5.0)
	_check(_felt(ship).length() < 1e-5, "coasting round the sun: %s" % _felt(ship))
	return true


func _test_engines() -> bool:
	var ship := _in_orbit(_planets[1], 15000.0)
	_fly(ship, 1.0, 1.0)
	var felt := _felt(ship)
	_check(felt.distance_to(Vector3(0, 0, 25)) < 0.05, "full thrust throws things back: %s" % felt)
	_fly(ship, 1.0, 0.5)
	_check(_felt(ship).distance_to(Vector3(0, 0, 12.5)) < 0.05, "half as hard: %s" % _felt(ship))
	_fly(ship, 1.0, 0.0, false, false, 1.0)
	_check(_felt(ship).distance_to(Vector3(0, -15, 0)) < 0.05, "lifting: to the floor, %s" % _felt(ship))
	_fly(ship, 1.0)
	_check(_felt(ship).length() < 1e-5, "engines off, floating again: %s" % _felt(ship))
	return true


func _test_ground() -> bool:
	for case: Array in [[1, 9.8], [3, 1.6]]:
		var planet := _planets[case[0]]
		var ship := _above(planet, 4.0)
		ship.match_reference(_planets)
		_fly(ship, 2.0, 0.0, true)
		_check(ship.landed_on == planet, "landed on %s" % planet.name)
		# Less than its gravity by what going round with the ground takes.
		var round_with := planet.spin_rate * planet.spin_rate * planet.radius
		var felt := _felt(ship)
		_check(felt.y < 0.0 and absf(felt.length() - (case[1] - round_with)) < 0.03,
				"weight on %s: %s, spin takes %f" % [planet.name, felt, round_with])
	return true


func _test_hover() -> bool:
	var ship := _above(_planets[1], 500.0)
	ship.match_reference(_planets)
	_fly(ship, 3.0, 0.0, true)
	var felt := _felt(ship)
	_check(felt.y < -9.0 and felt.y > -9.9, "held up by the engines: %s" % felt)
	return true


func _test_turning() -> bool:
	var ship := _above(_planets[1], 5.0e6)
	ship.turn_z = 1.0  # rolling, coasting
	_fly(ship, 0.5)
	var at := Vector3(1.5, 0, 0)
	var felt := _felt(ship, at)
	_check(felt.distance_to(Vector3(1.5, 0, 0)) < 1e-3, "flung outwards: %s" % felt)
	var moving := _felt(ship, Vector3.ZERO, Vector3(1, 0, 0))
	_check(moving.distance_to(Vector3(0, -2, 0)) < 1e-3, "a moving thing curves: %s" % moving)
	# Spinning up: things seem to be left behind.
	_fly(ship, DT, 0.0, false, false, 0.0, -1.0)
	_check(ship.spin_up.z > 3.9, "the turn rate changes: %s" % ship.spin_up)
	_check(_felt(ship, at).y < -5.0, "left behind: %s" % _felt(ship, at))
	return true


func _test_cruise() -> bool:
	var ship := _above(_planets[1], 50000.0)
	_fly(ship, 2.0, 1.0, true, true)
	_check(ship.drive_active and _felt(ship, Vector3(0, 0, 3)).length() < 1e-9,
			"the cruise drive is not felt: %s" % _felt(ship))
	return true


func _test_floating() -> bool:
	var still := Vector3.ZERO
	var velocity := still
	for i in 120:
		velocity = Cabin.push_off(velocity, Vector3(1, 0, 0), false, DT)
	_check(velocity.distance_to(Vector3(Cabin.FLOAT_SPEED, 0, 0)) < 1e-3, "pushes off: %s" % velocity)
	_check(Cabin.push_off(velocity, still, false, DT) == velocity, "drifts on")
	var other := Cabin.push_off(velocity, Vector3(0, 1, 0), false, DT)
	_check(other.x == velocity.x and other.y > 0.0, "pushing up keeps the drift: %s" % other)
	var fast := Vector3(5, 0, 0)
	_check(Cabin.push_off(fast, Vector3(1, 0, 0), false, DT) == fast, "no braking by pushing on")
	for i in 120:
		velocity = Cabin.push_off(velocity, still, true, DT)
	_check(velocity == still, "holding on stops")
	# Momentum is kept in a bump.
	var impulse := ObjectKind.bump_impulse(1.0, 10.0)
	_check(is_equal_approx(impulse / 10.0 + impulse / ObjectKind.PLAYER_MASS, 1.0), "bump: %f" % impulse)
	return true


# Held still by a dock, one feels the gravity it holds against.
func _test_docked() -> bool:
	var cradle := _planets[1]
	for with_body: bool in [false, true]:
		var ship := _above(cradle, 20000.0)
		var station := Station.new()
		station.x = ship.x
		station.y = ship.y
		station.z = ship.z
		if with_body:
			station.body = cradle
		ship.docked_at = station
		_fly(ship, 0.5)
		var expected := cradle.surface_gravity * pow(cradle.radius / (cradle.radius + 20000.0), 2)
		var felt := _felt(ship)
		# A station fixed in space also holds against the sun, about 0.1 more or less.
		_check(felt.y < 0.0 and absf(felt.length() - expected) < (0.02 if with_body else 0.12),
				"docked, with body %s: %s, expected %f" % [with_body, felt, expected])
	return true


func _test_caps() -> bool:
	var ship := _above(_planets[1], 5.0e6)
	ship.vx = 3000.0
	_fly(ship, DT, 0.0, true)  # assist stops it far harder than anyone could take
	_check(_felt(ship).length() < Ship.MOST_PUSH + 0.01, "the push is capped: %s" % _felt(ship))
	ship.turn_z = 100.0
	_fly(ship, DT, 0.0, true)
	_check(ship.spin_up.length() <= Ship.MOST_SPIN_UP + 0.01, "so is the spin: %s" % ship.spin_up)
	# Swimming: feeble, and nothing to hold.
	var swum := Cabin.push_off(Vector3.ZERO, Vector3(1, 0, 0), true, 1.0, false)
	_check(is_equal_approx(swum.x, Cabin.SWIM), "swims: %s" % swum)
	return true


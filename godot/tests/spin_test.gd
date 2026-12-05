# Tests for spinning bodies: the ground, the air and the ships near them.
# Run: godot --headless --path godot --script res://tests/spin_test.gd
extends SceneTree

const Bodies := preload("res://core/bodies.gd")
const Ship := preload("res://core/ship.gd")
const ShipLimits := preload("res://core/ship_limits.gd")
const Planet := preload("res://core/planet.gd")
const PlanetList := preload("res://core/planet_list.gd")
const OrbitGuide := preload("res://core/orbit_guide.gd")
const ErrorCounter := preload("res://tests/error_counter.gd")

const DT := 1.0 / 60.0
const RADIUS := 100000.0
const PERIOD := 3600.0

var _failures := 0
var _errors := ErrorCounter.new()
var _limits := ShipLimits.new(100.0, 25.0, 1.2, 0.8, 2.0)
# Spinning like Cradle: up is +Y at the start, and the ground moves towards -Z.
var _planet: Planet


func _initialize() -> void:
	OS.add_logger(_errors)
	_limits.ground_clearance = 4.0
	_limits.lift_speed = 20.0
	_limits.lift_acceleration = 15.0
	_limits.descent_rate = 0.25
	_limits.level_altitude = 100.0
	for test: Callable in [_test_ground_velocity, _test_turned, _test_game_data, _test_hover,
			_test_flying_over_the_ground, _test_fading, _test_assist_off_keeps_momentum,
			_test_landed, _test_landing_unassisted, _test_hard_landing, _test_air_turns,
			_test_cruise_winds_down, _test_moon, _test_eastward, _test_axis,
			_test_launch_east_and_west, _test_bad_data]:
		_planet = Planet.new("p", 0, 0, 0, RADIUS, 9.8)
		_planet.set_spin(PERIOD, -1, 0, 0)
		if not test.call():
			_check(false, "%s did not finish" % test.get_method())
		if _errors.count > 0 or _errors.script_count > 0:
			break
	_check(_errors.count == 0 and _errors.script_count == 0,
			"%d engine error(s), %d script error(s)" % [_errors.count, _errors.script_count])
	print("PASS: spin tests" if _failures == 0 else "FAIL: %d check(s)" % _failures)
	quit(0 if _failures == 0 else 1)


func _check(passed: bool, what: String) -> void:
	if not passed:
		printerr("FAIL ", what)
		_failures += 1


func _planets() -> Array[Planet]:
	return [_planet]


# At rest over the ground at the start point, nose east.
func _ship(altitude: float) -> Ship:
	var ship := Ship.new()
	ship.y = RADIUS + altitude
	ship.match_reference(_planets())
	return ship


func _tick(ship: Ship, throttle := 0.0, assist := true, lift := 0.0, pitch := 0.0,
		stop := false) -> void:
	ship.step(throttle, pitch, 0, 0, _limits, DT, false, _planets(), [], assist, lift, stop)
	Bodies.advance(_planets(), DT)


func _fly(ship: Ship, seconds: float, throttle := 0.0, assist := true, lift := 0.0) -> void:
	for i in roundi(seconds / DT):
		_tick(ship, throttle, assist, lift)


# The ship's position in coordinates that turn with the planet.
func _spot(ship: Ship) -> Array[float]:
	var own := _planet.turned(ship.x, ship.y, ship.z, -_planet.spin_angle)
	return [own[0], own[1], own[2]]


func _apart(a: Array[float], b: Array[float]) -> float:
	return sqrt(pow(a[0] - b[0], 2) + pow(a[1] - b[1], 2) + pow(a[2] - b[2], 2))


func _test_ground_velocity() -> bool:
	var v := _planet.surface_velocity(0, RADIUS, 0)
	_check(absf(v[2] + TAU * RADIUS / PERIOD) < 1e-9 and v[0] == 0.0 and v[1] == 0.0,
			"east is -Z at the start: %s" % v)
	var pole := _planet.surface_velocity(RADIUS, 0, 0)
	_check(pole[0] == 0.0 and pole[1] == 0.0 and pole[2] == 0.0, "nothing at a pole")
	Bodies.advance(_planets(), PERIOD / 4.0)
	_check(absf(_planet.spin_angle - PI / 2.0) < 1e-9, "a quarter turn in a quarter period")
	return true


func _test_turned() -> bool:
	var at := _planet.turned(0, RADIUS, 0, PI / 2.0)
	_check(absf(at[2] + RADIUS) < 1e-6 and absf(at[1]) < 1e-6, "a quarter turn carries up towards east")
	var back := _planet.turned(at[0], at[1], at[2], -PI / 2.0)
	_check(absf(back[1] - RADIUS) < 1e-6 and absf(back[2]) < 1e-6, "and back")
	return true


func _test_game_data() -> bool:
	var planets := PlanetList.load_file("res://data/planets.json")
	_check(planets[0].spin_rate == 0.0, "the sun does not spin")
	var cradle := planets[1]
	var v := cradle.surface_velocity(cradle.x, cradle.y + cradle.radius, cradle.z)
	_check(absf(v[2] + 174.53) < 0.1, "Cradle's ground moves east at 175 m/s: %s" % v)
	# The same face of Thimble towards Cradle, some time later.
	var moon := planets[3]
	var before := moon.turned(cradle.x - moon.x, cradle.y - moon.y, cradle.z - moon.z, -moon.spin_angle)
	Bodies.advance(planets, 2000.0)
	var after := moon.turned(cradle.x - moon.x, cradle.y - moon.y, cradle.z - moon.z, -moon.spin_angle)
	# Nearly: the sun pulls its orbit a little out of shape.
	var turned := Vector3(before[0], before[1], before[2]).angle_to(Vector3(after[0], after[1], after[2]))
	_check(turned < 0.02,
			"Thimble keeps its face to Cradle: %s then %s" % [before, after])
	return true


func _test_hover() -> bool:
	var ship := _ship(5000.0)
	var spot := _spot(ship)
	var start := ship.z
	_fly(ship, 120.0)
	_check(_apart(_spot(ship), spot) < 0.01, "assist hovers over one spot: %f" % _apart(_spot(ship), spot))
	_check(absf(ship.z - start) > 20000.0 and ship.relative_speed(_planets()) < 1e-6, "while it moves")
	_check(absf(ship.flight_data(_planets())["horizontal"] - TAU * 105000.0 / PERIOD) < 0.01,
			"which still counts towards an orbit")
	_check(absf((ship.orientation * Vector3.UP).angle_to(Vector3(ship.x, ship.y, ship.z).normalized())) < 0.001,
			"and the ship turns with the ground")
	return true


func _test_flying_over_the_ground() -> bool:
	var ship := _ship(2000.0)
	_fly(ship, 20.0, 1.0)
	_check(absf(ship.relative_speed(_planets()) - 100.0) < 1e-6, "top speed is over the ground")
	var nose := ship.orientation * Vector3.FORWARD
	var v := ship.relative_velocity(_planets())
	_check(Vector3(v[0], v[1], v[2]).normalized().dot(nose) > 0.999999, "where the nose points")
	return true


func _test_fading() -> bool:
	_check(_planet.corotation(0, RADIUS + 15000.0, 0) == 1.0, "fully, low down")
	_check(absf(_planet.corotation(0, RADIUS + 30000.0, 0) - 0.5) < 1e-9, "half way")
	_check(_planet.corotation(0, RADIUS + 45000.0, 0) == 0.0, "not high up")
	# Climbing through the fade, assist stays at rest in its own terms.
	var ship := _ship(19000.0)
	_fly(ship, 1200.0, 0.0, true, 1.0)
	_check(_planet.altitude(ship.x, ship.y, ship.z) > 41000.0, "climbs through: %f"
			% _planet.altitude(ship.x, ship.y, ship.z))
	var sideways: float = ship.flight_data(_planets())["horizontal"]
	_check(sideways < 1.0, "and above it stops going round: %f" % sideways)
	return true


func _test_assist_off_keeps_momentum() -> bool:
	var ship := _ship(15000.0)
	var before := [ship.vx, ship.vy, ship.vz]
	_tick(ship, 0.0, false)
	_check(ship.vz < before[2] * 0.999, "switching assist off keeps the speed gained from the ground")
	_check(absf(ship.vz - before[2]) < 1.0, "and nothing jumps: %f then %f" % [before[2], ship.vz])
	return true


func _test_landed() -> bool:
	var ship := _ship(4.0)
	_tick(ship)
	_check(ship.landed_on == _planet, "at rest on the ground is landed")
	var spot := _spot(ship)
	_fly(ship, 900.0)
	_check(_apart(_spot(ship), spot) < 0.01, "stays on its spot: %f" % _apart(_spot(ship), spot))
	_check(absf(ship.y) < RADIUS * 0.1 and ship.z < -RADIUS * 0.9, "a quarter of the way round")
	_check(ship.tilt(_planet) < 0.01 and ship.relative_speed(_planets()) < 1e-6, "upright and at rest")
	_fly(ship, 3.0, 0.0, true, 1.0)
	_check(ship.landed_on == null and ship.height_above(_planet, _limits) > 10.0, "takes off")
	_check(ship.relative_velocity(_planets())[1] * ship.y + ship.relative_velocity(_planets())[2] * ship.z > 0.0,
			"straight up from it")
	return true


func _test_landing_unassisted() -> bool:
	var ship := _ship(4.0)
	_fly(ship, 30.0, 0.0, false)
	_check(ship.landed_on == _planet and ship.landing_fault == Ship.Fault.NONE,
			"unassisted, moving with the ground counts as at rest")
	var still := Ship.new()  # not moving round, so the ground rushes past
	still.y = RADIUS + 4.5
	_fly(still, 1.0, 0.0, false)
	_check(still.landing_fault == Ship.Fault.SLIDING, "not going round is sliding: %d" % still.landing_fault)
	_check(still.relative_speed(_planets()) < 0.5, "and ends moving with the ground")
	return true


func _test_hard_landing() -> bool:
	var ship := _ship(100.0)
	_fly(ship, 20.0, 0.0, false)
	_check(ship.landing_fault == Ship.Fault.TOO_FAST, "a fall is too fast, as before: %d" % ship.landing_fault)
	_check(ship.relative_speed(_planets()) < 0.5, "and stops on the turning ground")
	return true


func _test_air_turns() -> bool:
	_planet.set_atmosphere(12000.0, 130.0)
	var still := Ship.new()
	still.y = RADIUS + 1000.0
	_tick(still, 0.0, false)
	_check(still.vz < -0.1, "moving air pushes a ship along: %f" % still.vz)
	var ship := _ship(1000.0)
	var vz := ship.vz
	_tick(ship, 0.0, false)
	_check(absf(ship.vz - vz) < 0.01, "and leaves one moving with it alone: %f" % (ship.vz - vz))
	return true


func _test_cruise_winds_down() -> bool:
	_limits.cruise_speed = 50000.0
	_limits.cruise_acceleration = 5000.0
	_limits.min_altitude = 1000.0  # without these, cruise is capped near a planet
	_limits.approach_rate = 0.5
	var ship := _ship(5000.0)
	for i in 60:
		ship.step(1, 0, 0, 0, _limits, DT, true, _planets())
		Bodies.advance(_planets(), DT)
	_check(ship.drive_active and ship.relative_speed(_planets()) > 1000.0, "cruises low over the spin")
	_fly(ship, 20.0)
	_check(not ship.drive_active and ship.relative_speed(_planets()) < 1e-6,
			"and comes to rest over the ground: %f" % ship.relative_speed(_planets()))
	return true


# The game's moon: it orbits, and turns to keep its face to Cradle.
func _test_moon() -> bool:
	var planets := PlanetList.load_file("res://data/planets.json")
	var moon := planets[3]
	var ship := Ship.new()
	ship.x = moon.x
	ship.y = moon.y
	ship.z = moon.z + moon.radius + 4.0  # on its equator
	ship.orientation = Quaternion(Vector3.RIGHT, PI / 2.0)  # up is +Z
	ship.match_reference(planets)
	var spot := moon.turned(ship.x - moon.x, ship.y - moon.y, ship.z - moon.z, -moon.spin_angle)
	for i in 36000:  # ten minutes
		ship.step(0, 0, 0, 0, _limits, DT, false, planets)
		Bodies.advance(planets, DT)
	var now := moon.turned(ship.x - moon.x, ship.y - moon.y, ship.z - moon.z, -moon.spin_angle)
	_check(ship.landed_on == moon, "landed on the moon's equator")
	_check(absf(now[0] - spot[0]) + absf(now[1] - spot[1]) + absf(now[2] - spot[2]) < 0.1,
			"and stays on its spot: %s then %s" % [spot, now])
	return true


# The guide only calls a heading east when the ship really moves that way, low down.
func _test_eastward() -> bool:
	var ship := _ship(5000.0)
	var ground := _planet.surface_velocity(ship.x, ship.y, ship.z)
	for case: Array in [[Vector3(ground[0], ground[1], ground[2]), true],
			[-Vector3(ground[0], ground[1], ground[2]), false], [Vector3(150, 0, 0), false]]:
		var velocity: Vector3 = case[0]
		ship.vx = velocity.x
		ship.vy = velocity.y
		ship.vz = velocity.z
		var data := OrbitGuide.read(ship, _planet, _limits.acceleration)
		_check(data["eastward"] == case[1], "eastward at %s: %s" % [velocity, case[1]])
	ship = _ship(50000.0)
	ground = _planet.surface_velocity(ship.x, ship.y, ship.z)
	ship.vx = ground[0]
	ship.vy = ground[1]
	ship.vz = ground[2]
	_check(not OrbitGuide.read(ship, _planet, _limits.acceleration)["eastward"], "no hint high up")
	return true


func _test_axis() -> bool:
	for axis: Array in [[1e200, 1e200, 0.0], [1e-200, 0.0, 0.0]]:
		var body := Planet.new("a", 0, 0, 0, RADIUS, 9.8)
		body.set_spin(PERIOD, axis[0], axis[1], axis[2])
		var length := sqrt(body.axis_x ** 2 + body.axis_y ** 2 + body.axis_z ** 2)
		_check(body.spin_rate > 0.0 and absf(length - 1.0) < 1e-9, "unit axis from %s" % [axis])
	for bad: Array in [[PERIOD, 0.0, 0.0, 0.0], [PERIOD, NAN, 1.0, 0.0], [1e-320, 1.0, 0.0, 0.0]]:
		var body := Planet.new("b", 0, 0, 0, RADIUS, 9.8)
		body.set_spin(bad[0], bad[1], bad[2], bad[3])
		_check(body.spin_rate == 0.0, "no spin from %s" % [bad])
	return true


# A clumsy pilot following the guide from the ground, as in atmosphere_test.
func _launch(heading: float) -> Array:
	_limits.pitch_acceleration = 2.4  # as in the game
	_limits.yaw_acceleration = 1.6
	_limits.roll_acceleration = 4.0
	_planet = Planet.new("p", 0, 0, 0, RADIUS, 9.8)
	_planet.set_spin(PERIOD, -1, 0, 0)
	_planet.set_atmosphere(12000.0, 130.0)
	var ship := _ship(4.0)
	ship.orientation = Quaternion(Vector3.UP, heading)
	var data := OrbitGuide.read(ship, _planet, _limits.acceleration)
	var seconds := 0.0
	var throttle := 0.0
	var tap := 0.0
	var thrust := 0.0  # speed bought with the main engine
	while seconds < 400.0 and not (data["in_orbit"] and data["horizontal"] >= data["needed"]):
		throttle = minf(throttle + 0.5 * DT, 1.0)
		if fmod(seconds, 0.5) < DT:
			var error: float = data["aim"] - data["pitch"]
			tap = signf(error) if absf(error) > deg_to_rad(4.0) else 0.0
		var pitch := tap if fmod(seconds, 0.5) < 0.09 else 0.0
		var stop := fmod(seconds, 0.5) >= 0.4  # then stops the turn (C)
		_tick(ship, throttle, false, 1.0 if seconds < 5.0 else 0.0, pitch, stop)
		thrust += throttle * _limits.acceleration * DT
		data = OrbitGuide.read(ship, _planet, _limits.acceleration)
		seconds += DT
	return [data["in_orbit"], seconds, thrust]


func _test_launch_east_and_west() -> bool:
	var east := _launch(0.0)
	var west := _launch(PI)
	print("launch east: %.0f s, %.0f m/s of engine; west: %.0f s, %.0f m/s" % [east[1], east[2], west[1], west[2]])
	_check(east[0] and west[0], "both reach orbit")
	_check(west[2] > east[2] + 200.0, "eastward is cheaper")
	return true


# The loader reports each bad entry with push_error, so these errors are expected.
func _test_bad_data() -> bool:
	var path := "user://bad_spin.json"
	var planet := '{"name": "p", "position": [0, 0, 0], "radius": 100, "gravity": 5%s}'
	for spin: String in [', "spin_period": 10', ', "spin_axis": [0, 1, 0]',
			', "spin_period": 0, "spin_axis": [0, 1, 0]', ', "spin_period": 10, "spin_axis": [0, 0, 0]',
			', "spin_period": 10, "spin_axis": [0, 1]', ', "tidally_locked": true',
			', "tidally_locked": 1', ', "spin_period": -10, "spin_axis": [0, 1, 0]',
			', "spin_period": 10, "spin_axis": [0, "1", 0]', ', "corotation": 5', ', "corotation": [5]',
			', "corotation": ["5", 10]', ', "corotation": [0, 10]', ', "corotation": [10, 10]']:
		var file := FileAccess.open(path, FileAccess.WRITE)
		file.store_string("[%s]" % (planet % spin))
		file.close()
		var before := _errors.count
		_check(PlanetList.load_file(path).is_empty() and _errors.count > before, "rejects " + spin)
		_errors.count = before
	# A moon too light for the whole zone where ships follow its spin.
	var parent := '{"name": "p", "position": [0, 0, 0], "radius": 100000, "gravity": 9.8}'
	var moon := '{"name": "m", "parent": "p", "orbit_distance": 600000, "orbit_angle": 0, "radius": 5000, "gravity": 1.6%s}'
	for spin: String in ["", ', "tidally_locked": true']:
		var file := FileAccess.open(path, FileAccess.WRITE)
		file.store_string("[%s, %s]" % [parent, moon % spin])
		file.close()
		var before := _errors.count
		var expected := 2 if spin.is_empty() else 1
		_check(PlanetList.load_file(path).size() == expected, "a small moon may not spin: " + spin)
		_errors.count = before
	# Locked and given a period at once.
	var large := moon.replace("5000, ", "20000, ")
	var both := large % ', "tidally_locked": true, "spin_period": 10, "spin_axis": [0, 1, 0]'
	# A moon low over its parent: fine, unless the parent spins.
	var spinning := parent.replace("9.8}", '9.8, "spin_period": 3600, "spin_axis": [0, 1, 0]}')
	var low := (moon % "").replace("600000", "150000").replace("1.6}", "9.8}")
	for case: Array in [[parent, both, 1], [parent, low, 2], [spinning, low, 1]]:
		var file := FileAccess.open(path, FileAccess.WRITE)
		file.store_string("[%s, %s]" % [case[0], case[1]])
		file.close()
		var before := _errors.count
		_check(PlanetList.load_file(path).size() == case[2], "loads %d of %s" % [case[2], case])
		_errors.count = before
	# A body's own heights replace the default ones.
	var spin_here := ', "spin_period": 3600, "spin_axis": [0, 1, 0], "corotation": [50000, 70000]}'
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string("[%s]" % parent.replace("}", spin_here))
	file.close()
	var tall := PlanetList.load_file(path)
	_check(tall.size() == 1, "its own heights load")
	if tall.size() == 1:
		for case: Array in [[40000.0, 1.0], [60000.0, 0.5], [80000.0, 0.0]]:
			var share: float = tall[0].corotation(0.0, 100000.0 + case[0], 0.0)
			_check(absf(share - case[1]) < 1e-6, "share %f at %f m" % [share, case[0]])
	# And count when placing moons: this one is now too low over its parent.
	file = FileAccess.open(path, FileAccess.WRITE)
	file.store_string("[%s, %s]" % [parent.replace("}", spin_here.replace("70000", "200000")), low])
	file.close()
	var before := _errors.count
	_check(PlanetList.load_file(path).size() == 1, "a moon inside its parent's heights")
	_errors.count = before
	DirAccess.remove_absolute(path)
	return true

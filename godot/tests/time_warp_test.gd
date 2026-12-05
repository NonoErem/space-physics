# Time warp. Run headless:
# godot --headless --path godot --script res://tests/time_warp_test.gd
extends SceneTree

const Ship := preload("res://core/ship.gd")
const ShipLimits := preload("res://core/ship_limits.gd")
const Planet := preload("res://core/planet.gd")
const PlanetList := preload("res://core/planet_list.gd")
const Station := preload("res://core/station.gd")
const TimeWarp := preload("res://core/time_warp.gd")
const Bodies := preload("res://core/bodies.gd")
const Gunnery := preload("res://core/gunnery.gd")
const ErrorCounter := preload("res://tests/error_counter.gd")

const DT := 1.0 / 60.0
const RADIUS := 100000.0
const MU := 9.8 * RADIUS * RADIUS

var _failures := 0
var _errors := ErrorCounter.new()
var _limits := ShipLimits.new(100.0, 25.0, 1.2, 0.8, 2.0)
var _docks: Array[Station] = []


func _initialize() -> void:
	OS.add_logger(_errors)
	_limits.ground_clearance = 4.0
	_limits.lift_speed = 20.0
	_limits.lift_acceleration = 15.0
	_limits.descent_rate = 0.25
	for test: Callable in [_test_blocks, _test_speeds, _test_orbit, _test_controls_drop,
			_test_approach_drops, _test_braking_room, _test_moving_planet, _test_landed, _test_docked,
			_test_bad_time, _test_powered, _test_powered_flight,
			_test_powered_air, _test_resting_speeds, _test_much_faster]:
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


func _planets() -> Array[Planet]:
	var planets: Array[Planet] = [Planet.new("p", 0, 0, 0, RADIUS, 9.8)]
	planets[0].set_spin(3600.0, 0, 1, 0)
	return planets


# In a circular orbit at the given height.
func _ship(height: float) -> Ship:
	var ship := Ship.new()
	ship.y = RADIUS + height
	ship.vx = sqrt(MU / ship.y)
	return ship


func _warping(ship: Ship, planets: Array[Planet], level: int) -> TimeWarp:
	var warp := TimeWarp.new()
	for i in level:
		_check(warp.faster(ship, planets, _limits, 0.0, false, false, false), "may speed up: %d" % warp.block)
	return warp


# Frames with the controls as given.
func _run(warp: TimeWarp, ship: Ship, planets: Array[Planet], frames: int, throttle := 0.0,
		pitch := 0.0, assist := false, lift := 0.0) -> void:
	for i in frames:
		warp.advance(ship, _limits, DT, planets, _docks, throttle, pitch, 0, 0, false, assist, lift, false)


func _test_blocks() -> bool:
	var planets := _planets()
	var ship := _ship(30000.0)
	var warp := TimeWarp.new()
	_check(warp.check(ship, planets, _limits, 0.0, false, false, false) == TimeWarp.Block.NONE, "coasting")
	_check(warp.check(ship, planets, _limits, 0.0, true, false, false) == TimeWarp.Block.CONTROLS, "steering")
	_check(warp.check(ship, planets, _limits, 0.0, false, false, true) == TimeWarp.Block.ASSIST, "assist on")
	_check(warp.check(ship, planets, _limits, 0.5, false, false, false) == TimeWarp.Block.ENGINE, "throttle")
	_check(warp.check(ship, planets, _limits, 0.0, false, true, false) == TimeWarp.Block.ENGINE, "cruise")
	ship.turn_y = 0.01
	_check(warp.check(ship, planets, _limits, 0.0, false, false, false) == TimeWarp.Block.TURNING, "turning")
	_check(not warp.faster(ship, planets, _limits, 0.0, false, false, false) and warp.factor() == 1, "stays at 1")
	ship = _ship(4000.0)
	_check(warp.check(ship, planets, _limits, 0.0, false, false, false) == TimeWarp.Block.TOO_CLOSE
			and warp.block_planet == planets[0], "low")
	ship = _ship(15000.0)
	planets[0].set_atmosphere(12000.0, 130.0)
	_check(warp.check(ship, planets, _limits, 0.0, false, false, false) == TimeWarp.Block.TOO_CLOSE, "near the air")
	ship = _ship(30000.0)
	ship.vy = -2000.0  # 13 km of room, about 7 s away
	_check(warp.check(ship, planets, _limits, 0.0, false, false, false) == TimeWarp.Block.TOO_CLOSE, "about to arrive")
	return true


func _test_speeds() -> bool:
	var planets := _planets()
	var ship := _ship(30000.0)
	var warp := _warping(ship, planets, 3)
	_check(warp.factor() == 1000, "no faster than 1000 in flight")
	warp.slower()
	_check(warp.factor() == 100, "one step down")
	for expected: int in [100, 10, 1]:
		_check(warp.factor() == expected, "factor %d" % warp.factor())
		var before := planets[0].spin_angle
		_run(warp, ship, planets, 60)
		var turned := fposmod(planets[0].spin_angle - before, TAU)
		_check(absf(turned - TAU / 3600.0 * expected) < 1e-6, "a second is %d: %f" % [expected, turned])
		warp.slower()
	warp.slower()
	_check(warp.factor() == 1, "never below 1")
	return true


# The two fastest speeds are only for a ship at rest.
func _test_resting_speeds() -> bool:
	var planets := _planets()
	var ship := _ship(30000.0)
	var warp := _warping(ship, planets, 3)
	_check(not warp.faster(ship, planets, _limits, 0.0, false, false, false)
			and warp.block == TimeWarp.Block.NOT_RESTING and warp.factor() == 1000, "coasting stops at 1000")
	ship.landed_on = planets[0]
	for i in 4:
		warp.faster(ship, planets, _limits, 0.0, false, false, true)
	_check(warp.factor() == 100000, "at rest, up to 100000: %d" % warp.factor())
	ship.landed_on = null
	_check(warp.check(ship, planets, _limits, 0.0, false, false, false, 0.0, warp.level)
			== TimeWarp.Block.NOT_RESTING, "and not once no longer at rest")
	return true


# Hours go by each second: a ship stays on its spot and the bodies end up where
# normal steps would put them.
func _test_much_faster() -> bool:
	var planets := PlanetList.load_file("res://data/planets_full.json")
	var short := PlanetList.load_file("res://data/planets_full.json")
	for index: int in [1, 3, 7, 11]:  # a spinning planet, two moons, the dwarf
		var body := planets[index]
		var ship := Ship.new()
		ship.x = body.x
		ship.y = body.y + body.radius + 4.0
		ship.z = body.z
		ship.match_reference(planets)
		var warp := TimeWarp.new()
		_run(warp, ship, planets, 120, 0.0, 0.0, true, -1.0)
		_check(ship.landed_on == body, "landed on %s" % body.name)
		var spot := body.turned(ship.x - body.x, ship.y - body.y, ship.z - body.z, -body.spin_angle)
		for i in 5:
			warp.faster(ship, planets, _limits, 0.0, false, false, true)
		var gunnery := Gunnery.new()
		gunnery.place_target(ship)
		for i in 600:
			warp.advance(ship, _limits, DT, planets, _docks, 0, 0, 0, 0, false, true, 0, false, gunnery)
		var now := body.turned(ship.x - body.x, ship.y - body.y, ship.z - body.z, -body.spin_angle)
		var off := Vector3(now[0] - spot[0], now[1] - spot[1], now[2] - spot[2]).length()
		_check(ship.landed_on == body and warp.factor() == 100000, "still on %s" % body.name)
		_check(off < 1.0 and absf(body.altitude(ship.x, ship.y, ship.z) - 4.0) < 0.05,
				"on the same spot of %s after days: %f" % [body.name, off])
		_check(gunnery.target == null, "what floats about is forgotten")
		# The body's own: its fall round others is not felt.
		var push := Vector3(ship.push_x, ship.push_y, ship.push_z)
		_check(absf(push.length() / body.surface_gravity - 1.0) < 0.02,
				"those aboard feel the weight on %s: %f" % [body.name, push.length()])
		_run(warp, ship, planets, 1, 0.0, 0.0, true, 1.0)
		_check(warp.factor() == 1, "lifting off ends it")
		planets = PlanetList.load_file("res://data/planets_full.json")
	# Ten seconds at x100000, about twelve days.
	var long := PlanetList.load_file("res://data/planets_full.json")
	for i in 600:
		Bodies.advance(long, DT * 100000.0)
	for i in 4000:
		Bodies.advance(short, 250.0)
	for index: int in [3, 7, 10]:  # moons, the quickest to go wrong
		var a := long[index]
		var b := short[index]
		var about_a: Planet = a.parent
		var about_b: Planet = b.parent
		var off := Vector3((a.x - about_a.x) - (b.x - about_b.x), (a.y - about_a.y) - (b.y - about_b.y),
				(a.z - about_a.z) - (b.z - about_b.z)).length()
		_check(off < a.orbit_distance * 1e-3, "%s ends where short steps put it: %f" % [a.name, off])
	return true


# An hour and more of orbit at the highest speed stays an orbit.
func _test_orbit() -> bool:
	var planets := _planets()
	var ship := _ship(30000.0)
	var warp := _warping(ship, planets, 3)
	var low := INF
	var high := 0.0
	for i in 600:  # 10 s of frames, nearly three hours of game time
		_run(warp, ship, planets, 1)
		var height := planets[0].altitude(ship.x, ship.y, ship.z)
		low = minf(low, height)
		high = maxf(high, height)
	_check(warp.factor() == 1000, "still warping")
	_check(low > 29800.0 and high < 30200.0, "steady: %f to %f" % [low, high])
	return true


func _test_controls_drop() -> bool:
	for case: Array in [[0.5, 0.0, false], [0.0, 1.0, false], [0.0, 0.0, true]]:
		var planets := _planets()
		var ship := _ship(30000.0)
		var warp := _warping(ship, planets, 3)
		var before := planets[0].spin_angle
		_run(warp, ship, planets, 1, case[0], case[1], case[2])
		_check(warp.factor() == 1 and warp.take_dropped(), "dropped: %s" % [case])
		_check(absf(planets[0].spin_angle - before - TAU / 3600.0 * DT) < 1e-6,
				"before that frame is run fast: %s" % [case])
	# Yaw, roll, the stop key and cruise end it too.
	for case: Array in [[1.0, 0.0, false, false], [0.0, 1.0, false, false], [0.0, 0.0, true, false],
			[0.0, 0.0, false, true]]:
		var planets := _planets()
		var ship := _ship(30000.0)
		var warp := _warping(ship, planets, 3)
		warp.advance(ship, _limits, DT, planets, _docks, 0, 0, case[0], case[1], case[3], false, 0, case[2])
		_check(warp.factor() == 1, "dropped: %s" % [case])
	# Vertical thrust ends the fast speeds of a flying ship, and keeps to x10.
	var flying := _ship(30000.0)
	var fast := _warping(flying, _planets(), 2)
	_run(fast, flying, _planets(), 1, 0.0, 0.0, false, 1.0)
	_check(fast.factor() == 1 and fast.block == TimeWarp.Block.CONTROLS, "lift ends x100")
	var ten := _warping(flying, _planets(), 1)
	_check(not ten.faster(flying, _planets(), _limits, 0.0, false, false, false, 1.0) and ten.factor() == 10,
			"lift stops at x10")
	var slowing := _ship(30000.0)
	slowing.drive_active = true
	_check(TimeWarp.new().check(slowing, _planets(), _limits, 0.0, false, false, false)
			== TimeWarp.Block.SLOWING, "slowing after cruise")
	return true


# Falling towards the air, time is back to normal before getting there.
func _test_approach_drops() -> bool:
	var planets := _planets()
	planets[0].set_atmosphere(12000.0, 130.0)
	var ship := _ship(60000.0)
	ship.vx *= 0.8  # the low side of the orbit is underground
	var warp := _warping(ship, planets, 3)
	var frames := 0
	while warp.factor() > 1 and frames < 600:
		_run(warp, ship, planets, 1)
		frames += 1
	var height := planets[0].altitude(ship.x, ship.y, ship.z)
	_check(warp.factor() == 1 and warp.take_dropped() and warp.block == TimeWarp.Block.TOO_CLOSE, "dropped")
	_check(height > 12000.0 + TimeWarp.MARGIN - 500.0, "clear of the air: %f" % height)
	_check(warp.block_planet == planets[0], "and says by what")
	return true


# Dropped on an airless body, there is still room to brake with the engines.
func _test_braking_room() -> bool:
	var planets := _planets()
	var ship := _ship(80000.0)
	ship.vx = 50.0
	var warp := _warping(ship, planets, 3)
	var frames := 0
	while warp.factor() > 1 and frames < 600:
		_run(warp, ship, planets, 1)
		frames += 1
	_check(warp.factor() == 1, "dropped while falling")
	for i in 3600:  # assist on
		_run(warp, ship, planets, 1, 0.0, 0.0, true)
	_check(planets[0].altitude(ship.x, ship.y, ship.z) > 1000.0 and ship.landing_fault == Ship.Fault.NONE
			and ship.relative_speed(planets) < 1.0,
			"the engines stop in time: %f" % planets[0].altitude(ship.x, ship.y, ship.z))
	# Where gravity beats the engines is always too close.
	var heavy: Array[Planet] = [Planet.new("sun", 0, 0, 0, 1000000.0, 98.0)]
	var near := Ship.new()
	near.y = 1500000.0
	near.vx = sqrt(98.0 * 1e12 / near.y)
	_check(TimeWarp.new().check(near, heavy, _limits, 0.0, false, false, false)
			== TimeWarp.Block.TOO_CLOSE, "too strong a pull")
	return true


# Only the speed towards the planet counts, however fast both move.
func _test_moving_planet() -> bool:
	var planets := _planets()
	var ship := _ship(30000.0)
	planets[0].vy = -5000.0
	ship.vy = -5000.0
	var warp := TimeWarp.new()
	_check(warp.check(ship, planets, _limits, 0.0, false, false, false) == TimeWarp.Block.NONE,
			"moving together")
	ship.vy -= 2000.0
	_check(warp.check(ship, planets, _limits, 0.0, false, false, false) == TimeWarp.Block.TOO_CLOSE,
			"closing on a moving planet")
	return true


# Landed, assist and throttle do not matter, and the ship keeps its spot.
func _test_landed() -> bool:
	var planets := PlanetList.load_file("res://data/planets.json")
	var moon := planets[3]
	var ship := Ship.new()
	ship.x = moon.x
	ship.y = moon.y
	ship.z = moon.z + moon.radius + 4.0
	ship.orientation = Quaternion(Vector3.RIGHT, PI / 2.0)
	ship.match_reference(planets)
	var warp := TimeWarp.new()
	_run(warp, ship, planets, 5, 0.0, 0.0, true)
	_check(ship.landed_on == moon, "landed on the moon")
	var spot := moon.turned(ship.x - moon.x, ship.y - moon.y, ship.z - moon.z, -moon.spin_angle)
	for i in 3:
		_check(warp.faster(ship, planets, _limits, 0.5, false, false, true), "landed may speed up")
	_run(warp, ship, planets, 600, 0.0, 0.0, true)
	var now := moon.turned(ship.x - moon.x, ship.y - moon.y, ship.z - moon.z, -moon.spin_angle)
	_check(ship.landed_on == moon and warp.factor() == 1000, "still landed")
	_check(absf(now[0] - spot[0]) + absf(now[1] - spot[1]) + absf(now[2] - spot[2]) < 1.0,
			"on the same spot after hours: %s then %s" % [spot, now])
	_run(warp, ship, planets, 1, 0.0, 0.0, true, 1.0)
	_check(warp.factor() == 1, "vertical thrust ends the fast speeds")
	return true


func _test_docked() -> bool:
	var planets := PlanetList.load_file("res://data/planets.json")
	var body := planets[2]
	var station := Station.new("s", 0, 0, body.radius + 60000.0, body)
	var ship := Ship.new()
	ship.x = station.x
	ship.y = station.y
	ship.z = station.z + 50.0
	ship.vx = body.vx
	ship.vy = body.vy
	ship.vz = body.vz
	var docks: Array[Station] = [station]
	_check(ship.dock(docks), "docked")
	var warp := TimeWarp.new()
	for i in 3:
		warp.faster(ship, planets, _limits, 0.0, false, false, true)
	for i in 600:
		warp.advance(ship, _limits, DT, planets, docks, 0, 0, 0, 0, false, true, 0, false)
	_check(warp.factor() == 1000 and station.distance(ship.x, ship.y, ship.z) < 60.0,
			"stays with the station: %f" % station.distance(ship.x, ship.y, ship.z))
	for i in 2:
		warp.faster(ship, planets, _limits, 0.0, false, false, true)
	for i in 600:
		warp.advance(ship, _limits, DT, planets, docks, 0, 0, 0, 0, false, true, 0, false)
	_check(warp.factor() == 100000 and absf(station.distance(ship.x, ship.y, ship.z) - 50.0) < 0.1,
			"and at 100000: %f" % station.distance(ship.x, ship.y, ship.z))
	ship.undock()
	warp.advance(ship, _limits, DT, planets, docks, 0, 0, 0, 0, false, true, 0, false)
	_check(warp.factor() == 1, "undocking ends it")
	warp.faster(ship, planets, _limits, 0.0, false, false, false)
	ship.vx = body.vx
	ship.vy = body.vy
	ship.vz = body.vz
	_check(ship.dock(docks), "docked again")
	warp.advance(ship, _limits, DT, planets, docks, 0, 0, 0, 0, false, true, 0, false)
	_check(warp.factor() == 1, "docking ends it")
	return true


func _test_bad_time() -> bool:
	var planets := _planets()
	var ship := _ship(30000.0)
	var warp := _warping(ship, planets, 3)
	var before := ship.x
	for dt: float in [0.0, -1.0, NAN, INF]:
		warp.advance(ship, _limits, dt, planets, _docks, 0, 0, 0, 0, false, false, 0, false)
	_check(ship.x == before and planets[0].spin_angle == 0.0, "nothing moves")
	return true


# At x10 the engines, assist, cruise and low altitude are all fine; steering,
# turning and going outside are not.
func _test_powered() -> bool:
	var planets := _planets()
	var ship := _ship(100.0)
	planets[0].set_atmosphere(12000.0, 130.0)
	var warp := TimeWarp.new()
	_check(warp.faster(ship, planets, _limits, 1.0, false, true, true, 1.0) and warp.factor() == 10,
			"all engines, low in the air: %d" % warp.block)
	_check(not warp.faster(ship, planets, _limits, 1.0, false, false, true) and warp.block == TimeWarp.Block.ASSIST
			and warp.factor() == 10, "no faster: %d" % warp.block)
	_check(warp.check(ship, planets, _limits, 0.0, true, false, true, 0.0, 1) == TimeWarp.Block.CONTROLS, "steering")
	ship.turn_y = 0.1
	_check(warp.check(ship, planets, _limits, 0.0, false, false, false, 0.0, 1) == TimeWarp.Block.TURNING, "turning")
	ship.turn_y = 0.0
	ship.crew_outside = true
	_check(warp.check(ship, planets, _limits, 0.0, false, false, true, 0.0, 1) == TimeWarp.Block.OUTSIDE, "outside")
	ship.crew_outside = false
	_run(warp, ship, planets, 1, 0.0, 1.0, true)
	_check(warp.factor() == 1 and warp.take_dropped(), "steering ends it")
	# From a fast speed that is no longer allowed, all the way to normal.
	ship = _ship(30000.0)
	warp = _warping(ship, planets, 2)
	_run(warp, ship, planets, 1, 1.0)
	_check(warp.factor() == 1, "throttle at x100")
	return true


# Ten frames' worth of normal flight in one: taking off, climbing and landing go
# exactly as they would at normal speed.
func _test_powered_flight() -> bool:
	var ships: Array[Ship] = []
	var sizes: Array[Array] = []
	for times: int in [1, 10]:
		var planets := PlanetList.load_file("res://data/planets.json")
		var moon := planets[3]
		var ship := Ship.new()
		ship.x = moon.x
		ship.y = moon.y
		ship.z = moon.z + moon.radius + 4.0
		ship.orientation = Quaternion(Vector3.RIGHT, PI / 2.0)
		ship.match_reference(planets)
		var warp := TimeWarp.new()
		_run(warp, ship, planets, 5, 0.0, 0.0, true)
		if times == 10:
			_check(warp.faster(ship, planets, _limits, 0.0, false, false, true, 1.0), "taking off at x10")
		var highest := 0.0
		for phase: Array in [[600, 1.0], [6000, -1.0]]:  # frames of normal time, lift
			for i in phase[0] / times:
				_run(warp, ship, planets, 1, 0.0, 0.0, true, phase[1])
				highest = maxf(highest, moon.altitude(ship.x, ship.y, ship.z))
		_check(warp.factor() == times and ship.landed_on == moon and ship.landing_fault == Ship.Fault.NONE,
				"x%d: landed again, factor %d, %f up, fault %d" % [times, warp.factor(),
						moon.altitude(ship.x, ship.y, ship.z), ship.landing_fault])
		_check(highest > 150.0, "after climbing to %f" % highest)
		ships.append(ship)
		sizes.append([highest, moon.spin_angle])
	var apart := Vector3(ships[0].x - ships[1].x, ships[0].y - ships[1].y, ships[0].z - ships[1].z).length()
	_check(apart < 0.01 and absf(sizes[0][1] - sizes[1][1]) < 1e-9, "the same flight: %f m apart" % apart)
	return true


# Cruise, and unassisted flight through air, are the same too.
func _test_powered_air() -> bool:
	_limits.cruise_speed = 5000.0
	_limits.cruise_acceleration = 500.0
	_limits.min_altitude = 1000.0
	_limits.approach_rate = 0.5
	for case: Array in [[false, true], [true, false]]:  # cruise, assist
		var ends: Array[Ship] = []
		for times: int in [1, 10]:
			var planets := _planets()
			planets[0].set_atmosphere(12000.0, 130.0)
			var ship := _ship(3000.0)
			ship.vx = 0.0
			var warp := TimeWarp.new()
			warp.level = 0 if times == 1 else 1
			for i in 600 / times:
				warp.advance(ship, _limits, DT, planets, _docks, 1.0, 0, 0, 0, case[0], case[1], 0, false)
			_check(warp.factor() == times, "still x%d: %d" % [times, warp.block])
			ends.append(ship)
		var apart := Vector3(ends[0].x - ends[1].x, ends[0].y - ends[1].y, ends[0].z - ends[1].z).length()
		_check(apart < 0.01 and ends[0].speed > 10.0, "cruise %s: %f m apart" % [case[0], apart])
	return true

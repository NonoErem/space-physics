# Tests for air: drag, what ignores it, and getting to orbit through it.
# Run: godot --headless --path godot --script res://tests/atmosphere_test.gd
extends SceneTree

const Ship := preload("res://core/ship.gd")
const ShipLimits := preload("res://core/ship_limits.gd")
const Planet := preload("res://core/planet.gd")
const PlanetList := preload("res://core/planet_list.gd")
const OrbitGuide := preload("res://core/orbit_guide.gd")
const ErrorCounter := preload("res://tests/error_counter.gd")

const DT := 1.0 / 60.0
const RADIUS := 100000.0
const TOP := 12000.0

var _failures := 0
var _errors := ErrorCounter.new()
var _limits := ShipLimits.new(100.0, 25.0, 1.2, 0.8, 2.0)
var _air := Planet.new("air", 0, 0, 0, RADIUS, 9.8)
var _bare := Planet.new("bare", 0, 0, 0, RADIUS, 9.8)


func _initialize() -> void:
	OS.add_logger(_errors)
	_limits.cruise_speed = 50000.0
	_limits.cruise_acceleration = 5000.0
	_limits.min_altitude = 1000.0
	_limits.approach_rate = 0.5
	_limits.ground_clearance = 4.0
	_limits.lift_speed = 20.0
	_limits.lift_acceleration = 15.0
	_air.set_atmosphere(TOP, 130.0)
	for test: Callable in [_test_data, _test_terminal_speed, _test_engines_hold_against_air,
			_test_orbits, _test_long_steps, _test_advice, _test_reaching_orbit, _test_bad_air]:
		if not test.call():
			_check(false, "%s did not finish" % test.get_method())
		if _errors.count > 0 or _errors.script_count > 0:
			break
	_check(_errors.count == 0 and _errors.script_count == 0,
			"%d engine error(s), %d script error(s)" % [_errors.count, _errors.script_count])
	print("PASS: atmosphere tests" if _failures == 0 else "FAIL: %d check(s)" % _failures)
	quit(0 if _failures == 0 else 1)


func _check(passed: bool, what: String) -> void:
	if not passed:
		printerr("FAIL ", what)
		_failures += 1


# Level, where "up" is +Y and the nose points to -Z.
func _ship(altitude: float, forward_speed := 0.0) -> Ship:
	var ship := Ship.new()
	ship.y = RADIUS + altitude
	ship.vz = -forward_speed
	return ship


func _fly(ship: Ship, planet: Planet, seconds: float, throttle := 0.0, assist := false,
		cruise := false, dt := DT) -> void:
	var planets: Array[Planet] = [planet]
	for i in roundi(seconds / dt):
		ship.step(throttle, 0, 0, 0, _limits, dt, cruise, planets, [], assist)


func _same(a: Ship, b: Ship) -> bool:
	return a.x == b.x and a.y == b.y and a.z == b.z and a.vx == b.vx and a.vy == b.vy and a.vz == b.vz


func _test_data() -> bool:
	var planets := PlanetList.load_file("res://data/planets.json")
	_check(planets[1].atmosphere_height == TOP and absf(planets[1].drag - 9.8 / 16900.0) < 1e-12,
			"Cradle has air")
	_check(planets[0].atmosphere_height == 0.0 and planets[2].atmosphere_height == 0.0
			and planets[3].atmosphere_height == 0.0, "the others have none")
	_check(_air.air_density(0, RADIUS, 0) == 1.0, "thickest at the ground")
	_check(absf(_air.air_density(0, RADIUS + TOP / 2.0, 0) - 0.25) < 1e-9, "thinner half way up")
	_check(_air.air_density(0, RADIUS + TOP, 0) == 0.0 and _air.air_density(0, RADIUS + 20000.0, 0) == 0.0,
			"none above the top")
	_check(_bare.air_density(0, RADIUS, 0) == 0.0, "and none without an atmosphere")
	return true


func _test_terminal_speed() -> bool:
	var ship := _ship(11000.0)
	var planets: Array[Planet] = [_air]
	var seconds := 0.0
	while _air.altitude(ship.x, ship.y, ship.z) > 200.0 and seconds < 200.0:
		ship.step(0, 0, 0, 0, _limits, DT, false, planets, [], false)
		seconds += DT
	_check(ship.speed > 135.0 and ship.speed < 165.0, "a fall levels off: %f after %f s" % [ship.speed, seconds])
	print("from 11 km: %.0f m/s at 200 m" % ship.speed)
	var thinned := _ship(11000.0)
	var bare := _ship(11000.0)
	_fly(thinned, _air, 40.0)
	_fly(bare, _bare, 40.0)
	_check(bare.speed > 1.3 * thinned.speed, "unlike without air: %f, with %f" % [bare.speed, thinned.speed])
	var settled := _ship(300.0)
	settled.vy = -130.0
	_fly(settled, _air, 1.0)
	_check(absf(settled.speed - 130.0) < 4.0, "at the terminal speed it holds: %f" % settled.speed)
	var moving := _ship(1000.0, 300.0)
	_fly(moving, _air, 5.0)
	_check(absf(moving.vz) < 200.0 and moving.vz < 0.0, "air slows sideways flight too: %f" % moving.vz)
	return true


func _test_engines_hold_against_air() -> bool:
	for cruise: bool in [false, true]:
		var here := _ship(2000.0)
		var there := _ship(2000.0)
		_fly(here, _air, 20.0, 1.0, true, cruise)
		_fly(there, _bare, 20.0, 1.0, true, cruise)
		_check(_same(here, there), "assist and cruise ignore the air (cruise %s)" % cruise)
	return true


func _test_orbits() -> bool:
	var high := _ship(15000.0, sqrt(9.8 * RADIUS * RADIUS / (RADIUS + 15000.0)))
	var twin := _ship(15000.0, -high.vz)
	_fly(high, _air, 60.0)
	_fly(twin, _bare, 60.0)
	_check(_same(high, twin), "an orbit above the air is untouched")
	var speed := sqrt(9.8 * RADIUS * RADIUS / (RADIUS + 9000.0))
	var low := _ship(9000.0, speed)
	_fly(low, _air, 120.0)
	_check(low.speed < 0.6 * speed and _air.altitude(low.x, low.y, low.z) < 5000.0,
			"an orbit in the air decays: %f m/s at %f" % [low.speed, _air.altitude(low.x, low.y, low.z)])
	return true


func _test_long_steps() -> bool:
	var ship := _ship(1000.0, 5000.0)
	_fly(ship, _air, 10.0, 0.0, false, false, 10.0)
	_check(ship.vz <= 0.0 and absf(ship.vz) < 5000.0, "drag never turns the ship around: %f" % ship.vz)
	return true


func _test_advice() -> bool:
	var inside := _ship(9000.0, sqrt(9.8 * RADIUS * RADIUS / (RADIUS + 9000.0)))
	var read := OrbitGuide.read(inside, _air, _limits.acceleration)
	_check(read["in_air"] and not read["in_orbit"], "a circle in the air is not an orbit")
	_check(OrbitGuide.read(inside, _bare, _limits.acceleration)["in_orbit"], "though without air it is")
	_check(read["aim"] == OrbitGuide.MAX_AIM, "in the air, aim steeply up")
	# No jump in the advice on leaving the air.
	for climbing: float in [0.0, 200.0, 400.0]:
		var under := _ship(TOP - 5.0, 500.0)
		var over := _ship(TOP + 5.0, 500.0)
		under.vy = climbing
		over.vy = climbing
		var jump: float = absf(OrbitGuide.read(under, _air, _limits.acceleration)["aim"]
				- OrbitGuide.read(over, _air, _limits.acceleration)["aim"])
		_check(jump < deg_to_rad(2.0), "advice is continuous at the top, climbing %d: %f" % [climbing, jump])
	var fast := _ship(TOP, 1.1 * sqrt(9.8 * RADIUS * RADIUS / (RADIUS + TOP)))
	fast.vy = -100.0
	_check(not OrbitGuide.read(fast, _air, _limits.acceleration)["too_fast"], "slightly fast: carry on")
	_check(OrbitGuide.read(fast, _bare, _limits.acceleration)["too_fast"], "without air, that is enough speed")
	fast.vz *= 1.2
	_check(OrbitGuide.read(fast, _air, _limits.acceleration)["too_fast"], "far too fast: give up")
	var above := _ship(15000.0, sqrt(9.8 * RADIUS * RADIUS / (RADIUS + 15000.0)))
	read = OrbitGuide.read(above, _air, _limits.acceleration)
	_check(not read["in_air"] and read["in_orbit"], "above it, it is")
	return true


# A clumsy pilot, as in orbit_test: looks twice a second and gives one short tap
# when the nose is more than 4 degrees off. Gives up when the screen says to.
func _test_reaching_orbit() -> bool:
	_limits.pitch_acceleration = 2.4  # as in the game
	_limits.yaw_acceleration = 1.6
	_limits.roll_acceleration = 4.0
	var planets: Array[Planet] = [_air]
	# Altitude, sideways speed, vertical speed.
	for start: Array in [[4, 0, 0], [2000, 0, 0], [8000, 0, 0], [11900, 0, 0], [15000, 0, 0],
			[2000, 100, -50], [5000, 300, 0], [9000, 500, 100], [11900, 500, 0], [13000, 650, 0],
			[15000, 750, -50]]:
		var altitude: float = start[0]
		var ship := _ship(altitude, start[1])
		ship.vy = start[2]
		var data := OrbitGuide.read(ship, _air, _limits.acceleration)
		var seconds := 0.0
		var throttle := 0.0
		var tap := 0.0
		while seconds < 300.0 and not (data["in_orbit"] and data["horizontal"] >= data["needed"]) \
				and not (data["too_fast"] and not data["in_orbit"]):
			throttle = minf(throttle + 0.5 * DT, 1.0)
			if fmod(seconds, 0.5) < DT:
				var error: float = data["aim"] - data["pitch"]
				tap = signf(error) if absf(error) > deg_to_rad(4.0) else 0.0
			var pitch := tap if fmod(seconds, 0.5) < 0.09 else 0.0
			# From the ground, lift off with the vertical thrusters first.
			var lift := 1.0 if altitude < 100.0 and seconds < 5.0 else 0.0
			var stop := fmod(seconds, 0.5) >= 0.4  # then stops the turn (C)
			ship.step(throttle, pitch, 0, 0, _limits, DT, false, planets, [], false, lift, stop)
			data = OrbitGuide.read(ship, _air, _limits.acceleration)
			seconds += DT
		_check(data["in_orbit"], "from %s: path %f to %f after %f s" % [start, data["lowest"],
				data["highest"], seconds])
		print("from %s: %.0f s, orbit %.0f to %.0f m" % [start, seconds, data["lowest"], data["highest"]])
	return true


# The loader reports each bad entry with push_error, so these errors are expected.
func _test_bad_air() -> bool:
	var path := "user://bad_air.json"
	var planet := '{"name": "p", "position": [0, 0, 0], "radius": 100, "gravity": 5%s}'
	for air: String in [', "atmosphere_height": 10', ', "terminal_speed": 10',
			', "atmosphere_height": 0, "terminal_speed": 10', ', "atmosphere_height": 10, "terminal_speed": 0',
			', "atmosphere_height": "10", "terminal_speed": 10']:
		_expect_rejected(path, "[%s]" % (planet % air), 0, air)
	var weightless := '{"name": "p", "position": [0, 0, 0], "radius": 100, "atmosphere_height": 10, "terminal_speed": 10}'
	_expect_rejected(path, "[%s]" % weightless, 0, "air without gravity")
	var moon := '{"name": "m", "parent": "p", "orbit_distance": 500, "orbit_angle": 0, "radius": 5, "gravity": 5, "atmosphere_height": 10, "terminal_speed": 10}'
	_expect_rejected(path, "[%s, %s]" % [planet % "", moon.replace('"atmosphere_height": 10', '"atmosphere_height": 100')],
			1, "air reaching beyond a moon's influence")
	var near := moon.replace(', "atmosphere_height": 10, "terminal_speed": 10', "")
	var tall := planet % ', "atmosphere_height": 400, "terminal_speed": 10'
	_expect_rejected(path, "[%s, %s]" % [tall, near], 1, "a moon reaching into the air")
	DirAccess.remove_absolute(path)
	return true


func _expect_rejected(path: String, contents: String, kept: int, what: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(contents)
	file.close()
	var before := _errors.count
	_check(PlanetList.load_file(path).size() == kept and _errors.count > before, "rejects " + what)
	_errors.count = before

# The ship's cannon: recoil, shells, the target and orbits. Run headless:
# godot --headless --path godot --script res://tests/cannon_test.gd
extends SceneTree

const Bodies := preload("res://core/bodies.gd")
const Gunnery := preload("res://core/gunnery.gd")
const Shell := preload("res://core/shell.gd")
const Ship := preload("res://core/ship.gd")
const ShipLimits := preload("res://core/ship_limits.gd")
const Planet := preload("res://core/planet.gd")
const Station := preload("res://core/station.gd")
const TimeWarp := preload("res://core/time_warp.gd")
const ErrorCounter := preload("res://tests/error_counter.gd")

const DT := 1.0 / 60.0

var _failures := 0
var _errors := ErrorCounter.new()


func _initialize() -> void:
	OS.add_logger(_errors)
	for test: Callable in [_test_recoil, _test_target, _test_own_shell, _test_orbit, _test_ground, _test_warp,
			_test_moving_planet, _test_held_and_docked]:
		if not test.call():
			_check(false, "%s did not finish" % test.get_method())
		if _errors.script_count > 0:
			break
	_check(_errors.script_count == 0, "%d script error(s)" % _errors.script_count)
	print("OK" if _failures == 0 else "FAIL: %d check(s)" % _failures)
	quit(0 if _failures == 0 else 1)


func _check(passed: bool, what: String) -> void:
	if not passed:
		_failures += 1
		print("FAIL ", what)


func _fly(ship: Ship, gunnery: Gunnery, planets: Array[Planet], seconds: float, dt := DT) -> void:
	for i in roundi(seconds / dt):
		gunnery.begin(ship)
		ship.step(0.0, 0.0, 0.0, 0.0, ShipLimits.new(), dt, false, planets, [], false)
		gunnery.step(dt, ship, planets)
		Bodies.advance(planets, dt)
		gunnery.settle(ship, planets)


func _test_recoil() -> bool:
	var planets: Array[Planet] = []
	var ship := Ship.new()
	var gunnery := Gunnery.new()
	_check(gunnery.weapon != null and gunnery.fire(ship), "fires")
	_check(not gunnery.fire(ship), "not ready again at once")
	var shell := gunnery.shells[0]
	_check(shell.vz == -1000.0 and shell.z == -10.0, "leaves the nose: %f" % shell.vz)
	_fly(ship, gunnery, planets, DT)
	_check(absf(ship.vz - 0.05) < 1e-9, "20 t gain 0.05 m/s: %f" % ship.vz)
	_check(absf(ship.push_z - 0.05 / DT) < 1e-6, "felt aboard: %f" % ship.push_z)
	_fly(ship, gunnery, planets, DT)
	_check(absf(ship.push_z) < 1e-9, "once")
	_fly(ship, gunnery, planets, 1.0)
	_check(gunnery.fire(ship), "ready again")
	ship.drive_active = true
	_check(not gunnery.can_fire(ship), "not in cruise")
	return true


func _test_target() -> bool:
	var planets: Array[Planet] = []
	var ship := Ship.new()
	var gunnery := Gunnery.new()
	gunnery.place_target(ship)
	_check(gunnery.target.z == -500.0, "ahead")
	gunnery.fire(ship)
	_fly(ship, gunnery, planets, 1.0)
	_check(gunnery.shells.is_empty() and gunnery.report.begins_with("Hit the target"), gunnery.report)
	# 1 kg at 1000 m/s into 100 kg: 1000 / 101.
	_check(absf(gunnery.target.vz + 1000.0 / 101.0) < 1e-6, "knocked on: %f" % gunnery.target.vz)
	_check(gunnery.target.mass == 101.0, "the shell stays in")
	return true


func _test_own_shell() -> bool:
	var planets: Array[Planet] = []
	var ship := Ship.new()
	var gunnery := Gunnery.new()
	var shell := Shell.new()
	shell.age = 5.0
	shell.z = -300.0
	shell.vz = 600.0  # 10 m a step: it must not slip through
	gunnery.shells.append(shell)
	_fly(ship, gunnery, planets, 1.0)
	_check(gunnery.shells.is_empty() and "your own shell" in gunnery.report.to_lower(), gunnery.report)
	_check(absf(ship.vz - 600.0 / 20001.0) < 1e-9, "the ship takes its momentum: %f" % ship.vz)
	return true


# A shell fired level at the speed of orbit comes all the way round.
func _test_orbit() -> bool:
	var planets: Array[Planet] = [Planet.new("Test", 0.0, 0.0, 0.0, 100000.0, 9.8)]
	var radius := 115000.0
	var speed := sqrt(9.8 * 1e10 / radius)
	var shell := Shell.new()
	shell.y = radius
	shell.vz = -speed
	var path := Gunnery.path_of(shell, planets)
	_check(path["end"] == "orbit" and absf(path["lowest"] - radius) < 1.0, "an orbit: %s" % path["end"])
	var period: float = path["period"]
	for i in 2000:
		shell.step(period / 2000.0, planets)
	var off := Vector3(shell.x, shell.y - radius, shell.z).length()
	_check(off < 10.0, "back after %f s, %f m off" % [period, off])
	shell.vz = -speed * 1.5
	_check(Gunnery.path_of(shell, planets)["end"] != "orbit", "faster than escape")
	return true


func _test_ground() -> bool:
	var planets: Array[Planet] = [Planet.new("Test", 0.0, 0.0, 0.0, 100000.0, 9.8)]
	var ship := Ship.new()
	ship.y = 101000.0
	var gunnery := Gunnery.new()
	gunnery.place_target(ship)
	_fly(ship, gunnery, planets, 20.0)
	_check(gunnery.target == null and gunnery.report == "The target fell to Test", gunnery.report)
	var shell := Shell.new()
	shell.y = 100100.0
	gunnery.shells.append(shell)
	ship.x = 5000.0
	_fly(ship, gunnery, planets, 6.0)
	_check(gunnery.shells.is_empty() and gunnery.report.begins_with("A shell hit Test"), gunnery.report)
	return true


# In time warp the shells move as far as everything else.
func _test_warp() -> bool:
	var planets: Array[Planet] = []
	var ship := Ship.new()
	var gunnery := Gunnery.new()
	var shell := Shell.new()
	shell.vx = 100.0
	shell.x = 50.0
	gunnery.shells.append(shell)
	var warp := TimeWarp.new()
	warp.level = 1
	var limits := ShipLimits.new()
	warp.advance(ship, limits, 1.0, planets, [], 0.0, 0.0, 0.0, 0.0, false, false, 0.0, false, gunnery)
	_check(absf(shell.x - 1050.0) < 1e-6 and absf(shell.age - 10.0) < 1e-6, "10 s on: %f" % shell.x)
	return true


# Over a planet that moves round its sun, a shell 20 m up has not hit it, on
# whichever side, in a long step too.
func _test_moving_planet() -> bool:
	for side: Vector3 in [Vector3.RIGHT, Vector3.LEFT, Vector3.FORWARD, Vector3.BACK]:
		for dt: float in [DT, 0.5]:
			var sun := Planet.new("Sun", 0.0, 0.0, 0.0, 1000000.0, 30.0)
			var world := Planet.new("World", 0.0, 0.0, 0.0, 100000.0, 9.8)
			world.orbit(sun, 9000000.0, 0.0)
			var planets: Array[Planet] = [sun, world]
			var ship := Ship.new()
			ship.x = world.x
			ship.y = world.y + 200000.0
			ship.z = world.z
			ship.match_reference(planets)
			var shell := Shell.new()
			shell.x = world.x + side.x * 100020.0
			shell.z = world.z + side.z * 100020.0
			shell.vx = world.vx
			shell.vy = world.vy
			shell.vz = world.vz
			var gunnery := Gunnery.new()
			gunnery.shells.append(shell)
			_fly(ship, gunnery, planets, dt, dt)
			var up := world.altitude(shell.x, shell.y, shell.z)
			_check(gunnery.shells.size() == 1 and absf(up - 20.0) < 2.0, "%s %f: %f m up" % [side, dt, up])
	return true


# Five shots a second, and a dock takes up a push that has not been applied.
func _test_held_and_docked() -> bool:
	var planets: Array[Planet] = []
	var ship := Ship.new()
	var gunnery := Gunnery.new()
	for i in 600:
		gunnery.fire(ship)
		_fly(ship, gunnery, planets, DT)
	_check(gunnery.fired == 50, "%d shots in 10 s" % gunnery.fired)
	_check(gunnery.shells.size() == Gunnery.MOST_SHELLS, "only so many are followed")
	var still := Ship.new()
	still.kick(1.0, 0.0, 0.0)
	var stations: Array[Station] = [Station.new()]
	_check(still.dock(stations), "docks")
	still.undock()
	_fly(still, Gunnery.new(), planets, DT)
	_check(still.vx == 0.0, "no push left over: %f" % still.vx)
	return true


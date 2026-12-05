# Weapons and projectile paths. Run headless:
# godot --headless --path godot --script res://tests/weapon_test.gd
extends SceneTree

const Weapon := preload("res://core/weapon.gd")
const WeaponList := preload("res://core/weapon_list.gd")
const Projectile := preload("res://core/projectile.gd")
const Planet := preload("res://core/planet.gd")
const PlanetList := preload("res://core/planet_list.gd")
const Ship := preload("res://core/ship.gd")
const Cabin := preload("res://core/cabin.gd")
const ErrorCounter := preload("res://tests/error_counter.gd")

const DT := 1.0 / 60.0

var _failures := 0
var _errors := ErrorCounter.new()


func _initialize() -> void:
	OS.add_logger(_errors)
	for test: Callable in [_test_data, _test_drop, _test_air, _test_thimble, _test_spin, _test_cabin, _test_ends, _test_impact]:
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


# A planet that does not spin, unless the caller says so.
func _still(radius: float, gravity: float) -> Planet:
	return Planet.new("Test", 0.0, 0.0, 0.0, radius, gravity)


func _shot(planet: Planet, from: Vector3, velocity: Vector3) -> Projectile:
	var shot := Projectile.new()
	shot.on_planet(planet, -4.0, Quaternion.IDENTITY)
	shot.x = from.x
	shot.y = from.y
	shot.z = from.z
	shot.vx = velocity.x
	shot.vy = velocity.y
	shot.vz = velocity.z
	return shot


func _test_data() -> bool:
	var weapons := WeaponList.load_file("res://data/weapons.json")
	_check(weapons.size() == 2 and weapons[0].name == "pistol", "two weapons")
	_check(absf(weapons[0].recoil_speed(80.0) - 0.04) < 1e-6, "pistol recoil")
	_check(absf(weapons[1].recoil_speed(80.0) - 0.375) < 1e-6, "launcher recoil")
	_check(_errors.count == 0, "the data loads without errors")
	return true


# Without air a short flight falls like g t^2 / 2 below the aim line.
func _test_drop() -> bool:
	var ember := _still(60000.0, 6.0)
	var shot := _shot(ember, Vector3(0, -2.3, 0), Vector3(0, 0, 400))
	for i in 30:
		shot.advance(DT)
	var down := -2.3 - shot.y
	# The ground curves away: the distance from the centre falls by less.
	_check(absf(shot.z - 200.0) < 0.01, "200 m on: %f" % shot.z)
	_check(absf(down - 0.75) < 0.01, "drops %f" % down)
	_check(absf(shot.speed() - 400.0) < 0.01, "no air, no slowing")
	return true


func _test_air() -> bool:
	var weapons := WeaponList.load_file("res://data/weapons.json")
	var cradle := _still(100000.0, 9.8)
	cradle.set_atmosphere(12000.0, 130.0)
	var shot := _shot(cradle, Vector3(0, -2.3, 0), Vector3(0, 0, 400))
	shot.mass = weapons[0].projectile_mass
	shot.drag_area = weapons[0].drag_area
	for i in 120:
		if shot.z >= 200.0:
			break
		shot.advance(DT)
	_check(shot.z >= 200.0, "got there")
	# Slowed by exp(-k x), k = density x drag area / (2 x mass).
	var expected := 400.0 * exp(-0.5 * 1.2 * shot.drag_area / shot.mass * shot.z)
	_check(absf(shot.speed() - expected) < 3.0 and expected < 320.0,
			"air slows it to %f, expected %f" % [shot.speed(), expected])
	return true


# Thimble is small: the pistol outruns its gravity, and at the speed of orbit a
# shot comes all the way round.
func _test_thimble() -> bool:
	var thimble := _still(20000.0, 1.6)
	var away := _shot(thimble, Vector3(0, -2.3, 0), Vector3(0, 0, 400))
	for i in 600:
		away.advance(1.0)
	var out := Vector3(away.x, away.y + 20004.0, away.z).length()
	var energy := away.speed() * away.speed() / 2.0 - 1.6 * 20000.0 * 20000.0 / out
	_check(energy > 0.0 and out > 100000.0, "gone: %f m out" % out)
	var radius := 20000.0 + 1.7
	var round_speed := sqrt(1.6 * 20000.0 * 20000.0 / radius)
	var shot := _shot(thimble, Vector3(0, -2.3, 0), Vector3(0, 0, round_speed))
	var period := TAU * radius / round_speed
	for i in 1000:
		shot.advance(period / 1000.0)
	_check(shot.position().distance_to(Vector3(0, -2.3, 0)) < 2.0,
			"back after %f s at %f m/s: %s" % [period, round_speed, shot.position()])
	return true


# On a spinning planet a shot drifts to the side (Coriolis).
func _test_spin() -> bool:
	var planet := _still(100000.0, 9.8)
	planet.set_spin(3600.0, 0.0, 1.0, 0.0)  # about up, as at a pole
	var shot := _shot(planet, Vector3(0, -2.3, 0), Vector3(0, 0, 400))
	for i in 60:
		shot.advance(DT)
	# Turning to the left about +Y, the frame leaves the shot behind: -w v t^2.
	var expected := -TAU / 3600.0 * 400.0
	_check(absf(shot.x - expected) < 0.02, "drifts %f, expected %f" % [shot.x, expected])
	return true


func _test_cabin() -> bool:
	var planets: Array[Planet] = []
	var ship := Ship.new()
	var cabin := Cabin.new()
	cabin.generator = false
	var shot := Projectile.new()
	shot.in_cabin(cabin, ship, planets)
	shot.vz = -300.0
	shot.mass = 0.1
	shot.advance(0.02)
	_check(shot.x == 0.0 and shot.y == 0.0 and shot.z < -5.9, "straight when still: %s" % shot.position())
	ship.turn_z = 2.0  # rolling: the same shot appears to curve
	var curved := Projectile.new()
	curved.in_cabin(cabin, ship, planets)
	curved.vx = 100.0
	curved.mass = 0.1
	curved.advance(0.05)
	_check(curved.y < -0.4 and curved.y > -0.6, "curves: %s" % curved.position())
	return true


# Reaching the ground, leaving for good, and time steps that make no sense.
func _test_ends() -> bool:
	var thimble := _still(20000.0, 1.6)
	var shot := _shot(thimble, Vector3(0, -2.3, 0), Vector3(0, 0, 400))
	for dt: float in [0.0, -1.0, NAN, INF]:
		shot.advance(dt)
	_check(shot.age == 0.0 and shot.z == 0.0, "unmoved")
	_check(not shot.below_ground() and not shot.escaping(), "still low")
	shot.advance(20.0)
	_check(shot.escaping(), "escaping from %f m up" % shot.altitude())
	var slow := _shot(thimble, Vector3(0, -2.3, 0), Vector3(0, 0, 100))
	slow.advance(10.0)
	_check(not slow.escaping(), "too slow to escape")
	var down := _shot(thimble, Vector3(0, -2.3, 0), Vector3(0, -50, 0))
	down.advance(0.1)
	_check(down.below_ground(), "in the ground")
	var miss := Projectile.miss(Vector3.ZERO, Vector3.FORWARD, Vector3(0.5, -2.0, -10.0))
	_check(miss.is_equal_approx(Vector2(2.0, 0.5)), "below and aside: %s" % miss)
	miss = Projectile.miss(Vector3.ZERO, Vector3.UP, Vector3(0.5, 10.0, 0.0))
	_check(absf(Vector2(miss.x, miss.y).length() - 0.5) < 1e-5, "aimed straight up: %s" % miss)
	return true


# A shot stopping in an object keeps the momentum of the two.
func _test_impact() -> bool:
	var shot := Projectile.new()
	shot.mass = 0.1
	shot.vz = 300.0
	var sheet := shot.impulse_into(0.2, Vector3.ZERO) / 0.2
	_check(absf(sheet.z - 100.0) < 0.001, "a light sheet and the shot leave at %f" % sheet.z)
	_check(shot.impulse_into(0.0, Vector3.ZERO) == Vector3.ZERO, "nothing to push")
	return true


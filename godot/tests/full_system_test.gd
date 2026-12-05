# The full-size star system of main_full.tscn. Run headless:
# godot --headless --path godot --script res://tests/full_system_test.gd
extends SceneTree

const Bodies := preload("res://core/bodies.gd")
const PlanetList := preload("res://core/planet_list.gd")
const Planet := preload("res://core/planet.gd")
const Ship := preload("res://core/ship.gd")
const ShipLimits := preload("res://core/ship_limits.gd")
const ViewMath := preload("res://view_math.gd")
const Ground := preload("res://ground.gd")
const OrbitMap := preload("res://orbit_map.gd")
const Stars := preload("res://stars.gd")
const ErrorCounter := preload("res://tests/error_counter.gd")

const DT := 1.0 / 60.0

var _failures := 0
var _errors := ErrorCounter.new()
var _main: Node
var _frames := 0


func _initialize() -> void:
	OS.add_logger(_errors)
	_main = load("res://main_full.tscn").instantiate()
	root.add_child(_main)


func _physics_process(_delta: float) -> bool:
	_frames += 1
	if _frames < 10:
		return false
	_test_start()
	_test_drawing()
	_test_cruise()
	_test_orbits()
	_test_resting()
	_test_far_cruise()
	_check(_errors.count == 0 and _errors.script_count == 0,
			"%d error(s), %d script error(s)" % [_errors.count, _errors.script_count])
	print("OK" if _failures == 0 else "FAIL: %d check(s)" % _failures)
	quit(0 if _failures == 0 else 1)
	return true


func _check(passed: bool, what: String) -> void:
	if not passed:
		_failures += 1
		print("FAIL ", what)


func _test_start() -> void:
	var ship: Node3D = _main.get_node("Ship")
	var planets: Array[Planet] = ship.planets
	_check(planets.size() == 12 and ship.stations.size() == 1, "twelve bodies and a station")
	var state: Ship = ship.get_state()
	var cradle := planets[1]
	_check(cradle.radius == 6371000.0, "Earth's size")
	var up := cradle.altitude(state.x, state.y, state.z)
	_check(absf(up - 115000.0) < 10.0, "starts above the air: %f" % up)
	_check(state.reference_body(planets) == cradle and ship.get_speed() < 0.1, "at rest beside it")
	_check(cradle.corotation(state.x, state.y, state.z) == 1.0, "with its turning air")
	_check(ship.cruise_speed == 5.0e10, "the faster cruise")


# Even the two bodies farthest apart stay within the cameras' reach.
func _test_drawing() -> void:
	var planets: Array[Planet] = _main.get_node("Ship").planets
	var farthest := 0.0
	for body in planets:
		if body.parent != null:
			farthest = maxf(farthest, 2.0 * body.orbit_distance)
	var drawn := ViewMath.drawn_distance(farthest)
	_check(drawn < 2000000.0, "%f m away is drawn at %f" % [farthest, drawn])
	# The ground is drawn at its true distance, so wherever it is shown its
	# horizon must be nearer than the moons and planet behind it and the stars.
	for body in planets:
		if body.parent == null:
			continue
		var height := Ground.show_height(body)
		var horizon := sqrt(height * (2.0 * body.radius + height))
		var behind := Stars.DISTANCE
		for other in planets:
			var apart := INF
			if other.parent == body:
				apart = other.orbit_distance * (1.0 - other.eccentricity)
			elif body.parent == other:
				apart = body.orbit_distance * (1.0 - body.eccentricity)
			if apart < INF:
				behind = minf(behind, ViewMath.drawn_distance(apart - body.radius))
		_check(horizon < behind, "on %s, horizon %f, behind it %f" % [body.name, horizon, behind])
	_check(OrbitMap._distance_text(2.279e11) == "227.9 million km", "the map's far distances")


# The moon is about a minute away.
func _test_cruise() -> void:
	var node: Node3D = _main.get_node("Ship")
	var planets := PlanetList.load_file("res://data/planets_full.json")
	var moon := planets[3]
	var ship := Ship.new()
	ship.match_reference(planets)
	var seconds := 0.0
	while seconds < 120.0 and moon.altitude(ship.x, ship.y, ship.z) > 100000.0:
		var toward := Vector3(moon.x - ship.x, moon.y - ship.y, moon.z - ship.z).normalized()
		ship.orientation = Quaternion(Basis.looking_at(toward))
		ship.step(1.0, 0.0, 0.0, 0.0, node.get_limits(), DT, true, planets)
		Bodies.advance(planets, DT)
		seconds += DT
	_check(seconds > 20.0 and seconds < 120.0, "to the moon in %f s" % seconds)


# The pulls on each other leave every orbit about as it started, for years. The
# sun pulls Thimble about more than that, as it does the Moon.
func _test_orbits() -> void:
	var planets := PlanetList.load_file("res://data/planets_full.json")
	var day := 86400.0
	var worst := {}
	for i in 2 * 365:
		Bodies.advance(planets, day)
		if i % 10 != 0:
			continue
		for body in planets:
			if body.parent != null:
				var apart := body.altitude(body.parent.x, body.parent.y, body.parent.z) + body.radius
				var out := maxf(body.orbit_distance * (1.0 - body.eccentricity) - apart,
						apart - body.orbit_distance * (1.0 + body.eccentricity))
				worst[body.name] = maxf(worst.get(body.name, 0.0), out / body.orbit_distance)
	for body_name: String in worst:
		_check(worst[body_name] < (0.02 if body_name != "Thimble" else 0.06), "%s strays from its ellipse by %f" % [body_name, worst[body_name]])


# A ship standing on any body, however far out, stays put on it.
func _test_resting() -> void:
	var limits: ShipLimits = _main.get_node("Ship").get_limits()
	for index in range(1, 12):
		var planets := PlanetList.load_file("res://data/planets_full.json")
		var body := planets[index]
		var ship := Ship.new()
		ship.x = body.x
		ship.y = body.y + body.radius + limits.ground_clearance
		ship.z = body.z
		ship.match_reference(planets)
		for i in 120:  # settles
			ship.step(0, 0, 0, 0, limits, DT, false, planets, [], true, -1.0)
			Bodies.advance(planets, DT)
		_check(ship.landed_on == body, "lands on %s" % body.name)
		# Not with Vector3, whose single precision is metres out on a giant.
		var from := body.altitude(ship.x, ship.y, ship.z)
		for i in 3600:
			ship.step(0, 0, 0, 0, limits, DT, false, planets, [])
			Bodies.advance(planets, DT)
		var off := body.altitude(ship.x, ship.y, ship.z) - from
		_check(absf(off) < 0.001 and ship.landed_on == body, "stays on %s: %f" % [body.name, off])
		# And can leave it again.
		for i in 300:
			ship.step(0, 0, 0, 0, limits, DT, false, planets, [], true, 1.0)
			Bodies.advance(planets, DT)
		var height := ship.height_above(body, limits)
		_check(height > 10.0, "takes off from %s: %f" % [body.name, height])

# The farthest body is minutes away, not hours.
func _test_far_cruise() -> void:
	var planets := PlanetList.load_file("res://data/planets_full.json")
	var goal := planets[11]
	var ship := Ship.new()
	ship.match_reference(planets)
	var limits: ShipLimits = _main.get_node("Ship").get_limits()
	var seconds := 0.0
	while seconds < 600.0 and goal.altitude(ship.x, ship.y, ship.z) > 100000.0:
		var toward := Vector3(goal.x - ship.x, goal.y - ship.y, goal.z - ship.z).normalized()
		ship.orientation = Quaternion(Basis.looking_at(toward))
		ship.step(1.0, 0.0, 0.0, 0.0, limits, DT, true, planets)
		Bodies.advance(planets, DT)
		seconds += DT
	_check(seconds < 600.0, "to %s in %f s, %f left" % [goal.name, seconds,
			goal.altitude(ship.x, ship.y, ship.z)])

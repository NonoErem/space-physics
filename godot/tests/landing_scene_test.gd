# Lands and takes off in the real scene, using key presses.
# Run: godot --headless --path godot --script res://tests/landing_scene_test.gd
extends SceneTree

const ErrorCounter := preload("res://tests/error_counter.gd")

var _errors := ErrorCounter.new()
var _main: Node
var _frames := 0
var _stage := 0
var _since := 0
var _failures := 0
var _moon_start: Vector3


func _initialize() -> void:
	OS.add_logger(_errors)
	var scene: PackedScene = load("res://main.tscn")
	_main = scene.instantiate()
	root.add_child(_main)


func _check(passed: bool, what: String) -> void:
	print("%s: %s" % ["PASS" if passed else "FAIL", what])
	if not passed:
		_failures += 1


func _hold(code: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _tap(code: Key) -> void:
	_hold(code, true)
	_hold(code, false)


func _sky() -> Color:
	return (_main.get_node("WorldEnvironment") as WorldEnvironment).environment.background_color


func _next() -> void:
	_stage += 1
	_since = _frames


func _physics_process(_delta: float) -> bool:
	if _errors.count > 0:
		printerr("FAIL: engine or script error, see above")
		quit(1)
		return true
	_frames += 1
	var elapsed := _frames - _since
	var ship: Node3D = _main.get_node("Ship")
	var state: RefCounted = ship.get_state()
	var ground: Node3D = _main.get("_ground")
	var label: Label = _main.get_node("Hud/Label")
	match _stage:
		0:
			if elapsed < 5:
				return false
			_check(_sky().b < 0.05, "black sky above the air")
			var planet: RefCounted = ship.planets[1]
			state.y = planet.y + planet.radius + ship.ground_clearance + 8.0
			_main.call("_set_seated", true)
			_hold(KEY_CTRL, true)
			_next()
		1:
			if state.landed_on == null and elapsed < 600:
				return false
			_hold(KEY_CTRL, false)
			_check(state.landed_on == ship.planets[1], "Ctrl lands the ship")
			_next()
		2:
			if elapsed < 5:
				return false
			_check(ground.visible, "the detailed ground is drawn")
			_check(not (_main.get("_planet_meshes")[1] as Node3D).visible, "instead of the plain sphere")
			_check(label.text.contains("LANDED"), "the screen says so")
			_check(_sky().b > 0.5, "blue sky on the ground: %s" % _sky())
			_check(label.text.contains("Air 100%"), "and the screen shows the air")
			_tap(KEY_SPACE)
			_hold(KEY_UP, true)
			_next()
		3:
			if elapsed < 30:
				return false
			_hold(KEY_UP, false)
			_check(not ship.cruising and _main.get("_throttle") == 0.0 and ship.get_speed() < 1e-6,
					"no cruise or throttle while landed")
			_tap(KEY_R)
			_check(not _main.get("_seated"), "can stand up while landed")
			_hold(KEY_SHIFT, true)  # not seated: must not take off
			_next()
		4:
			if elapsed < 30:
				return false
			_hold(KEY_SHIFT, false)
			_check(state.landed_on != null, "thrusters do nothing on foot")
			(_main.get("_character") as Node3D).position.z = -2.5  # next to the seat
			_tap(KEY_R)
			_hold(KEY_SHIFT, true)
			_next()
		5:
			if elapsed < 120:
				return false
			_hold(KEY_SHIFT, false)
			_check(state.landed_on == null and state.height_above(ship.planets[1], ship.get_limits()) > 10.0,
					"Shift takes off")
			state.y += 30000.0
			_next()
		6:
			if elapsed < 5:
				return false
			_check(not ground.visible and (_main.get("_planet_meshes")[1] as Node3D).visible,
					"high up the plain sphere returns")
			ship.match_reference()
			_tap(KEY_G)
			_next()
		7:
			if elapsed < 5:
				return false
			_check(label.text.contains("ORBIT GUIDE") and label.text.contains("Nose: hold")
					and label.text.contains("raise to 100%"), "assist off shows the orbit guide")
			var level: Quaternion = state.orientation
			state.orientation = level * Quaternion(Vector3.FORWARD, PI)
			_main.call("_draw_hud")
			_check(label.text.contains("level the wings first") and not label.text.contains("Nose: hold"),
					"upside down, only the wings are advised")
			state.orientation = level
			var planet: RefCounted = ship.planets[1]
			var r: float = planet.radius + planet.altitude(state.x, state.y, state.z)
			state.vx = planet.vx
			state.vy = planet.vy
			state.vz = planet.vz - sqrt(planet.surface_gravity * planet.radius * planet.radius / r)
			_next()
		8:
			if elapsed < 5:
				return false
			_check(label.text.contains("IN ORBIT"), "and says when the ship is in orbit")
			ship.assisted = true
			_main.call("_draw_hud")
			_check(label.text.contains("Assist is braking"), "assist on in orbit warns instead")
			var moon: RefCounted = ship.planets[3]
			state.x = moon.x
			state.y = moon.y + moon.radius + 3000.0
			state.z = moon.z
			state.vx = moon.vx
			state.vy = moon.vy
			state.vz = moon.vz
			_main.set("_throttle", 0.0)
			_moon_start = Vector3(moon.x, moon.y, moon.z)
			_next()
		9:
			if elapsed < 120:
				return false
			var moon: RefCounted = ship.planets[3]
			var offset := Vector3(state.x - moon.x, state.y - moon.y, state.z - moon.z)
			_check(Vector3(moon.x, moon.y, moon.z).distance_to(_moon_start) > 700.0, "the game moves the moon")
			_check(offset.distance_to(Vector3(0, moon.radius + 3000.0, 0)) < 1.0,
					"and the ship with it: %s" % offset)
			quit(0 if _failures == 0 else 1)
	return false

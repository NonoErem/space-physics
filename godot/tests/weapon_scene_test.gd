# The hand gun in the running game: aboard, outside, its targets and the objects
# it hits. Run headless:
# godot --headless --fixed-fps 60 --path godot --script res://tests/weapon_scene_test.gd
extends SceneTree

const ErrorCounter := preload("res://tests/error_counter.gd")
const LooseBody := preload("res://loose_body.gd")
const Gun := preload("res://gun.gd")

const FLOOR := -1.3
const GROUND := -4.0

var _failures := 0
var _errors := ErrorCounter.new()
var _main: Node
var _steps: Array[Callable] = []
var _step := 0
var _frames := 0  # in this step
var _total := 0
var _body: LooseBody


func _initialize() -> void:
	OS.add_logger(_errors)
	_main = load("res://main.tscn").instantiate()
	root.add_child(_main)
	_steps = [_aboard, _floating, _hit_ball, _land.bind(1), _go_out, _targets, _hit_object, _hands, _take_off,
			_land.bind(3), _go_out, _leaves_thimble]


func _physics_process(_delta: float) -> bool:
	_total += 1
	if _errors.count > 0 or _errors.script_count > 0 or _total > 6000:
		print("FAIL: errors, or the test did not finish (step %d)" % _step)
		quit(1)
		return true
	if _total < 5:
		return false
	if _steps[_step].call():
		_step += 1
		_frames = 0
		if _step == _steps.size():
			print("OK" if _failures == 0 else "FAIL: %d check(s)" % _failures)
			quit(0 if _failures == 0 else 1)
			return true
	else:
		_frames += 1
	return false


func _check(passed: bool, what: String) -> void:
	if not passed:
		_failures += 1
		print("FAIL ", what)


func _ship() -> Node3D:
	return _main.get_node("Ship")


func _character() -> CharacterBody3D:
	return _main.get("_character")


func _gun() -> Gun:
	return _main.get("_gun")


func _text() -> String:
	return _main.get_node("Hud/Label").text


func _press(code: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = true
	_main.call("_unhandled_key_input", event)


func _click() -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	_character().call("_unhandled_input", event)


func _stand(at: Vector3, yaw: float, pitch: float) -> void:
	_character().position = at
	_character().velocity = Vector3.ZERO
	_character().rotation = Vector3(0.0, deg_to_rad(yaw), 0.0)
	_character().camera.rotation = Vector3(deg_to_rad(pitch), 0.0, 0.0)


# Turns the player so that the middle of the view is on a point.
func _aim_at(point: Vector3) -> void:
	var camera: Camera3D = _character().camera
	var towards := point - camera.global_position
	_character().rotation.y = atan2(-towards.x, -towards.z)
	camera.rotation.x = atan2(towards.y, Vector2(towards.x, towards.z).length())


func _aboard() -> bool:
	match _frames:
		0:
			_press(KEY_Q)
			_check(_gun().drawn, "drawn")
			_stand(Vector3(0.0, FLOOR + 0.01, 3.0), 90.0, 0.0)  # facing a side wall
		20:
			_check("Pistol: 8 g at 400 m/s" in _text(), _text())
			_check(_main.get("_crosshair").visible, "with a mark to aim with")
			_click()
		30:
			_check(_gun().report.begins_with("Last shot: hit the cabin"), _gun().report)
			_check(Vector2(_character().velocity.x, _character().velocity.z).length() < 0.01,
					"the floor takes the recoil: %s" % _character().velocity)
			return true
	return false


func _floating() -> bool:
	match _frames:
		0:
			var state: RefCounted = _ship().get_state()
			var cradle: RefCounted = _ship().planets[1]
			state.landed_on = null
			state.x = cradle.x
			state.y = cradle.y + cradle.radius + 60000.0
			state.z = cradle.z
			state.vx = cradle.vx + sqrt(cradle.surface_gravity * cradle.radius * cradle.radius / (cradle.radius + 60000.0))
			state.vy = cradle.vy
			state.vz = cradle.vz
			_ship().assisted = false
			_main.set("_throttle", 0.0)
			_press(KEY_H)
			_stand(Vector3(0.0, -0.9, 3.0), 0.0, 0.0)
			_press(KEY_2)
		60:
			_check(_character().is_floating() and _gun().weapon().name == "heavy launcher", "floating, launcher")
			_click()
			_check(absf(_character().velocity.z - 0.375) < 0.02, "pushed back: %s" % _character().velocity)
			_click()
			_check(absf(_character().velocity.z - 0.375) < 0.02, "not ready again yet")
		70:
			_press(KEY_PERIOD)
		90:
			_check(_ship().time_warp().factor() > 1, "time warp, %s" % _main.get("_warp_message"))
			_stand(Vector3(0.0, -0.9, 3.0), 0.0, 0.0)
			var before := _gun().shots.size()
			_click()
			_check(_gun().shots.size() <= before and _character().velocity.length() < 0.001,
					"no shot, no recoil in time warp: %s" % _character().velocity)
			_press(KEY_COMMA)
		95:
			_check(_ship().time_warp().factor() == 1, "normal time")
			_press(KEY_1)
		150:
			_click()
			_check(absf(_character().velocity.z - 0.04) < 0.005, "the pistol hardly: %s" % _character().velocity)
			return true
	return false


func _hit_ball() -> bool:
	match _frames:
		0:
			_body = _main.get("_aboard").bodies()[0]
			_body.position = Vector3(0.0, -0.2, -1.0)
			_body.linear_velocity = Vector3.ZERO
			_body.angular_velocity = Vector3.ZERO
			_stand(Vector3(0.0, -0.9, 1.5), 0.0, 0.0)
		30:  # the gun is ready again
			_aim_at(_body.global_position)
			_click()
		37:
			_check(_gun().report.begins_with("Last shot: hit the ball"), _gun().report)
			_check(_body.linear_velocity.z < -1.0, "knocked away: %s" % _body.linear_velocity)
			_press(KEY_H)
			return true
	return false


func _land(planet: int) -> bool:
	var state: RefCounted = _ship().get_state()
	if _frames == 0:
		var body: RefCounted = _ship().planets[planet]
		state.landed_on = null
		state.x = body.x
		state.y = body.y + body.radius + 4.0
		state.z = body.z
		_ship().match_reference()
	if _frames < 40:
		return false
	_check(state.landed_on == _ship().planets[planet], "landed")
	return true


func _go_out() -> bool:
	if _frames == 0:
		_character().position = Vector3(0.0, -1.29, 4.3)
		_press(KEY_F)
	if _frames < 40:
		return false
	_check(_main.get("_on_planet") != null and _gun().has_targets(), "outside, with the targets")
	return true


func _targets() -> bool:
	# From the firing line, level, at each target in turn with each gun.
	var shot := _frames / 90
	if shot == 6:
		return true
	var target := shot % 3
	var distance: float = Gun.TARGET_DISTANCES[target]
	match _frames % 90:
		0:
			_press(KEY_1 if shot < 3 else KEY_2)
			_stand(Vector3(Gun.RANGE_AT.x + Gun.RANGE_STEP * target, GROUND + 0.01, Gun.RANGE_AT.y), 180.0, 0.0)
		30:
			_click()
		89:
			_check("hit the target at %d m" % distance in _gun().report, _gun().report)
			_check("below the line of aim" in _gun().report and _gun().report in _text(), _text())
			_check(_character().velocity.length() < 0.05, "standing: %s" % _character().velocity)
			print(_gun().report.replace("\n", "; "))
	return false


# A crate taken off the rack, set down, and shot.
func _hit_object() -> bool:
	var loose: Node3D = _main.get("_loose")
	match _frames:
		0:
			_stand(Vector3(4.2, GROUND, 7.7), 0.0, -32.0)
		10:
			_press(KEY_E)
			_check(loose.held != null and not _gun().drawn, "put away to take things")
			_stand(Vector3(2.0, GROUND, 12.0), 180.0, -35.0)
		20:
			_press(KEY_E)
			_check(loose.held == null and loose.bodies().size() == 1, "set down")
		90:
			_body = loose.bodies()[0]
			_press(KEY_Q)
			_press(KEY_2)
			# From far enough that the shot does not pin it to the ground.
			_stand(Vector3(_body.global_position.x, GROUND, _body.global_position.z + 7.0), 0.0, 0.0)
		120:
			_aim_at(_body.global_position)
			_click()
		126:
			_check(_gun().report.begins_with("Last shot: hit the %s" % _body.kind.name), _gun().report)
			_check(_body.linear_velocity.length() > 0.5, "knocked: %s" % _body.linear_velocity)
			return true
	return false


# Drawing lets go of what is held, and taking something puts the gun away.
func _hands() -> bool:
	match _frames:
		0:
			_press(KEY_Q)  # away
			var loose: Node3D = _main.get("_loose")
			loose.held = loose.bodies()[0]
			loose.held.set_held(true)
			_press(KEY_Q)
			_check(_gun().drawn and loose.held == null, "dropped to draw")
		10:
			return true
	return false


func _take_off() -> bool:
	if _frames == 0:
		_stand(Vector3(0.0, GROUND, 9.5), 0.0, 0.0)
		_press(KEY_F)
		var state: RefCounted = _ship().get_state()
		state.landed_on = null
		state.y += 50.0
		_ship().match_reference()
	if _frames < 5:
		return false
	_check(not _gun().has_targets() and _gun().shots.is_empty(), "gone once the ship has left")
	return true


# The pistol is faster than Thimble's speed of escape.
func _leaves_thimble() -> bool:
	match _frames:
		0:
			_press(KEY_1)
			if not _gun().drawn:
				_press(KEY_Q)
			_stand(Vector3(0.0, GROUND + 0.01, 12.0), 180.0, 5.0)
		30:
			_click()
		700:
			_check(_gun().report == "Last shot: left Thimble for good" and _gun().shots.is_empty(),
					"%s, %d in flight" % [_gun().report, _gun().shots.size()])
			return true
	return false

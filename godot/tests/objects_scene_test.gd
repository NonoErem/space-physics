# Loose objects in the running game: taking, falling, bouncing, throwing,
# stacking and pushing. Run headless:
# godot --headless --fixed-fps 60 --path godot --script res://tests/objects_scene_test.gd
extends SceneTree

const ErrorCounter := preload("res://tests/error_counter.gd")
const LooseBody := preload("res://loose_body.gd")

const GROUND := -4.0

var _failures := 0
var _errors := ErrorCounter.new()
var _main: Node
var _steps: Array[Callable] = []
var _step := 0
var _frames := 0  # in this step
var _total := 0
var _bodies: Array[LooseBody] = []  # dropped by the present step
var _peak := 0.0
var _landed: Dictionary[int, int] = {}  # frame each dropped body came down


func _initialize() -> void:
	OS.add_logger(_errors)
	_main = load("res://main.tscn").instantiate()
	root.add_child(_main)
	_steps = [_land.bind(1), _go_out, _take_and_put, _throw, _drop.bind(1), _bounce, _stack, _push,
			_hard_throws, _sheets, _close_up, _take_off, _land.bind(3), _go_out, _drop.bind(3)]


func _physics_process(_delta: float) -> bool:
	_total += 1
	if _errors.count > 0 or _errors.script_count > 0 or _total > 8000:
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


func _loose() -> Node3D:
	return _main.get("_loose")


func _character() -> CharacterBody3D:
	return _main.get("_character")


func _key(code: Key, pressed: bool) -> InputEventKey:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = pressed
	return event


func _press(code: Key) -> void:
	_main.call("_unhandled_key_input", _key(code, true))


func _hold(code: Key, pressed: bool) -> void:
	Input.parse_input_event(_key(code, pressed))


func _click() -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	_character().call("_unhandled_input", event)


# Stands here, looking this way (degrees: 0 towards the ship's nose, down below 0).
func _stand(at: Vector3, turn: float, tilt: float) -> void:
	var character := _character()
	character.position = at
	character.velocity = Vector3.ZERO
	character.rotation.y = deg_to_rad(turn)
	character.camera.rotation.x = deg_to_rad(tilt)


# Puts a new object of a kind into the world.
func _place(kind: int, at: Vector3) -> LooseBody:
	var body: LooseBody = _loose().call("_add", _loose().kinds[kind])
	body.position = at
	return body


func _clear_bodies() -> void:
	for body: LooseBody in _loose().bodies().duplicate():
		_loose().call("_remove", body)
	_bodies.clear()


func _land(planet: int) -> bool:
	var ship: Node3D = _main.get_node("Ship")
	var state: RefCounted = ship.get_state()
	if _frames == 0:
		var body: RefCounted = ship.planets[planet]
		state.landed_on = null
		state.x = body.x
		state.y = body.y + body.radius + 4.0
		state.z = body.z
		ship.match_reference()
	if _frames < 40:
		return false
	_check(state.landed_on == ship.planets[planet], "landed")
	return true


func _go_out() -> bool:
	if _frames == 0:
		_character().position = Vector3(0.0, -1.29, 4.3)
		_press(KEY_F)
	if _frames < 40:
		return false
	_check(_main.get("_on_planet") != null and _loose().is_set_up(), "outside, with the rack")
	return true


func _take_and_put() -> bool:
	var prompt: Label = _main.get("_prompt")
	var label: Label = _main.get_node("Hud/Label")
	match _frames:
		0:  # in front of the second stand, looking down at it
			_stand(Vector3(4.2, GROUND, 7.7), 0.0, -32.0)
		10:
			_check("take a crate" in prompt.text, "the rack's prompt: " + prompt.text)
			_press(KEY_E)
			_check(_loose().held != null and _loose().held.kind.name == "crate", "takes a crate")
		20:
			_check("Holding the crate: 10 kg, weighs 98.0 N" in label.text, label.text)
			_check("put down" in prompt.text, prompt.text)
			_stand(Vector3(0.0, GROUND, 13.0), 180.0, -30.0)
		30:
			_check(_loose().held.position.distance_to(_character().position) < 2.0, "it comes along")
			_press(KEY_E)
			_check(_loose().held == null and _loose().bodies().size() == 1, "put down")
		120:
			var crate: LooseBody = _loose().bodies()[0]
			_check(absf(crate.position.y - (GROUND + 0.25)) < 0.03, "rests on the ground: %s" % crate.position)
			# Look at it and pick it up again.
			_stand(Vector3(crate.position.x, GROUND, crate.position.z - 1.0), 180.0, -55.0)
		130:
			_check("pick up the crate" in prompt.text, prompt.text)
			_press(KEY_E)
			_check(_loose().held != null and _loose().bodies().size() == 1, "picked up, the same one")
			_press(KEY_F)  # too far to get in
			_check(_main.get("_on_planet") != null and _loose().held != null, "still holding")
			_press(KEY_E)
		140:
			_clear_bodies()
			return true
	return false


func _throw() -> bool:
	match _frames:
		0:
			_stand(Vector3(4.2, GROUND, 7.7), 0.0, -32.0)
		5:
			_press(KEY_E)  # a crate
			_stand(Vector3(0.0, GROUND, 13.0), 180.0, 30.0)  # away from the ship, upwards
		10:
			_click()
			_check(_loose().held == null, "thrown")
		15:
			var crate: LooseBody = _loose().bodies()[0]
			var speed := crate.linear_velocity.length()
			_check(absf(speed - crate.kind.throw_speed()) < 1.0, "at the throwing speed: %f" % speed)
		240:
			var crate: LooseBody = _loose().bodies()[0]
			# About v^2 sin(60) / g = 2.7 m, and a bit more for leaving high up.
			var far := crate.position.z - 13.0
			_check(far > 2.5 and far < 7.0 and crate.position.y < GROUND + 0.3, "a crate lands %f m on" % far)
			_clear_bodies()
			return true
	return false


# Lets one of each fall 6 m and notes when each arrives.
func _drop(planet: int) -> bool:
	if _frames == 0:
		_clear_bodies()
		_landed.clear()
		_stand(Vector3(0.0, GROUND, 12.0), 180.0, 0.0)
		for i in 4:
			_bodies.append(_place(i, Vector3(-3.0 + 2.0 * i, GROUND + 6.0, 20.0)))
		return false
	for i in 4:
		if not _landed.has(i) and _bodies[i].position.y - _bodies[i].kind.size.y / 2.0 < GROUND + 0.05:
			_landed[i] = _frames
	if _frames < 400:
		return false
	var times: Array[float] = []
	for i in 4:
		times.append(_landed.get(i, 9999) / 60.0)
	print("6 m fall on planet %d, s: ball %.2f, crate %.2f, block %.2f, sheet %.2f" % [planet, times[0], times[1], times[2], times[3]])
	var vacuum := sqrt(2.0 * 6.0 / (9.8 if planet == 1 else 1.6))
	if planet == 1:
		_check(absf(times[2] - vacuum) < 0.1, "the block is hardly slowed")
		_check(times[3] > 1.7 and times[3] > times[1] + 0.5, "air holds the sheet back")
	else:
		for time in times:
			_check(absf(time - vacuum) < 0.1, "no air, all fall alike: %f, %f" % [time, vacuum])
	for body in _bodies:
		# The ball may still be bouncing.
		_check(body.position.y > GROUND - 0.05 and (body.kind.is_sphere or absf(body.linear_velocity.y) < 0.5),
				"%s stays on the ground: %s" % [body.kind.name, body.position])
	_clear_bodies()
	return true


func _bounce() -> bool:
	if _frames == 0:
		_bodies = [_place(0, Vector3(0.0, GROUND + 3.0, 20.0)), _place(2, Vector3(2.0, GROUND + 3.0, 20.0))]
		_peak = 0.0
		_landed.clear()
		return false
	for i in 2:
		var bottom := _bodies[i].position.y - _bodies[i].kind.size.y / 2.0 - GROUND
		if bottom < 0.05:
			_landed[i] = _frames
		if _landed.has(i) and i == 0:
			_peak = maxf(_peak, bottom)
	if _frames < 180:
		return false
	var block := _bodies[1].position.y - _bodies[1].kind.size.y / 2.0 - GROUND
	print("rebound of the ball from 2.9 m: %.2f m" % _peak)
	_check(_peak > 0.5 and _peak < 2.5, "the ball bounces")
	_check(absf(block) < 0.03, "the block does not")
	_clear_bodies()
	return true


func _stack() -> bool:
	if _frames == 0:
		for i in 3:
			_bodies.append(_place(1, Vector3(0.0, GROUND + 0.3 + 0.55 * i, 20.0)))
	if _frames < 300:
		return false
	for i in 3:
		_check(_bodies[i].position.distance_to(Vector3(0.0, GROUND + 0.25 + 0.5 * i, 20.0)) < 0.1,
				"crates stack: %d at %s" % [i, _bodies[i].position])
	_clear_bodies()
	return true


# Walks into a ball, a crate and the block.
func _push() -> bool:
	var which: Array[int] = [0, 1, 2]
	var run := _frames / 200
	var at := _frames % 200
	if run == which.size():
		_clear_bodies()
		return true
	if at == 0:
		_clear_bodies()
		_stand(Vector3(0.0, GROUND, 14.0), 180.0, 0.0)  # facing +Z
		_bodies = [_place(which[run], Vector3(0.0, GROUND + 0.3, 16.0))]
	elif at == 40:
		_hold(KEY_W, true)
	elif at == 160:
		_hold(KEY_W, false)
		var moved := _bodies[0].position.z - 16.0
		var walked := _character().position.z - 14.0
		print("pushing the %s for 2 s: it moved %.2f m, the player %.2f m" % [_bodies[0].kind.name, moved, walked])
		_check(moved > (0.1 if run == 2 else 0.5), "%s gives way" % _bodies[0].kind.name)
		_check(walked > 1.0 and _character().position.y < GROUND + 0.7, "and the player goes on")
	return false


# The ball, harder than any throw, must never end up under the ground.
func _hard_throws() -> bool:
	if _frames == 0:
		var ways: Array[Vector3] = [Vector3(0, -25, 0), Vector3(10, -10, 0), Vector3(0, -10, 0),
				Vector3(18, -3, 0)]
		for i in ways.size():
			var ball := _place(0, Vector3(-10.0, -2.5, 20.0 + 2.0 * i))
			ball.linear_velocity = ways[i]
			_bodies.append(ball)
		_bodies = _bodies.slice(_bodies.size() - ways.size())
		return false
	if _frames < 300:
		return false
	for ball in _bodies:
		_check(is_instance_valid(ball) and ball.position.y > GROUND - 0.1, "the ball stays above ground")
	_clear_bodies()
	_bodies.clear()
	return true


# The thin sheet, tilted or thrown downwards, must stay above the ground.
func _sheets() -> bool:
	if _frames == 0:
		_clear_bodies()
		for i in 16:
			var sheet := _place(3, Vector3(-12.0 + 1.5 * i, GROUND + 3.0, 22.0))
			sheet.rotation = Vector3(0.2 * i, 0.3 * i, 0.17 * i)
			if i % 2 == 1:
				sheet.linear_velocity = Vector3(0.0, -2.0 - i, float(i % 5))
			_bodies.append(sheet)
		return false
	if _frames < 400:
		return false
	for sheet in _bodies:
		_check(is_instance_valid(sheet) and sheet.position.y > GROUND - 0.03,
				"the sheet stays above ground")
	_clear_bodies()
	return true


# Letting go while looking down, or against the ship, must not fling the player.
func _close_up() -> bool:
	var kind: int = [1, 3][_frames / 200 % 2]
	var run := _frames / 200
	var at := _frames % 200
	# Open ground looking down, then facing a rear foot of the ship.
	var spots: Array = [[Vector3(0.0, GROUND, 14.0), 180.0, -60.0], [Vector3(0.0, GROUND, 14.0), 180.0, -75.0],
			[Vector3(2.2, GROUND, 2.6), 180.0, -10.0], [Vector3(2.2, GROUND, 2.6), 180.0, -50.0]]
	if run == spots.size() * 2:
		return true
	var spot: Array = spots[run / 2]
	if at == 0:
		_clear_bodies()
		_stand(spot[0], spot[1], spot[2])
	elif at == 20:
		_loose().held = _place(kind, _character().position + Vector3(0.0, 1.0, -1.0))
		_loose().held.set_held(true)
	elif at == 30:
		_press(KEY_E)
		_bodies = [_loose().bodies()[0]]
	elif at == 150:
		var moved := _character().position.distance_to(spot[0])
		_check(moved < 0.3, "letting go (kind %d, spot %d) moved the player %f m" % [kind, run / 2, moved])
		_check(_loose().held != null or _bodies[0].position.y > GROUND - 0.03, "and it is above ground")
		_loose().discard_held()
		_clear_bodies()
	return false


func _take_off() -> bool:
	var ship: Node3D = _main.get_node("Ship")
	var state: RefCounted = ship.get_state()
	if _frames == 0:
		_place(1, Vector3(0.0, GROUND + 0.3, 20.0))
		_stand(Vector3(0.0, GROUND, 9.5), 0.0, 0.0)
		_press(KEY_F)
		_check(_main.get("_on_planet") == null and _loose().bodies().size() == 1, "they stay while landed")
		state.landed_on = null
		state.y += 50.0
		ship.match_reference()
	if _frames < 5:
		return false
	_check(not _loose().is_set_up() and _loose().bodies().is_empty(), "gone once the ship has left")
	return true

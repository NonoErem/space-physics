# The player on foot: first-person walking, in the ship under its own gravity
# (or floating without it), or outside under a planet's. The node is at the feet. It only moves while
# active.
extends CharacterBody3D

const Surface := preload("res://core/surface.gd")
const Outdoors := preload("res://outdoors.gd")
const Planet := preload("res://core/planet.gd")
const ObjectKind := preload("res://core/object_kind.gd")
const Cabin := preload("res://core/cabin.gd")
const ShipNode := preload("res://ship_node.gd")
const Interior := preload("res://interior.gd")
const LooseBody := preload("res://loose_body.gd")
const CabinBody := preload("res://cabin_body.gd")

# A click while the mouse looks around, which does nothing else here.
signal clicked
const SUNK := 0.5  # m below the ground: something went wrong
const UNSPENT := 0.6  # m/s a walker keeps beyond how fast they really move

const SHIP_GRAVITY := 9.8
const INSIDE_LAYER := 1  # physics layer of the ship's inside
const INSIDE_MASK := INSIDE_LAYER | 8  # and of the loose objects aboard
# The middle of the player stays at least this far inside the walls.
const CABIN_HALF := Vector2(2.0 - RADIUS, 5.0 - RADIUS)  # x and z
const RADIUS := 0.3
const HEIGHT := 1.8
const EYE_HEIGHT := 1.7
const LOOK_SPEED := 0.0025  # radians per pixel of mouse movement
const MAX_PITCH := 1.5
const NEAR := Interior.NEAR

var camera := Camera3D.new()
var zoom := 1.0  # how much the view is magnified: looking turns as much slower
var ship: ShipNode  # the one aboard; null walks under plain cabin gravity
var _walking_light := false  # generator off, and standing on the floor
# Outside: the gravity of the planet underfoot. 0 in the ship.
var planet_gravity := 0.0
# The last jump outside: highest the feet got (m) and how long it took (s).
var jump_height := 0.0
var jump_time := 0.0
var jumping := false
var _jump_from := 0.0
var _jump_held := false
var _ground_radius := 0.0  # outside: the planet's
var _ground_height := 0.0  # and where its ground is under the ship's centre

var active := false:
	set(value):
		active = value
		velocity = Vector3.ZERO
		_capture_mouse(value)


func _init() -> void:
	collision_layer = 0  # nothing needs to bump into the player
	wall_min_slide_angle = 0.0  # slide along a wall even when nearly head-on
	platform_floor_layers = 0  # standing on a moving object does not fling
	collision_mask = INSIDE_MASK
	var capsule := CapsuleShape3D.new()
	capsule.radius = RADIUS
	capsule.height = HEIGHT
	var collision := CollisionShape3D.new()
	collision.shape = capsule
	collision.position.y = HEIGHT / 2.0
	add_child(collision)

	camera.position.y = EYE_HEIGHT
	camera.near = NEAR
	camera.far = 2000000.0
	add_child(camera)


# CharacterBody3D.move_and_slide() moves the body by `velocity` and slides it
# along whatever it hits.
func _physics_process(delta: float) -> void:
	if not active:
		return
	# Physical keys: the same positions on any layout (ZQSD on AZERTY).
	var input := Vector2(
		float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A)),
		float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W)),
	).limit_length()
	var walk := basis * Vector3(input.x, 0.0, input.y) * Surface.WALK_SPEED
	if planet_gravity > 0.0:
		_move_outside(Vector2(walk.x, walk.z), delta)
		return
	if is_floating():
		var meant := _move_floating(walk, delta)
		_bump(meant, delta)
		_stay_aboard()
		return
	motion_mode = CharacterBody3D.MOTION_MODE_GROUNDED
	velocity.x = walk.x
	velocity.z = walk.z
	velocity.y = 0.0 if is_on_floor() else velocity.y - SHIP_GRAVITY * delta
	var meant := velocity
	move_and_slide()
	_bump(meant, delta)
	_stay_aboard()


# A sudden change of velocity, such as a gun's recoil. On their feet, the player
# takes it up through the floor.
func kick(change: Vector3) -> void:
	var airborne := planet_gravity > 0.0 and not is_on_floor()
	if airborne or (is_floating() and not _walking_light):
		velocity += change


# On the floor with the generator off, rather than floating.
func walks_light() -> bool:
	return is_floating() and _walking_light


# In the ship with its gravity generator off.
func is_floating() -> bool:
	return planet_gravity == 0.0 and ship != null and not ship.generator_on()


# Whatever the ship's motion makes of it: walking when that presses one to the
# floor, else drifting, and pushing off what is near.
# Returns the velocity before anything was run into.
func _move_floating(walk: Vector3, delta: float) -> Vector3:
	var felt := ship.cabin_acceleration(position + Vector3.UP * HEIGHT / 2.0, velocity)
	var down := -felt.y
	var held := Input.is_physical_key_pressed(KEY_SPACE)
	var pressed := held and not _jump_held
	_jump_held = held
	_walking_light = down >= Cabin.WALKABLE and velocity.y <= 0.0 and _near(Vector3.DOWN, 0.05)
	if _walking_light:
		var level := Surface.walk(Vector2(velocity.x, velocity.z), Vector2(walk.x, walk.z), down, delta)
		velocity = Vector3(level.x, -0.1, level.y) + Vector3(felt.x, 0.0, felt.z) * delta
		if pressed:
			velocity.y = Surface.JUMP_SPEED
	else:
		velocity += felt * delta
		var wish := walk / Surface.WALK_SPEED
		wish.y = float(held) - float(Input.is_physical_key_pressed(KEY_CTRL))
		velocity = Cabin.push_off(velocity, wish.limit_length(), Input.is_physical_key_pressed(KEY_C),
				delta, _within_reach())
	motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	var meant := velocity
	move_and_slide()
	# What was run into stops that part of the motion. Loose objects give way
	# instead: see _bump.
	velocity = meant
	for i in get_slide_collision_count():
		var contact := get_slide_collision(i)
		if contact.get_collider() is LooseBody:
			continue
		var normal := contact.get_normal()
		velocity -= normal * minf(velocity.dot(normal), 0.0)
	return meant


# Whether the ship itself is that close that way. Loose objects do not count.
func _near(direction: Vector3, distance: float) -> bool:
	collision_mask = INSIDE_LAYER
	var found := test_move(global_transform, direction * distance)
	collision_mask = INSIDE_MASK
	return found


# Something solid close enough to push off or hold on to.
func _within_reach() -> bool:
	for direction: Vector3 in [Vector3.DOWN, Vector3.UP, Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD, Vector3.BACK]:
		if _near(direction, Cabin.REACH):
			return true
	return false


# A heavy thing squeezing the player must not push them through a wall.
func _stay_aboard() -> void:
	position = Vector3(clampf(position.x, -CABIN_HALF.x, CABIN_HALF.x),
			clampf(position.y, Interior.FLOOR - 0.01, 1.3 - HEIGHT),
			clampf(position.z, -CABIN_HALF.y, CABIN_HALF.y))


# Aboard, the player and loose objects knock into each other. Floating, both get
# the same impulse in opposite directions. On their feet, the player pushes no
# harder than they grip, and stands firm.
func _bump(meant: Vector3, delta: float) -> void:
	var query := PhysicsShapeQueryParameters3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = RADIUS + 0.03
	capsule.height = HEIGHT + 0.06
	query.shape = capsule
	var footing := 0.0  # gravity towards the floor, when standing on it
	if not is_floating():
		footing = SHIP_GRAVITY
	elif _walking_light:
		footing = -ship.cabin_acceleration(position, Vector3.ZERO).y
	query.transform = Transform3D(Basis.IDENTITY, global_position + Vector3.UP * HEIGHT / 2.0)
	query.collision_mask = CabinBody.CABIN_LAYER
	for hit in get_world_3d().direct_space_state.intersect_shape(query, 4):
		var body := hit["collider"] as LooseBody
		if body == null:
			continue
		var nearest := global_position + Vector3.UP * clampf(body.global_position.y - global_position.y,
				RADIUS, HEIGHT - RADIUS)
		var away := (body.global_position - nearest).normalized()
		var closing := (meant - body.linear_velocity).dot(away)
		if footing > 0.0:
			var push := ObjectKind.push_impulse(closing, body.mass, footing, delta)
			if push > 0.0:
				body.apply_central_impulse(away * push)
			continue
		var impulse := ObjectKind.bump_impulse((velocity - body.linear_velocity).dot(away), body.mass)
		if impulse > 0.0:
			body.apply_central_impulse(away * impulse)
			velocity -= away * impulse / ObjectKind.PLAYER_MASS


# Under a planet's gravity: feet grip less when light, mid-air nothing steers.
func _move_outside(wanted: Vector2, delta: float) -> void:
	var held := Input.is_physical_key_pressed(KEY_SPACE)
	var pressed := held and not _jump_held
	_jump_held = held
	if is_on_floor():
		var level := Surface.walk(Vector2(velocity.x, velocity.z), wanted, planet_gravity, delta)
		velocity = Vector3(level.x, 0.0, level.y)
		if pressed:
			velocity.y = Surface.JUMP_SPEED
			jumping = true
			jump_height = 0.0
			jump_time = 0.0
			_jump_from = position.y
	# Half the fall before moving and half after, which follows the true curve.
	var airborne := not is_on_floor() or velocity.y > 0.0
	if airborne:
		velocity.y -= planet_gravity * delta / 2.0
	var meant := Vector2(velocity.x, velocity.z).length()
	move_and_slide()
	if is_on_floor():  # in mid-air there is nothing to push from
		_push(wanted, delta)
	if airborne and not is_on_floor():
		velocity.y -= planet_gravity * delta / 2.0
	# Blocked or deflected: keep little more than the motion that happened. Not
	# none: against the hull, a first small step is lost, and speed must build up.
	if is_on_floor():
		var real := Vector2(get_real_velocity().x, get_real_velocity().z)
		var lost := Vector2(velocity.x, velocity.z) - real
		# Being shoved out of an overlap moves the player but gives no speed.
		var kept := (real + lost.limit_length(UNSPENT)).limit_length(meant)
		velocity.x = kept.x
		velocity.z = kept.y
	# The ground only pushes from one side: if pushed through it, come back up.
	var ground := _ground_height + Surface.ground_drop(_ground_radius, Vector2(position.x, position.z).length())
	if position.y < ground - SUNK:
		position.y = ground + 0.05
		velocity.y = 0.0
	if jumping:
		jump_time += delta
		jump_height = maxf(jump_height, position.y - _jump_from)
		jumping = not is_on_floor()
	var from_ship := Vector2(position.x, position.z)
	if from_ship.length() > Surface.RANGE:
		from_ship = Surface.within_range(from_ship)
		position.x = from_ship.x
		position.z = from_ship.y
		var out := from_ship.normalized()
		var outward := maxf(Vector2(velocity.x, velocity.z).dot(out), 0.0)
		velocity -= Vector3(out.x, 0.0, out.y) * outward


# Godot does not let a CharacterBody3D move other bodies: it only stops at them.
func _push(wanted: Vector2, delta: float) -> void:
	var pushed: Array[LooseBody] = []
	for i in get_slide_collision_count():
		var contact := get_slide_collision(i)
		var body := contact.get_collider() as LooseBody
		# Only from the side: standing on something does not push it.
		if body == null or body in pushed or contact.get_normal().y > 0.7:
			continue
		pushed.append(body)
		var away := -Vector3(contact.get_normal().x, 0.0, contact.get_normal().z).normalized()
		var closing := Vector3(wanted.x, 0.0, wanted.y).dot(away) - body.linear_velocity.dot(away)
		var impulse := ObjectKind.push_impulse(closing, body.mass, planet_gravity, delta)
		if impulse > 0.0:
			body.sleeping = false
			body.apply_central_impulse(away * impulse)


# Moves to a spot just above the ground outside the ship.
func go_outside(at: Vector3, planet: Planet) -> void:
	planet_gravity = planet.surface_gravity
	motion_mode = CharacterBody3D.MOTION_MODE_GROUNDED
	_ground_radius = planet.radius
	_ground_height = at.y - 0.05
	collision_mask = Outdoors.LAYER | LooseBody.LAYER
	_place(at)


func go_inside(at: Vector3) -> void:
	planet_gravity = 0.0
	collision_mask = INSIDE_MASK
	_walking_light = false
	_place(at)


# Standing still and facing the ship's nose.
func _place(at: Vector3) -> void:
	position = at
	velocity = Vector3.ZERO
	rotation = Vector3.ZERO
	camera.rotation = Vector3.ZERO
	jumping = false
	jump_height = 0.0
	jump_time = 0.0
	_jump_held = true  # a key already down does not jump


func _unhandled_input(event: InputEvent) -> void:
	if not active:
		return
	var motion := event as InputEventMouseMotion
	if motion != null and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var look := LOOK_SPEED / zoom
		rotation.y = wrapf(rotation.y - motion.relative.x * look, -PI, PI)
		camera.rotation.x = clampf(camera.rotation.x - motion.relative.y * look, -MAX_PITCH, MAX_PITCH)
	var key := event as InputEventKey
	if key != null and key.pressed and key.keycode == KEY_ESCAPE:
		_capture_mouse(false)
	var click := event as InputEventMouseButton
	if click != null and click.pressed:
		# The first click only takes the mouse back. Headless, there is none.
		if click.button_index == MOUSE_BUTTON_LEFT and (Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
				or DisplayServer.get_name() == "headless"):
			clicked.emit()
		_capture_mouse(true)


func _capture_mouse(captured: bool) -> void:
	if DisplayServer.get_name() == "headless":
		return
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if captured else Input.MOUSE_MODE_VISIBLE

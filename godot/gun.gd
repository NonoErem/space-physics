# The hand gun: drawing and firing it, the shots in flight with their trails, and
# the targets outside. In the ship's frame. Paths come from core/projectile.gd;
# here each stretch of them is checked for hits with a ray.
extends Node3D

const Weapon := preload("res://core/weapon.gd")
const WeaponList := preload("res://core/weapon_list.gd")
const Projectile := preload("res://core/projectile.gd")
const Planet := preload("res://core/planet.gd")
const ObjectKind := preload("res://core/object_kind.gd")
const Surface := preload("res://core/surface.gd")
const ShipNode := preload("res://ship_node.gd")
const Character := preload("res://character.gd")
const Interior := preload("res://interior.gd")
const Outdoors := preload("res://outdoors.gd")
const LooseBody := preload("res://loose_body.gd")
const CabinBody := preload("res://cabin_body.gd")

const MUZZLE := Vector3(0.15, -0.12, -0.6)  # from the eyes
const SIGHTED_AT := 100.0  # m, where it points when the sight is on nothing
const SIGHT_REACH := 300.0
const IN_HAND := Vector3(0.17, -0.16, -0.5) # where the gun is seen, from the eyes
const TARGET_DISTANCES: Array[float] = [25.0, 50.0, 100.0]
# The firing line, behind where one comes out; target i stands this far along +Z.
const RANGE_AT := Vector2(-8.0, 10.0)  # x and z
const RANGE_STEP := -2.5               # m between targets, sideways
const BOARD := Vector3(1.2, 1.2, 0.15)
const BOARD_HEIGHT := 1.5  # of its middle
const MOST_SHOTS := 40
const MOST_MARKS := 30
const TRAIL_POINTS := 600
const TRAIL_STAYS := 4.0     # s after the hit
const LONGEST := 600.0       # s in flight before a shot is forgotten
const FARTHEST := 100000.0   # m
const GONE_AT := 3000.0       # m, how far to see a shot off that will not return


class Shot:
	var projectile: Projectile
	var outside := false
	var planet: Planet        # outside: whose
	var start := Vector3.ZERO
	var aim := Vector3.ZERO   # direction it left in
	var trail := PackedVector3Array()
	var line := MeshInstance3D.new()
	var done := 0.0           # s since it hit, or 0 in flight


var weapons: Array[Weapon] = []
var selected := 0
var drawn := false
var shots: Array[Shot] = []
var report := ""  # about the last shot that ended

var _cooldown := 0.0
# Not a child of the camera: that is inside the interior, hidden outdoors.
var _model := MeshInstance3D.new()
var _camera: Camera3D  # the holder's, once drawn
var _targets := Node3D.new()
var _marks: Array[MeshInstance3D] = []
var _interior: Node3D
var _ground := 0.0
var _trail_look := StandardMaterial3D.new()


func _init(interior: Node3D) -> void:
	_interior = interior
	weapons = WeaponList.load_file("res://data/weapons.json")
	add_child(_targets)
	_trail_look.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_trail_look.albedo_color = Color(1.0, 0.85, 0.2)
	var dark := StandardMaterial3D.new()
	dark.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dark.albedo_color = Color(0.1, 0.1, 0.12)
	_model.material_override = dark
	_model.visible = false
	add_child(_model)


func _process(_delta: float) -> void:
	if drawn:
		_model.global_transform = _camera.global_transform.translated_local(IN_HAND)


func weapon() -> Weapon:
	return weapons[selected]


# Shows the gun in the hand of the character, or puts it away.
func draw(out: bool, character: Character) -> void:
	drawn = out and not weapons.is_empty()
	_camera = character.camera
	_model.visible = drawn
	select(selected)
	_process(0.0)


func select(index: int) -> void:
	if index < 0 or index >= weapons.size():
		return
	selected = index
	var box := BoxMesh.new()
	box.size = Vector3(0.025, 0.045, 0.16) if selected == 0 else Vector3(0.06, 0.07, 0.3)
	_model.mesh = box


# Fires, if drawn and ready. Returns the change of the shooter's velocity that
# the recoil would give, or null if nothing was fired.
func fire(character: Character, ship: ShipNode, planet: Planet) -> Variant:
	if not drawn or _cooldown > 0.0:
		return null
	_cooldown = weapon().interval
	var eyes := character.camera.global_transform
	var muzzle := eyes * MUZZLE
	var ahead := _barrel(eyes, muzzle, planet != null)
	var shot := Shot.new()
	var projectile := Projectile.new()
	shot.projectile = projectile
	shot.outside = planet != null
	shot.planet = planet
	if planet != null:
		projectile.on_planet(planet, _ground, ship.get_state().orientation)
	else:
		projectile.in_cabin(ship.cabin(), ship.get_state(), ship.planets)
	projectile.mass = weapon().projectile_mass
	projectile.drag_area = weapon().drag_area
	projectile.x = muzzle.x
	projectile.y = muzzle.y
	projectile.z = muzzle.z
	# It leaves with the shooter's own velocity and the gun's on top.
	var velocity := character.velocity + ahead * weapon().muzzle_speed
	projectile.vx = velocity.x
	projectile.vy = velocity.y
	projectile.vz = velocity.z
	shot.start = muzzle
	shot.aim = velocity.normalized()
	shot.trail.append(muzzle)
	shot.line.material_override = _trail_look
	shot.line.mesh = ImmediateMesh.new()
	if planet == null:
		shot.line.layers = Interior.LAYER
		_interior.add_child(shot.line)
	else:
		add_child(shot.line)
	shots.append(shot)
	if shots.size() > MOST_SHOTS:
		_forget(shots[0])
	# The muzzle may be on the far side of a wall one is standing against.
	_check_hit(shot, eyes.origin, muzzle, 0.0)
	return -ahead * weapon().recoil_speed(ObjectKind.PLAYER_MASS)


# The way the barrel points: at what is in the middle of the view, so that only
# what acts on the shot in flight takes it off the mark.
func _barrel(eyes: Transform3D, muzzle: Vector3, outside: bool) -> Vector3:
	var look := -eyes.basis.z.normalized()
	var at := eyes.origin + look * SIGHTED_AT
	var ray := PhysicsRayQueryParameters3D.create(eyes.origin, eyes.origin + look * SIGHT_REACH, _mask(outside))
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	if not hit.is_empty():
		at = hit["position"]
	# Something nearer than the muzzle would turn the barrel back.
	return (at - muzzle).normalized() if at.distance_to(eyes.origin) > 1.0 else look


func _mask(outside: bool) -> int:
	return Outdoors.LAYER | LooseBody.LAYER if outside else Character.INSIDE_LAYER | CabinBody.CABIN_LAYER


# Moves the shots on by dt.
func advance(dt: float) -> void:
	_cooldown = maxf(_cooldown - dt, 0.0)
	for shot: Shot in shots.duplicate():
		if shot.done > 0.0:
			shot.done += dt
			if shot.done > TRAIL_STAYS:
				_forget(shot)
			continue
		var projectile := shot.projectile
		var from := projectile.position()
		projectile.advance(dt)
		var to := projectile.position()
		if _check_hit(shot, from, to, dt):
			continue
		_extend(shot, to)
		if projectile.below_ground():
			_end(shot, "the ground", to, projectile.age)
		elif projectile.age > LONGEST or to.length() > FARTHEST \
				or (to.length() > GONE_AT and projectile.escaping()):
			_leave(shot)


# Removes the shots still flying. Trails and marks of the others stay.
func clear_flying() -> void:
	for shot: Shot in shots.duplicate():
		if shot.done == 0.0:
			_forget(shot)


func has_targets() -> bool:
	return _targets.get_child_count() > 0


# Puts the targets out beside a landed ship.
func set_up(planet: Planet, ground_height: float) -> void:
	_ground = ground_height
	if has_targets():
		return
	for i in TARGET_DISTANCES.size():
		var distance := TARGET_DISTANCES[i]
		var at := Vector3(RANGE_AT.x + RANGE_STEP * i, 0.0, RANGE_AT.y + distance)
		at.y = ground_height + Surface.ground_drop(planet.radius, Vector2(at.x, at.z).length())
		var target := StaticBody3D.new()
		target.collision_layer = Outdoors.LAYER
		target.collision_mask = 0
		target.set_meta("target", distance)
		target.position = at
		_add_part(target, BOARD, Vector3.UP * BOARD_HEIGHT, Color(0.85, 0.15, 0.1))
		_add_part(target, Vector3(0.12, BOARD_HEIGHT - BOARD.y / 2.0, 0.12),
				Vector3.UP * (BOARD_HEIGHT - BOARD.y / 2.0) / 2.0, Color(0.3, 0.3, 0.32))
		# A mark in the middle, to aim at. Only to look at.
		var centre := MeshInstance3D.new()
		var square := BoxMesh.new()
		square.size = Vector3(0.2, 0.2, BOARD.z + 0.02)
		var white := StandardMaterial3D.new()
		white.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		centre.mesh = square
		centre.material_override = white
		centre.position = Vector3.UP * BOARD_HEIGHT
		target.add_child(centre)
		_targets.add_child(target)


# Takes the targets and everything shot outside away, as the ship leaves.
func clear_outside() -> void:
	for target: Node in _targets.get_children():
		_targets.remove_child(target)
		target.queue_free()
	for shot: Shot in shots.duplicate():
		if shot.outside:
			_forget(shot)
	for mark: MeshInstance3D in _marks.duplicate():
		if mark.get_parent() == self:
			_marks.erase(mark)
			mark.queue_free()


func _add_part(body: StaticBody3D, size: Vector3, at: Vector3, color: Color) -> void:
	var box := BoxMesh.new()
	box.size = size
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED  # seen from afar
	material.albedo_color = color
	var mesh := MeshInstance3D.new()
	mesh.mesh = box
	mesh.material_override = material
	mesh.position = at
	body.add_child(mesh)
	var shape := BoxShape3D.new()
	shape.size = size
	var collision := CollisionShape3D.new()
	collision.shape = shape
	collision.position = at
	body.add_child(collision)


func _check_hit(shot: Shot, from: Vector3, to: Vector3, dt: float) -> bool:
	if from.is_equal_approx(to):
		return false
	var ray := PhysicsRayQueryParameters3D.create(from, to, _mask(shot.outside))
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	if hit.is_empty():
		return false
	var at: Vector3 = hit["position"]
	var thing: CollisionObject3D = hit["collider"]
	var what := "the ship" if shot.outside else "the cabin"
	var body := thing as LooseBody
	if body != null:
		what = "the %s" % body.kind.name
		# The projectile stops in it and hands over its momentum.
		body.sleeping = false
		body.apply_impulse(shot.projectile.impulse_into(body.kind.mass, body.linear_velocity),
				at - body.global_position)
	elif thing.has_meta("target"):
		what = "the target at %d m" % thing.get_meta("target")
	elif thing.has_meta("kind"):
		what = "the rack"
	elif shot.outside and at.y < _ground + 0.01:
		what = "the ground"
	if body == null:
		_mark(at, shot.outside)
	_end(shot, what, at, maxf(shot.projectile.age - dt * (1.0 - from.distance_to(at) / from.distance_to(to)), 0.0))
	return true


func _end(shot: Shot, what: String, at: Vector3, seconds: float) -> void:
	_extend(shot, at)
	shot.done = 1e-6
	var off := Projectile.miss(shot.start, shot.aim, at)
	report = "Last shot: hit %s, %s away, after %.2f s at %d m/s\n%s %s the line of aim, %s aside" % [
		what, _length_text(at.distance_to(shot.start)), seconds, roundi(shot.projectile.speed()),
		_length_text(absf(off.x)), "below" if off.x >= 0.0 else "above", _length_text(off.y)]


func _leave(shot: Shot) -> void:
	var where := "went too far to follow"
	if shot.projectile.escaping():
		where = "left %s for good" % shot.planet.name
	report = "Last shot: %s" % where
	_forget(shot)


func _length_text(metres: float) -> String:
	if absf(metres) >= 1000.0:
		return "%.1f km" % (metres / 1000.0)
	if absf(metres) >= 1.0:
		return "%.1f m" % metres
	return "%.1f cm" % (metres * 100.0)


func _extend(shot: Shot, to: Vector3) -> void:
	shot.trail.append(to)
	if shot.trail.size() > TRAIL_POINTS:
		shot.trail.remove_at(0)
	var mesh := shot.line.mesh as ImmediateMesh
	mesh.clear_surfaces()
	mesh.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)
	for point in shot.trail:
		mesh.surface_add_vertex(point)
	mesh.surface_end()


func _mark(at: Vector3, outside: bool) -> void:
	var sphere := SphereMesh.new()
	sphere.radius = 0.05
	sphere.height = 0.1
	var mark := MeshInstance3D.new()
	mark.mesh = sphere
	mark.material_override = _trail_look
	mark.position = at
	if outside:
		add_child(mark)
	else:
		mark.layers = Interior.LAYER
		_interior.add_child(mark)
	_marks.append(mark)
	if _marks.size() > MOST_MARKS:
		_marks.pop_front().queue_free()


func _forget(shot: Shot) -> void:
	shots.erase(shot)
	shot.line.queue_free()

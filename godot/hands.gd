# A set of loose objects and what the player's hands do with them: take, carry,
# put down, throw. Outdoors (loose_objects.gd) and in the cabin
# (cabin_objects.gd) each add their own.
extends Node3D

const ObjectKind := preload("res://core/object_kind.gd")
const ObjectList := preload("res://core/object_list.gd")
const Character := preload("res://character.gd")
const LooseBody := preload("res://loose_body.gd")

const REACH := 2.5  # m from the eyes
const HOLD_AT := Vector3(0.45, -0.55, -1.1)  # from the eyes
# Heights above the feet to try in front of the player, when the hands' place is taken.
const AHEAD_HEIGHTS: Array[float] = [1.15, 1.6, 0.6]

var kinds: Array[ObjectKind] = []
var held: LooseBody

var _bodies: Array[LooseBody] = []  # oldest first


func _init() -> void:
	kinds = ObjectList.load_file("res://data/objects.json")


func bodies() -> Array[LooseBody]:
	return _bodies


# What the eyes are on, within reach: a LooseBody, a stand that gives one, or null.
func aimed(character: Character) -> CollisionObject3D:
	var eyes := character.camera.global_transform
	var ray := PhysicsRayQueryParameters3D.create(eyes.origin, eyes.origin - eyes.basis.z * REACH, _mask())
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	if hit.is_empty():
		return null
	var thing: CollisionObject3D = hit["collider"]
	return thing if thing is LooseBody or thing.has_meta("kind") else null


# The kind of what aimed() returned.
func kind_of(thing: CollisionObject3D) -> ObjectKind:
	return (thing as LooseBody).kind if thing is LooseBody else kinds[thing.get_meta("kind")]


# Puts down what is held, or else picks up what is aimed at.
func use(character: Character) -> void:
	if held != null:
		put_down(character)
		return
	var thing := aimed(character)
	if thing == null:
		return
	if thing is LooseBody:
		held = thing
	else:
		held = _add(kind_of(thing))
	held.set_held(true)
	_carry(character)


# Returns whether the hands are now empty: there may be no room.
func put_down(character: Character) -> bool:
	if held != null:
		_release(character, character.velocity)
	return held == null


# Returns whether something left the hands.
func throw(character: Character) -> bool:
	if held == null:
		return false
	var ahead := -character.camera.global_basis.z
	_release(character, character.velocity + ahead * held.kind.throw_speed())
	return held == null


# Whether what is held could be let go from here.
func has_room(character: Character) -> bool:
	return held != null and _free_spot(character) != null


# Takes away what is held, for when it cannot be put anywhere.
func discard_held() -> void:
	if held != null:
		_remove(held)
		held = null


# Lets go of what is held just where it is.
func drop_held() -> void:
	if held != null:
		held.set_held(false)
		held = null


# Moves the held object with the player.
func follow(character: Character) -> void:
	if held != null:
		_carry(character)


# Physics layers that aiming and room look at.
func _mask() -> int:
	return LooseBody.LAYER


# Makes a new object and adds it.
func _add(_kind: ObjectKind) -> LooseBody:
	return null


# Whether the surroundings that have no inside to overlap leave the spot free.
func _allowed(_spot: Vector3) -> bool:
	return true


func _adopt(body: LooseBody) -> LooseBody:
	_bodies.append(body)
	add_child(body)
	return body


func _remove(body: LooseBody) -> void:
	_bodies.erase(body)
	body.queue_free()


func _hold_point(character: Character) -> Vector3:
	return character.camera.global_transform * HOLD_AT


func _carry(character: Character) -> void:
	held.global_transform = Transform3D(Basis(Vector3.UP, character.rotation.y), _hold_point(character))


func _release(character: Character, velocity: Vector3) -> void:
	var spot: Variant = _free_spot(character)
	if spot == null:
		return  # still held
	var body := held
	held = null
	body.global_position = spot
	body.set_held(false)
	body.linear_velocity = velocity
	body.angular_velocity = Vector3.ZERO
	body.sleeping = false


# Where the held object can appear: in the hands, or else straight ahead. null if
# nowhere. Appearing inside something, it or the player would be flung out.
func _free_spot(character: Character) -> Variant:
	var size := held.kind.size
	var around := size.x / 2.0 if held.kind.is_sphere else size.length() / 2.0
	var spots: Array[Vector3] = [_hold_point(character)]
	var ahead := -character.global_basis.z * (Character.RADIUS + around + 0.05)
	for height in AHEAD_HEIGHTS:
		spots.append(character.global_position + ahead + Vector3.UP * height)
	for spot in spots:
		if _is_free(character, spot, around):
			return spot
	return null


func _is_free(character: Character, spot: Vector3, around: float) -> bool:
	# Clear of the player, whom the checks below do not see.
	var feet := character.global_position
	var nearest := Vector3(feet.x, clampf(spot.y, feet.y + Character.RADIUS,
			feet.y + Character.HEIGHT - Character.RADIUS), feet.z)
	if spot.distance_to(nearest) < Character.RADIUS + around:
		return false
	if not _allowed(spot):
		return false
	var space := get_world_3d().direct_space_state
	# Nothing between the eyes and there, and nothing there.
	var ray := PhysicsRayQueryParameters3D.create(character.camera.global_position, spot, _mask())
	if not space.intersect_ray(ray).is_empty():
		return false
	var overlap := PhysicsShapeQueryParameters3D.new()
	overlap.shape = LooseBody.shape_of(held.kind)
	overlap.transform = Transform3D(held.global_basis, spot)
	overlap.collision_mask = _mask()
	return space.intersect_shape(overlap, 1).is_empty()

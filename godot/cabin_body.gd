# A loose object in the cabin. Godot's physics handles collisions; what moves it
# otherwise comes from core/cabin.gd, through the ship.
extends "res://loose_body.gd"

const ShipNode := preload("res://ship_node.gd")
const Interior := preload("res://interior.gd")

const CABIN_LAYER := 8  # physics layer of loose objects aboard
# The walls, as the least and the most a thing may reach.
const LOW := Vector3(-2.0, Interior.FLOOR, -5.0)
const HIGH := Vector3(2.0, 1.3, 5.0)
const BOUNCE_FROM := 1.0  # m/s into a wall, below this it just stops

var _ship: ShipNode


func _init(object_kind: ObjectKind, ship: ShipNode) -> void:
	super(object_kind, 0.0, ObjectKind.AIR_DENSITY, 1.0, 0.0)
	_ship = ship
	can_sleep = false  # what it feels can change at any time
	for child in get_children():
		if child is MeshInstance3D:
			(child as MeshInstance3D).layers = Interior.LAYER


func set_held(held: bool) -> void:
	freeze = held
	collision_layer = 0 if held else CABIN_LAYER
	collision_mask = 0 if held else CABIN_LAYER | preload("res://character.gd").INSIDE_LAYER


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	var felt := _ship.cabin_acceleration(state.transform.origin, state.linear_velocity)
	state.linear_velocity = ObjectKind.after_drag(state.linear_velocity + felt * state.step,
			kind.mass, kind.drag_area, air_density, state.step)
	# A cabin that starts turning leaves things as they were: seen from inside,
	# they start turning the other way.
	state.angular_velocity -= _ship.cabin_spin_up() * state.step
	_keep_inside(state)


# A hard push can carry something through a wall within one step: it is put back.
func _keep_inside(state: PhysicsDirectBodyState3D) -> void:
	var turned := state.transform.basis
	var half := kind.size / 2.0
	var at := state.transform.origin
	var velocity := state.linear_velocity
	for axis in 3:
		var reach := half.x if kind.is_sphere else absf(turned.x[axis]) * half.x \
				+ absf(turned.y[axis]) * half.y + absf(turned.z[axis]) * half.z
		for side: float in [-1.0, 1.0]:
			var wall: float = LOW[axis] if side < 0.0 else HIGH[axis]
			var past := (at[axis] - wall) * side + reach
			if past <= 0.01:
				continue
			at[axis] -= past * side
			if velocity[axis] * side > 0.0:
				var rebound := kind.bounce if velocity[axis] * side > BOUNCE_FROM else 0.0
				velocity[axis] *= -rebound
	state.transform.origin = at
	state.linear_velocity = velocity

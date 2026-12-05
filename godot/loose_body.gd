# One loose object outside. A RigidBody3D is moved by Godot's physics: it falls,
# bounces, slides, tumbles and stacks. This adds the planet's gravity and air.
extends RigidBody3D

const ObjectKind := preload("res://core/object_kind.gd")
const Surface := preload("res://core/surface.gd")

const LAYER := 4  # physics layer of loose objects

var kind: ObjectKind
var air_density := 0.0
var _ground_radius := 0.0  # the planet's
var _ground_height := 0.0  # where its ground is under the ship's centre


func _init(object_kind: ObjectKind, gravity: float, air: float, ground_radius: float,
		ground_height: float) -> void:
	kind = object_kind
	air_density = air
	_ground_radius = ground_radius
	_ground_height = ground_height
	mass = kind.mass
	# Godot's gravity points down -Y already: only its strength changes.
	gravity_scale = gravity / ProjectSettings.get_setting("physics/3d/default_gravity")
	# Or Godot would slow everything a little, even where there is no air.
	linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	linear_damp = 0.0
	angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	angular_damp = kind.spin_damp
	# Or something thrown could pass through something thin between two steps. It
	# also stops all bouncing, so spheres go without: see _integrate_forces.
	continuous_cd = not kind.is_sphere
	var material := PhysicsMaterial.new()
	material.bounce = kind.bounce
	material.friction = kind.friction
	physics_material_override = material

	var collision := CollisionShape3D.new()
	collision.shape = shape_of(kind)
	add_child(collision)
	add_child(mesh_of(kind))
	set_held(false)


# Held, it neither moves by itself nor touches anything.
func set_held(held: bool) -> void:
	freeze = held
	collision_layer = 0 if held else LAYER
	collision_mask = 0 if held else LAYER | preload("res://outdoors.gd").LAYER


# Like _physics_process, but may change the velocity the physics works with.
func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	state.linear_velocity = ObjectKind.after_drag(state.linear_velocity, kind.mass, kind.drag_area,
			air_density, state.step)
	if kind.is_sphere:
		_bounce_off_ground(state)
	else:
		_keep_above_ground(state)


# The ground is a surface with nothing behind it, and something thin can end up
# through it in one step: its lowest corner is lifted back.
func _keep_above_ground(state: PhysicsDirectBodyState3D) -> void:
	var turned := state.transform.basis
	var reach := (absf(turned.x.y) * kind.size.x + absf(turned.y.y) * kind.size.y
			+ absf(turned.z.y) * kind.size.z) / 2.0
	var at := state.transform.origin
	var sunk := _ground_at(at) - (at.y - reach)
	if sunk > 0.01:
		state.transform.origin.y += sunk
		state.linear_velocity.y = maxf(state.linear_velocity.y, 0.0)


func _ground_at(at: Vector3) -> float:
	return _ground_height + Surface.ground_drop(_ground_radius, Vector2(at.x, at.z).length())


# The ground is a surface with nothing behind it: a ball coming down fast enough
# to be through it within one step is bounced here instead.
func _bounce_off_ground(state: PhysicsDirectBodyState3D) -> void:
	var radius := kind.size.x / 2.0
	var at := state.transform.origin
	var fall := -state.linear_velocity.y * state.step
	var ground := _ground_at(at)
	if fall < radius / 2.0 or at.y - radius - fall > ground:
		return
	state.transform.origin.y = ground + radius
	state.linear_velocity.y *= -kind.bounce


static func shape_of(object_kind: ObjectKind) -> Shape3D:
	if object_kind.is_sphere:
		var sphere := SphereShape3D.new()
		sphere.radius = object_kind.size.x / 2.0
		return sphere
	var box := BoxShape3D.new()
	box.size = object_kind.size
	return box


static func mesh_of(object_kind: ObjectKind) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	var material := StandardMaterial3D.new()
	material.albedo_color = object_kind.color
	if object_kind.is_sphere:
		var sphere := SphereMesh.new()
		sphere.radius = object_kind.size.x / 2.0
		sphere.height = object_kind.size.x
		instance.mesh = sphere
	else:
		var box := BoxMesh.new()
		box.size = object_kind.size
		instance.mesh = box
	instance.material_override = material
	return instance

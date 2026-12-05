# Shows a core ship in the scene. It holds no game rules: it passes the controls
# to the model and copies the resulting state to the node.
#
# Floating origin: the node stays at the centre of the scene and never turns.
# The ship's real position and orientation are in the model, and the rest of the
# world is drawn relative to them. This keeps rendering precise far away, and
# keeps the interior still for whoever walks in it.
#
# The node's transform at start is the ship's starting state. It is then reset:
# moving the node from a script has no effect on the ship.
extends Node3D

const Ship := preload("res://core/ship.gd")
const ShipLimits := preload("res://core/ship_limits.gd")
const Planet := preload("res://core/planet.gd")
const Station := preload("res://core/station.gd")
const TimeWarp := preload("res://core/time_warp.gd")
const Surface := preload("res://core/surface.gd")
const Cabin := preload("res://core/cabin.gd")
const Gunnery := preload("res://core/gunnery.gd")

# Temporary values, to move to data/ later.
@export_range(0.0, 1000.0, 0.1, "or_greater") var max_speed := 100.0
@export_range(0.0, 1000.0, 0.1, "or_greater") var acceleration := 25.0
@export_range(0.0, 10.0, 0.01, "or_greater") var max_pitch_rate := 1.2
@export_range(0.0, 10.0, 0.01, "or_greater") var max_yaw_rate := 0.8
@export_range(0.0, 10.0, 0.01, "or_greater") var max_roll_rate := 2.0
# How fast the turn rates change (rad/s^2). 0 turns instantly.
@export_range(0.0, 20.0, 0.1, "or_greater") var pitch_acceleration := 2.4
@export_range(0.0, 20.0, 0.1, "or_greater") var yaw_acceleration := 1.6
@export_range(0.0, 20.0, 0.1, "or_greater") var roll_acceleration := 4.0
@export_range(0.0, 1000000.0, 1000.0, "or_greater") var cruise_speed := 500000.0
@export_range(0.0, 200000.0, 1000.0, "or_greater") var cruise_acceleration := 50000.0
@export_range(0.0, 1.0, 0.01) var cruise_turn_factor := 0.35
@export_range(0.0, 10000.0, 10.0, "or_greater") var min_altitude := 1000.0
# At 0 the cap would hold cruise to normal speed, so the minimum is above it.
@export_range(0.01, 2.0, 0.01, "or_greater") var approach_rate := 0.5
# Vertical thrusters and landing. ground_clearance matches the landing legs.
@export_range(0.0, 100.0, 1.0, "or_greater") var lift_speed := 20.0
@export_range(0.0, 100.0, 1.0, "or_greater") var lift_acceleration := 15.0
@export_range(0.0, 2.0, 0.01, "or_greater") var descent_rate := 0.25
@export_range(0.0, 20.0, 0.1, "or_greater") var ground_clearance := 4.0
@export_range(0.0, 1000.0, 10.0, "or_greater") var level_altitude := 100.0

var planets: Array[Planet] = []
var stations: Array[Station] = []
var cruising := false
var assisted := true  # flight assist
# The station the ship is docked at, or null.
var docked_at: Station:
	get:
		return _ship.docked_at

var _ship := Ship.new()
var _warp := TimeWarp.new()
var _cabin := Cabin.new()
var _gunnery := Gunnery.new()
var _throttle := 0.0
var _pitch := 0.0
var _yaw := 0.0
var _roll := 0.0
var _lift := 0.0
var _stop_turning := false


func _ready() -> void:
	var start := global_transform
	global_transform = Transform3D.IDENTITY  # the cabin and cameras are inside
	if not start.is_finite() or start.basis.determinant() == 0.0:
		push_error("Ship: unusable start transform, starting at the origin.")
		return
	_ship.x = start.origin.x
	_ship.y = start.origin.y
	_ship.z = start.origin.z
	_ship.orientation = start.basis.orthonormalized().get_rotation_quaternion()


func _physics_process(delta: float) -> void:
	var limits := get_limits()
	_warp.advance(_ship, limits, delta, planets, stations, _throttle, _pitch, _yaw, _roll, cruising,
			assisted, _lift, _stop_turning, _gunnery)


func set_controls(throttle: float, pitch: float, yaw: float, roll: float, lift := 0.0,
		stop_turning := false) -> void:
	_throttle = throttle
	_pitch = pitch
	_yaw = yaw
	_roll = roll
	_lift = lift
	_stop_turning = stop_turning


func dockable_station() -> Station:
	return _ship.dockable_station(stations)


# Docks if the model allows it. Returns whether it did.
func dock() -> bool:
	if not _ship.dock(stations):
		return false
	cruising = false
	set_controls(0.0, 0.0, 0.0, 0.0)
	return true


func undock() -> void:
	_ship.undock()


func get_limits() -> ShipLimits:
	var limits := ShipLimits.new(max_speed, acceleration, max_pitch_rate, max_yaw_rate, max_roll_rate)
	limits.pitch_acceleration = pitch_acceleration
	limits.yaw_acceleration = yaw_acceleration
	limits.roll_acceleration = roll_acceleration
	limits.cruise_speed = cruise_speed
	limits.cruise_acceleration = cruise_acceleration
	limits.cruise_turn_factor = cruise_turn_factor
	limits.min_altitude = min_altitude
	limits.approach_rate = approach_rate
	limits.lift_speed = lift_speed
	limits.lift_acceleration = lift_acceleration
	limits.descent_rate = descent_rate
	limits.ground_clearance = ground_clearance
	limits.level_altitude = level_altitude
	return limits


# As the pilot sees it: relative to the nearby planet or moon.
func get_speed() -> float:
	return _ship.relative_speed(planets)


# Call once the planets are set: the ship starts at rest where it is.
func match_reference() -> void:
	_ship.match_reference(planets)


func step_out() -> bool:
	if not Surface.step_out(_ship):
		return false
	cruising = false
	return true


# From (x, z) beside the ship, in the ship's frame.
func get_in(x: float, z: float) -> bool:
	return Surface.get_in(_ship, x, z)


# Speeds up time if the ship may be left alone. Returns whether it did;
# otherwise time_warp() says why.
func faster_time() -> bool:
	return _warp.faster(_ship, planets, get_limits(), _throttle,
			TimeWarp.is_steering(_pitch, _yaw, _roll, _stop_turning), cruising, assisted, _lift)


func slower_time() -> void:
	_warp.slower()


# Returns whether a shell left. None does in time warp.
func fire_cannon() -> bool:
	return _warp.factor() == 1 and _gunnery.fire(_ship)


func place_target() -> void:
	_gunnery.place_target(_ship)


# The cannon's state. Read it, do not change it.
func gunnery() -> Gunnery:
	return _gunnery


# Switches the artificial gravity aboard on or off.
func switch_generator() -> void:
	_cabin.generator = not _cabin.generator


func generator_on() -> bool:
	return _cabin.generator


# The cabin's state. Read it, do not change it.
func cabin() -> Cabin:
	return _cabin


# What accelerates a thing in the cabin (see core/cabin.gd).
func cabin_acceleration(at: Vector3, velocity: Vector3) -> Vector3:
	return _cabin.acceleration(_ship, planets, at, velocity)


func cabin_spin_up() -> Vector3:
	return Vector3.ZERO if _cabin.generator else _ship.spin_up


# The weight felt aboard, in g.
func cabin_weight() -> float:
	return _cabin.weight(_ship, planets)


# The time warp's state. Read it, and take_dropped(); do not change it.
func time_warp() -> TimeWarp:
	return _warp


# The model's state. Read it, do not change it.
func get_state() -> Ship:
	return _ship

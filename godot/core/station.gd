# A station the ship can dock at. It stays at a fixed point, or keeps a fixed
# offset from a body and travels with it.
extends RefCounted

const Planet := preload("res://core/planet.gd")

const DOCK_RANGE := 500.0  # m
const DOCK_SPEED := 20.0   # m/s

var name := ""
var body: Planet  # the body it travels with, or null
# Metres, double precision, like the ship. Read only.
var x: float:
	get:
		return _x if body == null else body.x + _x
var y: float:
	get:
		return _y if body == null else body.y + _y
var z: float:
	get:
		return _z if body == null else body.z + _z
# The position, or the offset from the body.
var _x := 0.0
var _y := 0.0
var _z := 0.0


# With a body, px, py and pz are the offset from its centre.
func _init(station_name := "", px := 0.0, py := 0.0, pz := 0.0, around: Planet = null) -> void:
	name = station_name
	_x = px
	_y = py
	_z = pz
	body = around


func distance(px: float, py: float, pz: float) -> float:
	var dx := px - x
	var dy := py - y
	var dz := pz - z
	return sqrt(dx * dx + dy * dy + dz * dz)


# A NaN speed or position is never allowed to dock.
func can_dock(px: float, py: float, pz: float, speed: float) -> bool:
	# The margin absorbs rounding: a speed shown as 20 m/s must be allowed.
	return distance(px, py, pz) <= DOCK_RANGE and speed <= DOCK_SPEED + 0.001

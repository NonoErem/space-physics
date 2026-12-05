# The map: a flat view looking straight down on the ship's path, with the bodies
# around it. It only draws; the path comes from core/orbit_path.gd.
extends Control

const Ship := preload("res://core/ship.gd")
const Planet := preload("res://core/planet.gd")
const OrbitPath := preload("res://core/orbit_path.gd")

const BACKGROUND := Color(0.02, 0.03, 0.07, 0.96)
const ORBIT_COLOR := Color(1.0, 1.0, 1.0, 0.18)
const INFLUENCE_COLOR := Color(1.0, 1.0, 1.0, 0.09)
const PATH_COLOR := Color(0.4, 1.0, 0.6)
const SHIP_COLOR := Color(1.0, 0.65, 0.25)
const MARK_NAMES := {"periapsis": "Low", "apoapsis": "High", "ground": "Impact", "edge": "Leaves"}
const CIRCLE_POINTS := 180
const TEXT_SIZE := 14
# A path or moon smaller than this on screen (pixels) is not labelled, or its
# labels would pile up.
const CROWDED := 40.0
const EDGE_ON := 0.25  # cosine between an orbit's axis and the line of sight

# False: around the body the ship flies about. True: the whole system.
var wide := false
# What was last shown: the body the path goes round, and the path itself.
var body: Planet
var path := {}
var _dips_into_air := false
# The body and view the screen directions were last set for.
var _aimed_at: Planet
var _aimed_wide := false
var title := ""

var _ship: Ship
var _planets: Array[Planet] = []
var _colors: Array[Color] = []
var _focus := PackedFloat64Array([0.0, 0.0, 0.0])
var _scale := 1.0  # pixels per metre
var _centre := Vector2.ZERO
var _right := Vector3.RIGHT  # world directions across and up the screen
var _up := Vector3.FORWARD


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func show_state(ship: Ship, planets: Array[Planet], colors: Array[Color]) -> void:
	_ship = ship
	_planets = planets
	_colors = colors
	var shown := OrbitPath.for_ship(ship, planets)
	body = shown["body"]
	path = shown["path"]
	_dips_into_air = shown["dips_into_air"]
	title = _title()
	queue_redraw()


func _title() -> String:
	if body == null:
		return "Map"
	var text := "Map: %s" % ("the whole system" if wide else "around " + body.name)
	if path.is_empty():
		return text + "   No path to predict"
	if path["end"] == "orbit":
		text += "   One orbit %s" % time_text(path["period"])
	elif path["end"] == "open":
		text += "   Leaving %s" % body.name
	if _dips_into_air:
		text += "\nThe path dips into the air, which it does not allow for"
	if body.parent == null:
		text += "\nOnly %s's pull is counted: rough near a planet's influence" % body.name
	return text


static func time_text(seconds: float) -> String:
	var whole := roundi(seconds)
	if whole >= 3600:
		@warning_ignore("integer_division")
		return "%dh %02dm" % [whole / 3600, whole % 3600 / 60]
	if whole >= 60:
		@warning_ignore("integer_division")
		return "%dm %02ds" % [whole / 60, whole % 60]
	return "%ds" % whole


static func _distance_text(metres: float) -> String:
	if absf(metres) >= 1.0e9:
		return "%.1f million km" % (metres / 1.0e9)
	if absf(metres) >= 1000000.0:
		return "%d km" % roundi(metres / 1000.0)
	if absf(metres) >= 1000.0:
		return "%.1f km" % (metres / 1000.0)
	return "%d m" % roundi(metres)


# Looks along the normal of the path, or else of the body's own orbit.
func _aim() -> void:
	var normal := Vector3.UP
	if not path.is_empty() and not wide:
		var n: PackedFloat64Array = path["normal"]
		normal = Vector3(n[0], n[1], n[2])
	elif body != null:
		# The plane the planets circle the sun in.
		for planet in _planets:
			if planet.parent != null and planet.parent.parent == null:
				var orbit := OrbitPath.of_body(planet)
				if not orbit.is_empty():
					var n: PackedFloat64Array = orbit["normal"]
					normal = Vector3(n[0], n[1], n[2])
				break
	# Keep the same direction across the screen as the path changes, or the view
	# would jump round.
	var across := _right
	var changed := body != _aimed_at or wide != _aimed_wide
	if changed or (across - normal * across.dot(normal)).length() < 0.1:
		across = Vector3.RIGHT if absf(normal.x) < 0.9 else Vector3.FORWARD
	_aimed_at = body
	_aimed_wide = wide
	_right = (across - normal * across.dot(normal)).normalized()
	_up = normal.cross(_right).normalized()


# Screen position of a point in the world.
func _screen(px: float, py: float, pz: float) -> Vector2:
	# Subtracted in double precision first.
	var offset := Vector3(px - _focus[0], py - _focus[1], pz - _focus[2])
	return _centre + Vector2(offset.dot(_right), -offset.dot(_up)) * _scale


# How far from the focus the view must reach, in metres.
func _extent() -> float:
	var reach := 0.0
	if wide:
		for planet in _planets:
			reach = maxf(reach, _length(planet.x - _focus[0], planet.y - _focus[1], planet.z - _focus[2]))
		return maxf(reach, _length(_ship.x - _focus[0], _ship.y - _focus[1], _ship.z - _focus[2])) * 1.1
	reach = maxf(body.radius * 1.5, _length(_ship.x - body.x, _ship.y - body.y, _ship.z - body.z))
	if not path.is_empty():
		var points: PackedFloat64Array = path["points"]
		for i in range(0, points.size(), 3):
			reach = maxf(reach, _length(points[i], points[i + 1], points[i + 2]))
	# An escaping path around the sun goes very far: keep the system in view.
	if path.get("end") == "open":
		reach = minf(reach, 4.0 * _length(_ship.x - body.x, _ship.y - body.y, _ship.z - body.z))
	return reach * 1.1


static func _length(a: float, b: float, c: float) -> float:
	return sqrt(a * a + b * b + c * c)


func _draw() -> void:
	if _ship == null or body == null:
		return
	draw_rect(Rect2(Vector2.ZERO, size), BACKGROUND)
	var middle := body
	if wide:
		while middle.parent != null:
			middle = middle.parent
	_focus = PackedFloat64Array([middle.x, middle.y, middle.z])
	_aim()
	_centre = Vector2(size.x * 0.62, size.y * 0.55)
	_scale = 0.4 * size.y / maxf(_extent(), 1.0)

	for i in _planets.size():
		var planet := _planets[i]
		# Close in, only the moons' orbits: others would be seen almost edge-on.
		if planet.parent != null and (wide or planet.parent == body):
			_draw_orbit(planet)
	for i in _planets.size():
		_draw_body(_planets[i], _colors[i % _colors.size()])
	_draw_path()
	_draw_ship()
	_text(Vector2(size.x * 0.4, size.y - 52.0), title)


func _draw_orbit(planet: Planet) -> void:
	var parent: Planet = planet.parent
	if planet.orbit_distance * _scale < 8.0 or planet.orbit_distance * _scale > 20.0 * size.x:
		return
	var orbit := OrbitPath.of_body(planet)
	if orbit.is_empty():
		return
	# Seen almost edge-on, an orbit is a line across the screen, which only
	# confuses: leave it out.
	var n: PackedFloat64Array = orbit["normal"]
	if absf(Vector3(n[0], n[1], n[2]).dot(_right.cross(_up))) < EDGE_ON:
		return
	var offsets: PackedFloat64Array = orbit["points"]
	var points := PackedVector2Array()
	for i in range(0, offsets.size(), 3):
		points.append(_screen(parent.x + offsets[i], parent.y + offsets[i + 1], parent.z + offsets[i + 2]))
	draw_polyline(points, ORBIT_COLOR, 1.0, true)


func _draw_body(planet: Planet, color: Color) -> void:
	var place := _screen(planet.x, planet.y, planet.z)
	var radius := planet.radius * _scale
	if radius > 20.0 * size.x or not place.is_finite():
		return
	if planet.influence * _scale > 12.0 and planet.influence * _scale < 4.0 * size.x:
		draw_arc(place, planet.influence * _scale, 0.0, TAU, CIRCLE_POINTS, INFLUENCE_COLOR, 1.0, true)
	if planet.atmosphere_height * _scale > 1.0:
		draw_circle(place, (planet.radius + planet.atmosphere_height) * _scale, Color(color, 0.25))
	draw_circle(place, maxf(radius, 3.0), color)
	if planet.parent != null and planet.orbit_distance * _scale < CROWDED:
		return  # too close to what it goes round to be named
	_text(place + Vector2(maxf(radius, 3.0) * 0.72 + 4.0, maxf(radius, 3.0) * 0.72 + 12.0), planet.name)


func _draw_path() -> void:
	if path.is_empty():
		return
	var points: PackedFloat64Array = path["points"]
	var line := PackedVector2Array()
	for i in range(0, points.size(), 3):
		line.append(_screen(body.x + points[i], body.y + points[i + 1], body.z + points[i + 2]))
	draw_polyline(line, PATH_COLOR, 2.0, true)
	var start := line[0]
	var spread := 0.0
	for point in line:
		spread = maxf(spread, point.distance_to(start))
	if spread < CROWDED:
		return
	for mark: String in MARK_NAMES:
		if not path.has(mark):
			continue
		var at: Dictionary = path[mark]
		var place := _screen(body.x + at["x"], body.y + at["y"], body.z + at["z"])
		var label: String = MARK_NAMES[mark]
		if mark == "periapsis" or mark == "apoapsis":
			label += " %s" % _distance_text(at["radius"] - body.radius)
		elif mark == "edge":
			label += " %s's influence" % body.name
		draw_circle(place, 4.0, PATH_COLOR)
		_text(place + Vector2(8.0, -6.0), "%s, in %s" % [label, time_text(at["time"])])


func _draw_ship() -> void:
	var place := _screen(_ship.x, _ship.y, _ship.z)
	var heading := Vector2.UP
	# Heading as seen from the body the map is about.
	var velocity := Vector3(_ship.vx - body.vx, _ship.vy - body.vy, _ship.vz - body.vz)
	var flat := Vector2(velocity.dot(_right), -velocity.dot(_up))
	if flat.length() > 1.0:
		heading = flat.normalized()
	var side := heading.orthogonal()
	draw_colored_polygon(PackedVector2Array([place + heading * 10.0, place - heading * 6.0 + side * 6.0,
			place - heading * 6.0 - side * 6.0]), SHIP_COLOR)
	_text(place + Vector2(-34.0, -8.0), "You")


func _text(at: Vector2, text: String) -> void:
	draw_multiline_string(ThemeDB.fallback_font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, TEXT_SIZE)

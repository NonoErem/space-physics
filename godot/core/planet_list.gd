# Reads planet definitions from a JSON file.
extends RefCounted

const Planet := preload("res://core/planet.gd")
const Bodies := preload("res://core/bodies.gd")

const MOST_STRETCHED := 0.95  # eccentricity


# Invalid entries are reported and left out.
#
# The central body (the sun) has "position". An orbiting one has "parent" (the
# name of a body listed before it), "orbit_distance", "orbit_angle" (degrees) and
# optionally "orbit_tilt", "eccentricity" (0 to 0.95) and "periapsis_angle"
# (degrees) instead.
#
# To spin, a body has "spin_period" (seconds) and "spin_axis" ([x, y, z]), or if
# it orbits, "tidally_locked": true. Either kind may have air:
# "atmosphere_height" (m) and "terminal_speed" (m/s, see Planet.set_atmosphere),
# together. "corotation": [full, none], in metres, replaces the default heights
# of a body that spins (see Planet); without spin it changes nothing.
static func load_file(path: String) -> Array[Planet]:
	var planets: Array[Planet] = []
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not data is Array:
		push_error("%s: expected a JSON list of planets" % path)
		return planets
	for entry: Variant in data:
		var parent := _parent_of(entry, planets)
		if entry is Dictionary and not _has_valid_spin(entry):
			push_error("%s: invalid spin in %s" % [path, entry])
		elif entry is Dictionary and not _has_valid_corotation(entry):
			push_error("%s: invalid corotation in %s" % [path, entry])
		elif parent != null and _is_valid_orbit(entry, parent):
			var body := Planet.new(entry["name"], 0.0, 0.0, 0.0, entry["radius"], entry.get("gravity", 0.0))
			_give_air(body, entry)
			_give_corotation(body, entry)
			body.orbit(parent, entry["orbit_distance"], deg_to_rad(entry["orbit_angle"]),
					deg_to_rad(entry.get("orbit_tilt", 0.0)), entry.get("eccentricity", 0.0),
					deg_to_rad(entry.get("periapsis_angle", 0.0)))
			if entry.get("tidally_locked", false):
				body.lock_to_parent()
			else:
				_give_spin(body, entry)
			var problem := _orbit_problem(body, parent)
			for other in planets:
				if other.parent == parent and _nearest(body) - body.influence <= _farthest(other) + other.influence \
						and _nearest(other) - other.influence <= _farthest(body) + body.influence:
					problem = "has an influence overlapping that of %s" % other.name
			if problem.is_empty():
				planets.append(body)
			else:
				push_error("%s: %s %s" % [path, body.name, problem])
		elif entry is Dictionary and not entry.has("parent") and _is_valid(entry):
			var position: Array = entry["position"]
			var planet := Planet.new(entry["name"], position[0], position[1], position[2], entry["radius"],
					entry.get("gravity", 0.0))
			_give_air(planet, entry)
			_give_corotation(planet, entry)
			_give_spin(planet, entry)
			planets.append(planet)
		else:
			push_error("%s: invalid planet %s" % [path, entry])
	Bodies.balance(planets)
	return planets


# From its parent, at the ends of the ellipse it starts on.
static func _nearest(body: Planet) -> float:
	return body.orbit_distance * (1.0 - body.eccentricity)


static func _farthest(body: Planet) -> float:
	return body.orbit_distance * (1.0 + body.eccentricity)


static func _give_air(planet: Planet, entry: Dictionary) -> void:
	if entry.has("atmosphere_height"):
		planet.set_atmosphere(entry["atmosphere_height"], entry["terminal_speed"])


static func _give_spin(planet: Planet, entry: Dictionary) -> void:
	if entry.has("spin_period"):
		var axis: Array = entry["spin_axis"]
		planet.set_spin(entry["spin_period"], axis[0], axis[1], axis[2])


static func _give_corotation(planet: Planet, entry: Dictionary) -> void:
	if entry.has("corotation"):
		planet.corotation_full = entry["corotation"][0]
		planet.corotation_none = entry["corotation"][1]


static func _has_valid_corotation(entry: Dictionary) -> bool:
	if not entry.has("corotation"):
		return true
	var heights: Variant = entry["corotation"]
	if not heights is Array or heights.size() != 2 or not heights[0] is float or not heights[1] is float:
		return false
	return heights[0] > 0.0 and heights[1] > heights[0] and is_finite(heights[1])


static func _has_valid_spin(entry: Dictionary) -> bool:
	var locked: Variant = entry.get("tidally_locked", false)
	if not locked is bool:
		return false
	if not entry.has("spin_period") and not entry.has("spin_axis"):
		return not locked or entry.has("parent")
	var period: Variant = entry.get("spin_period")
	var axis: Variant = entry.get("spin_axis")
	if locked or not period is float or not is_finite(period) or period <= 0.0:
		return false
	if not axis is Array or axis.size() != 3:
		return false
	for value: Variant in axis:
		if not value is float or not is_finite(value):
			return false
	return absf(axis[0]) + absf(axis[1]) + absf(axis[2]) > 0.0


# Why an orbit would not work, or "".
static func _orbit_problem(body: Planet, parent: Planet) -> String:
	if _nearest(body) - body.influence <= parent.radius + parent.atmosphere_height:
		return "has an influence reaching its parent or the parent's air"
	if parent.spin_rate != 0.0 and _nearest(body) - body.influence <= parent.radius + parent.corotation_none:
		return "has an influence reaching where ships follow its parent's spin"
	if parent.influence > 0.0 and _farthest(body) + body.influence >= parent.influence:
		return "has an influence reaching beyond its parent's"
	# A landed or flying ship near it must be well inside, or it is left behind.
	if body.influence < maxf(2.0 * body.radius, body.radius + body.atmosphere_height):
		return "has too little gravity to carry ships near it"
	if body.spin_rate != 0.0 and body.influence < body.radius + body.corotation_none:
		return "has too little gravity for ships to follow its spin"
	return ""


# The body an entry names as its parent, or null.
static func _parent_of(entry: Variant, planets: Array[Planet]) -> Planet:
	if entry is Dictionary and entry.get("parent") is String:
		for planet in planets:
			if planet.name == entry["parent"] and planet.surface_gravity > 0.0:
				return planet
	return null


static func _is_valid_orbit(entry: Dictionary, parent: Planet) -> bool:
	for key: String in ["orbit_distance", "orbit_angle"]:
		if not entry.get(key) is float or not is_finite(entry[key]):
			return false
	for key: String in ["orbit_tilt", "eccentricity", "periapsis_angle"]:
		var value: Variant = entry.get(key, 0.0)
		if not value is float or not is_finite(value):
			return false
	var stretch: float = entry.get("eccentricity", 0.0)
	if stretch < 0.0 or stretch > MOST_STRETCHED:
		return false
	return _has_name_and_size(entry) and _has_valid_air(entry) \
			and entry["orbit_distance"] * (1.0 - stretch) > parent.radius + entry["radius"]


static func _is_valid(entry: Dictionary) -> bool:
	var position: Variant = entry.get("position")
	if not position is Array or position.size() != 3:
		return false
	for value: Variant in position:
		if not value is float or not is_finite(value):
			return false
	return _has_name_and_size(entry) and _has_valid_air(entry)


static func _has_valid_air(entry: Dictionary) -> bool:
	if not entry.has("atmosphere_height") and not entry.has("terminal_speed"):
		return true
	for key: String in ["atmosphere_height", "terminal_speed"]:
		if not entry.get(key) is float or not is_finite(entry[key]) or entry[key] <= 0.0:
			return false
	return entry.get("gravity", 0.0) > 0.0


static func _has_name_and_size(entry: Dictionary) -> bool:
	var radius: Variant = entry.get("radius")
	if not entry.get("name") is String or not radius is float:
		return false
	# "gravity" is optional: without it the planet does not pull.
	var gravity: Variant = entry.get("gravity", 0.0)
	if not gravity is float or not is_finite(gravity) or gravity < 0.0:
		return false
	return is_finite(radius) and radius > 0.0

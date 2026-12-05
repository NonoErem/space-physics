# Reads station definitions from a JSON file.
extends RefCounted

const Station := preload("res://core/station.gd")
const Planet := preload("res://core/planet.gd")


# Invalid entries are reported and left out. A station has "position", or "body"
# (the name of one of the planets given) and "offset" from its centre.
static func load_file(path: String, planets: Array[Planet] = []) -> Array[Station]:
	var stations: Array[Station] = []
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not data is Array:
		push_error("%s: expected a JSON list of stations" % path)
		return stations
	for entry: Variant in data:
		var body := _body_of(entry, planets)
		var key := "offset" if body != null else "position"
		if _is_valid(entry, key) and (body != null or not entry.has("body")) \
				and (body == null or _is_beside(entry[key], body)):
			var at: Array = entry[key]
			stations.append(Station.new(entry["name"], at[0], at[1], at[2], body))
		else:
			push_error("%s: invalid station %s" % [path, entry])
	return stations


# Outside the body, and near enough for it to carry ships there. Stations do not
# turn with a spinning body, so they must be above where ships follow its ground.
static func _is_beside(offset: Array, body: Planet) -> bool:
	var distance := sqrt(pow(offset[0], 2) + pow(offset[1], 2) + pow(offset[2], 2))
	# The whole docking range must be clear of the turning zone.
	var lowest := body.radius
	if body.spin_rate != 0.0:
		lowest += body.corotation_none + Station.DOCK_RANGE
	return distance > lowest and (body.parent == null or distance < body.influence)


static func _body_of(entry: Variant, planets: Array[Planet]) -> Planet:
	if entry is Dictionary and entry.get("body") is String:
		for planet in planets:
			if planet.name == entry["body"]:
				return planet
	return null


static func _is_valid(entry: Variant, key: String) -> bool:
	if not entry is Dictionary or not entry.get("name") is String:
		return false
	var position: Variant = entry.get(key)
	if not position is Array or position.size() != 3:
		return false
	for value: Variant in position:
		if not value is float or not is_finite(value):
			return false
	return true

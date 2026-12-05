# Reads the kinds of loose objects from a JSON file.
extends RefCounted

const ObjectKind := preload("res://core/object_kind.gd")


# Invalid entries are reported and left out.
static func load_file(path: String) -> Array[ObjectKind]:
	var kinds: Array[ObjectKind] = []
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not data is Array:
		push_error("%s: expected a JSON list of objects" % path)
		return kinds
	for entry: Variant in data:
		if not _is_valid(entry):
			push_error("%s: invalid object %s" % [path, entry])
			continue
		var kind := ObjectKind.new()
		kind.name = entry["name"]
		kind.is_sphere = entry["shape"] == "sphere"
		kind.size = Vector3(entry["size"][0], entry["size"][1], entry["size"][2])
		kind.mass = entry["mass"]
		kind.drag_area = entry["drag_area"]
		kind.bounce = entry.get("bounce", 0.0)
		kind.friction = entry.get("friction", 1.0)
		kind.spin_damp = entry.get("spin_damp", 0.0)
		kind.color = Color.html(entry.get("color", "ffffff"))
		kinds.append(kind)
	return kinds


static func _is_valid(entry: Variant) -> bool:
	if not entry is Dictionary or not entry.get("name") is String \
			or not entry.get("shape") in ["box", "sphere"]:
		return false
	var across: Variant = entry.get("size")
	if not across is Array or across.size() != 3:
		return false
	var positive: Array = across + [entry.get("mass")]
	for value: Variant in positive:
		if not value is float or not is_finite(value) or value <= 0.0:
			return false
	var others: Array = [entry.get("drag_area"), entry.get("bounce", 0.0),
			entry.get("friction", 1.0), entry.get("spin_damp", 0.0)]
	for value: Variant in others:
		if not value is float or not is_finite(value) or value < 0.0:
			return false
	var shade: Variant = entry.get("color", "ffffff")
	return shade is String and Color.html_is_valid(shade)

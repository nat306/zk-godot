extends RefCounted
# Reads hello.modoptions (PROTOCOL.md): the mod options changed from their defaults.

const MAX := 200
const MAX_TEXT := 512
const MAX_NOTES := 4000

# {"changed": [{"name", "value", "desc"}], opt. "notes"}; empty without a valid entry.
static func read(value) -> Dictionary:
	if not value is Dictionary or not value.get("changed") is Array:
		return {}
	var changed := []
	for entry in value["changed"].slice(0, MAX):
		if entry is Dictionary and entry.get("name") is String and entry.get("value") is String:
			var desc = entry.get("desc")
			changed.append({"name": entry["name"].left(MAX_TEXT), "value": entry["value"].left(MAX_TEXT),
				"desc": desc.left(MAX_TEXT) if desc is String else ""})
	if changed.is_empty():
		return {}
	var out := {"changed": changed}
	if value.get("notes") is String:
		out["notes"] = value["notes"].left(MAX_NOTES)
	return out

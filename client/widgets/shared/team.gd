extends RefCounted
# Teamfarbe einer Einheit, dieselbe wie in der Welt (view/unit_model.gd).

const UnitModel := preload("res://view/unit_model.gd")

# unit: mindestens "visibility" und "team".
static func color(unit: Dictionary) -> Color:
	return UnitModel.team_color(unit)

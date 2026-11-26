extends RefCounted
# Zuordnungstabelle defid -> Aussehen (ADR 0008). Schluessel sind engine-neutral (UnitDefs-Namen),
# die Werte gelten nur fuer diesen Godot-Client. Konvertierte Modelle kommen aus dem Manifest von
# assets-extern; alles andere bekommt einen eigenen Rueckfallkoerper (Laeufer, Gebaeude, Commander).

# Ruhehaltung und Gangbild je Modell (Grad um die Teil-x-Achse); eigene Werte, nicht aus den Spielskripten.
const POSES := {
	"shieldraid": {"thigh": 60.0, "knee": 0.0, "foot": 30.0, "swing": 34.0, "lift": 30.0, "bob": 1.6, "roll": 5.0,
		"cadence": 9.0},
	"shieldshield": {"thigh": 0.0, "knee": 0.0, "foot": 0.0, "swing": 22.0, "lift": 22.0, "bob": 1.0, "roll": 2.0,
		"cadence": 8.0},
}
const DEFAULT_POSE := {"thigh": 0.0, "knee": 0.0, "foot": 0.0, "swing": 26.0, "lift": 24.0, "bob": 1.2, "roll": 3.0,
	"cadence": 9.0}

# Feste Eintraege ohne konvertiertes Modell.
const LOOKS := {
	"factoryshield": {"kind": "building", "size": Vector2(112, 144)},
	"staticmex": {"kind": "building", "size": Vector2(48, 48), "style": "extractor"},
	"energysolar": {"kind": "building", "size": Vector2(80, 80), "style": "solar"},
	"staticcon": {"kind": "building", "size": Vector2(64, 64)},
	"staticradar": {"kind": "building", "size": Vector2(32, 32), "style": "mast"},
}
const BUILDING_PREFIXES := ["factory", "static", "energy", "turret", "plate", "striderhub", "athena"]
const SHIELDS := {"shieldshield": 350.0, "shieldfelon": 80.0}

# Liefert {"kind": "model"|"walker"|"building"|"commander"|"radar", "radius", "size", "shield", "pose", ...}.
# type_info: Katalogeintrag der Bridge (Fussabdruck, mobile) fuer Typen ohne Modell.
static func look(unit: Dictionary, assets: RefCounted, type_info := {}) -> Dictionary:
	var defid: String = unit.get("defid", "")
	if unit.get("visibility") == "radar":
		return {"kind": "radar", "radius": 16.0}
	var info: Dictionary = assets.model_info(defid) if assets != null and assets.ok() else {}
	var shield := float(info.get("shield_radius", 0.0)) if info.get("shield_radius") is float else 0.0
	if shield <= 0.0:
		shield = SHIELDS.get(defid, 0.0)
	if not info.is_empty():
		var kind := "building" if info.get("kind") == "building" else "walker"
		var foot := _vec2(info.get("footprint"), Vector2(32, 32))
		return {"kind": "model", "model": defid, "building": kind == "building",
			"radius": maxf(float(info.get("radius", 18.0)) if info.get("radius") is float else 18.0, foot.length() * 0.4),
			"size": foot, "shield": shield, "pose": POSES.get(defid, DEFAULT_POSE)}
	if LOOKS.has(defid):
		var fixed: Dictionary = LOOKS[defid].duplicate()
		fixed["radius"] = fixed["size"].length() * 0.45
		fixed["shield"] = shield
		return fixed
	if not type_info.is_empty() and not type_info["mobile"]:
		var size: Vector2 = type_info["footprint"]
		return {"kind": "building", "size": size, "radius": size.length() * 0.45, "shield": shield}
	for prefix in BUILDING_PREFIXES:
		if defid.begins_with(prefix):
			return {"kind": "building", "size": Vector2(64, 64), "radius": 29.0, "shield": shield}
	if defid.begins_with("dyn") or defid.contains("com"):
		return {"kind": "commander", "radius": 30.0, "shield": shield}
	return {"kind": "walker", "radius": 18.0, "shield": shield}

static func _vec2(v, fallback: Vector2) -> Vector2:
	if v is Array and v.size() == 2 and (v[0] is float or v[0] is int) and (v[1] is float or v[1] is int):
		return Vector2(clampf(v[0], 8, 1024), clampf(v[1], 8, 1024))
	return fallback

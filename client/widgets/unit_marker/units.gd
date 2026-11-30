extends RefCounted
# Unit types of ZK configs/unit_marker.lua by the category of unit_marker.lua GetUnitCategory, computed from the
# ZK unit definitions. OWNER: types whose marker names the owner (show_owner).

const CATEGORIES := {
	"Cloaking": ["athena", "cloaksnipe", "cloakheavyraid", "cloakjammer", "jumpbomb", "spiderantiheavy",
		"striderantiheavy", "striderscorpion"],
	"Heavies": ["jumpsumo", "spidercrabe", "tankheavyarty", "hoverarty", "amphassault", "tankheavyassault",
		"bomberassault", "bomberheavy"],
	"Striders": ["striderfunnelweb", "striderdante", "striderbantha", "shipcarrier", "gunshipkrow", "striderarty",
		"shipheavyarty", "subtacmissile", "striderdetriment"],
	"Structures": ["energyheavygeo", "energyfusion", "energysingu", "staticantinuke", "staticmissilesilo",
		"staticarty", "turretantiheavy", "turretheavy", "turretaaheavy"],
	"Superweapons": ["staticnuke", "staticheavyarty", "mahlazer", "zenith", "raveparty"],
	"Factories": ["factoryamph", "factorycloak", "factorygunship", "factoryhover", "factoryjump", "factoryplane",
		"factoryshield", "factoryship", "factoryspider", "factorytank", "factoryveh", "striderhub"],
	"Planetwars": ["pw_hq_attacker", "pw_hq_defender", "pw_hq_attacker_extra", "pw_hq_defender_extra", "pw_generic"],
	"Chicken": ["chicken_dragon", "chickenflyerqueen", "chickenlandqueen", "roost", "chickenspire"],
}
const OWNER := ["athena", "factoryamph", "factorycloak", "factorygunship", "factoryhover", "factoryjump",
	"factoryplane", "factoryshield", "factoryship", "factoryspider", "factorytank", "factoryveh"]
# Name prefixes of the generated PlanetWars structures (gamedata/planetwars/pw_structuredefs.lua).
const GENERATED := ["pw_", "generic_"]

# All types of a category; the catalog adds the generated PlanetWars structures it knows.
static func of(category: String, known: Array) -> Array:
	var out: Array = CATEGORIES[category].duplicate()
	if category == "Planetwars":
		for def in known:
			if GENERATED.any(func(p): return def.begins_with(p)) and not def in out:
				out.append(def)
	return out

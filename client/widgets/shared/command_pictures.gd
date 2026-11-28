# Action name of a command -> original Zero-K picture in the foreign assets (W9: only shared/ translates
# picture names; the repository holds no picture).
# Paths below luaui/images/commands/ without suffix (foreign assets only, else the drawn symbol applies).
# Mapping: Zero-K v1.14.10.3 LuaUI/Configs/integral_menu_config.lua (commandDisplayConfig), action names from
# LuaRules/Gadgets (cmdDesc "action", lower case); "techup" from Configs/ModCommands/tech_up.lua.

const PICTURES := {
	"setferry": "bold/ferry", "setfirezone": "bold/capture", "cancelfirezone": "bold/stop",
	"rawmove": "bold/move", "move": "bold/move", "fight": "bold/fight", "patrol": "bold/patrol",
	"attack": "bold/attack", "stop": "bold/cancel", "repair": "bold/repair", "reclaim": "bold/reclaim",
	"resurrect": "bold/resurrect", "guard": "bold/guard", "areaguard": "bold/guard", "wait": "bold/wait",
	"manualfire": "bold/dgun", "airmanualfire": "bold/dgun", "areaattack": "bold/areaattack", "areamex": "bold/mex",
	"areaterramex": "bold/mex", "jump": "bold/jump", "loadunits": "bold/load", "unloadunits": "bold/unload",
	"buildplate": "bold/buildplate", "find_pad": "bold/rearm", "findpad": "bold/rearm",
	"exclude_pad": "bold/excludeairpad", "excludepad": "bold/excludeairpad", "field_fac_select": "bold/fac_select",
	"embark": "bold/embark", "disembark": "bold/disembark", "settarget": "bold/settarget",
	"settargetcircle": "bold/settarget", "canceltarget": "bold/canceltarget", "evacuate": "bold/drop_beacon",
	"placebeacon": "bold/drop_beacon", "upgradecommstop": "bold/cancelupgrade", "stopproduction": "bold/stopbuild",
	"globalbuildcancel": "bold/stopbuild", "recalldrones": "bold/recall_drones", "techup": "bold/tech_up",
	"rampground": "ramp", "levelground": "level", "raiseground": "raise", "smoothground": "smooth",
	"restoreground": "restore", "bumpifyground": "bumpy"}
# State -> one picture per value below states/ (same order as there). Different number of values: no picture.
const STATE_PICTURES := {"wantonoff": ["off", "on"], "unitai": ["bulb_off", "bulb_on"],
	"loopattack": ["plane_strafe_on", "plane_strafe_off"], "firetowards": ["shoot_towards_off", "shoot_towards_on"],
	"fireatshields": ["ward_off", "ward_on"], "repeat": ["repeat_off", "repeat_on"],
	"wantcloak": ["cloak_off", "cloak_on"], "cloak_shield": ["areacloak_off", "areacloak_on"],
	"priority": ["wrench_low", "wrench_med", "wrench_high"],
	"miscpriority": ["wrench_low_other", "wrench_med_other", "wrench_high_other"],
	"autoassist": ["autoassist_off", "autoassist_on"], "autocalltransport": ["auto_call_off", "auto_call_on"],
	"movestate": ["move_hold", "move_engage", "move_roam"], "firestate": ["fire_hold", "fire_return", "fire_atwill"],
	"preventbait": ["bait_off_alternate", "bait_1", "bait_2", "bait_3", "bait_4"],
	"retreat": ["retreat_off", "retreat_30", "retreat_60", "retreat_90"], "idlemode": ["fly_on", "fly_off"],
	"apflystate": ["fly_on", "fly_off"],
	"divestate": ["divebomb_off", "divebomb_shield", "divebomb_attack", "divebomb_always"],
	"killsubordinates": ["capturekill_off", "capturekill_on"], "goostate": ["goo_off", "goo_on", "goo_cloak"],
	"disableattack": ["disableattack_off", "disableattack_on"], "pushpull": ["pull_alt", "push_alt"],
	"dontfireatradar": ["stealth_on", "stealth_off"],
	"preventoverkill": ["overkill_off", "overkill_auto_target", "overkill_fire_at_will",
		"overkill_on_except_single", "overkill_on"],
	"trajectory": ["traj_low", "traj_high"], "airstrafe": ["strafe_off", "strafe_on"],
	"floatstate": ["amph_sink", "amph_attack", "amph_float"],
	"selection_rank": ["selection_rank_0", "selection_rank_1", "selection_rank_2", "selection_rank_3"],
	"formation_rank": ["formation_rank_0", "formation_rank_1", "formation_rank_2", "formation_rank_3"],
	"toggledrones": ["drones_off", "drones_on"]}

# Picture name of a command or, for a state, of its current value; "" without mapping.
static func picture(action: String, value := -1, count := 0) -> String:
	var name := action.to_lower()
	if value < 0:
		return PICTURES.get(name, "")
	var files: Array = STATE_PICTURES.get(name, [])
	return "states/" + files[value] if files.size() == count and value < count else ""

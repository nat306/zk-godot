extends "res://play_test.gd"
# --commander-test: Commanderwahl gegen die Mock-Szene skirmish mit --pregame (tests/test_client.py), ueber
# echte Mausereignisse: genaue Nachrichten, Haken nach Bestaetigung, Ende mit Spielbeginn. Exit 0 nur,
# wenn alles gilt.

const RECON := "dyntrainer_recon"
const ASSAULT := "dyntrainer_assault"

func _message(id: String) -> Dictionary:
	return {"protocol_version": WorldState.PROTOCOL_VERSION, "msg": "commander", "commander": id}

func _choice(id: String) -> Control:
	for t in main.host.widget("commander_select").panel.card.tiles:
		if t.id == id:
			return t
	return null

func _center(control: Control) -> Vector2:
	return control.get_global_rect().get_center()

func _marks() -> Array:
	return main.host.widget("commander_select").panel.card.tiles.map(func(t): return t.mark)

func _run() -> void:
	await _until(func(): return state.commanders.open and not state.catalog.units.is_empty(),
		"Wahl offen und Katalog da", 90.0)
	if failed:
		return
	await _frames(10)
	_check(main.host.errors.is_empty(), "Widgets geladen: %s" % [main.host.errors])
	var view_panel: Control = main.host.widget("commander_select").panel
	var card: Control = view_panel.card
	_check(state.phase == "pregame" and card.is_visible_in_tree() and not view_panel.reopen.visible,
		"Fenster vor Spielbeginn offen")
	_check(card.tiles.map(func(t): return t.id) == [ASSAULT, RECON, "dyntrainer_strike", "dyntrainer_support"]
		and card.tiles.map(func(t): return t.label) == ["Guardian", "Recon", "Strike", "Engineer"],
		"vier Trainer in Zero-K-Reihenfolge mit Namen")
	_check(card.tiles.map(func(t): return t.role) == ["defence", "move", "fight", "repair"], "Rollenzeichen")
	_check(_marks() == ["", "", "default", ""], "blasser Haken an der Vorgabe: %s" % [_marks()])
	_check(Rect2(Vector2.ZERO, view_panel.size).encloses(card.get_global_rect()), "Fenster im Bild")
	await _shot("commander_open")
	await _click(card.global_position + Vector2(60, 12))
	_check(card.visible and sent.is_empty() and selects.is_empty(), "Klick auf die Flaeche sendet nichts")
	await _click(_center(_choice(RECON)), MOUSE_BUTTON_RIGHT)
	_check(card.visible and sent.is_empty(), "Rechtsklick waehlt nicht")
	await _click(_center(view_panel.close_button))
	_check(not card.visible and view_panel.reopen.is_visible_in_tree() and sent.is_empty(),
		"Kreuz klappt ohne Wahl ein")
	await _click(_center(view_panel.reopen))
	_check(card.visible and not view_panel.reopen.visible and sent.is_empty(), "Randkachel oeffnet wieder")
	_check(not main.host.widget("commander_select").api.intents.choose_commander("dyntrainer_knight")
		and sent.is_empty(), "nicht angebotene Wahl sendet nichts")
	await _click(_center(_choice(RECON)))
	_check(sent == [_message(RECON)] and selects.is_empty(), "genau eine Nachricht: %s" % [sent])
	_check(not card.visible and view_panel.reopen.visible, "nach der Wahl eingeklappt")
	await _until(func(): return state.commanders.chosen == RECON, "Bridge bestaetigt die Wahl", 10.0)
	_check(_marks() == ["", "chosen", "", ""] and view_panel.reopen.icon == "move",
		"Haken an der Wahl, Randkachel zeigt die Rolle: %s" % [_marks()])
	await _click(_center(view_panel.reopen))
	await _shot("commander_chosen")
	await _click(_center(_choice(ASSAULT)))
	_check(sent == [_message(RECON), _message(ASSAULT)], "Umwahl sendet die neue Wahl: %s" % [sent])
	await _until(func(): return state.commanders.chosen == ASSAULT, "Umwahl bestaetigt", 10.0)
	await _until(func(): return state.phase == "running" and not state.commanders.open, "Spielbeginn", 90.0)
	await _frames()
	_check(not card.visible and not view_panel.reopen.visible, "nach Spielbeginn nichts mehr zu sehen")
	_check(not main.host.widget("commander_select").api.intents.choose_commander(RECON) and sent.size() == 2,
		"nach Spielbeginn sendet nichts")
	await _until(func(): return state.units.has(101), "eigener Commander da", 10.0)
	_check(state.units[101]["defid"] == ASSAULT + "_base", "gewaehlter Commander steht: %s" % [state.units[101]])
	_check(rejected.is_empty(), "keine Ablehnung: %s" % [rejected])
	_spectator()
	await _shot("commander_running")
	if not failed:
		print("TEST OK: %d Pruefungen, %d Befehle" % [checks, sent.size()])
		get_tree().quit(0)

# Zuschauer: selbst eine (fehlerhaft) offene Wahl ergibt keine Nachricht.
func _spectator() -> void:
	var other: RefCounted = WorldState.new()
	var offer := {"protocol_version": WorldState.PROTOCOL_VERSION, "msg": "commanders", "open": true,
		"options": [{"id": RECON, "def": RECON + "_base", "name": "Recon", "chassis": "recon"}], "default": RECON}
	other.handle(offer)
	_check(other.commander_message(RECON) == _message(RECON), "Spieler: Nachricht")
	other.spectator = true
	_check(other.commander_message(RECON).is_empty(), "Zuschauer: keine Nachricht")

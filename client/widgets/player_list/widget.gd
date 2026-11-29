extends "res://widgets/host/api_widget.gd"
# Player list: who plays on which side, with state, ping and CPU load, and a button on allies that hands them
# the selected units (second press confirms).

const View := preload("res://widgets/player_list/panel.gd")

var panel: View

func start() -> void:
	panel = View.new()
	api.screen.add_child(panel)
	panel.folded.connect(func(): api.set_setting("folded", api.setting("folded") != true))
	panel.give.connect(_give)
	api.state.players_changed.connect(_refresh)
	api.state.selection_changed.connect(_selection)
	api.setting_changed.connect(func(_key): _refresh())
	_selection()
	_refresh()

func _give(team: int, player: int) -> void:
	if api.intents.share("units", team, player, 0, api.state.selected):
		api.intents.select([])

func _selection() -> void:
	panel.show_selection(api.state.selected.size())

func _refresh() -> void:
	panel.show_players(api.state.players, api.state.my_ally_team, api.setting("folded") == true)

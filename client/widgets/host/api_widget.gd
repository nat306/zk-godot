extends Node
# Basisklasse jedes Widgets (widgets/<id>/widget.gd). Der Host setzt api, haengt den Knoten ein und ruft
# start(); vor dem Abbau ruft er stop(). Flaeche: api.screen. Knoten, Bindungen und Verbindungen ueber die
# api raeumt der Host selbst weg.

var api: RefCounted  # res://widgets/host/api.gd

func start() -> void:
	pass

func stop() -> void:
	pass

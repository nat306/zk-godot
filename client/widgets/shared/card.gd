extends Control
# Glasflaeche eines Menueteils mit angedeuteten Plaetzen. Faengt die Maus, damit Klicks nicht die Welt treffen.

const Style := preload("res://widgets/shared/style.gd")

var slots: Array[Rect2] = []  # leere Plaetze bleiben als Andeutung sichtbar

func _init(rect := Rect2()) -> void:
	position = rect.position
	size = rect.size
	mouse_filter = Control.MOUSE_FILTER_STOP

# Kinder sofort entfernen, damit alte Knoepfe keine Klicks mehr bekommen.
func clear() -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	slots.clear()
	queue_redraw()

func _draw() -> void:
	Style.panel(self, Rect2(Vector2.ZERO, size))
	for slot in slots:
		Style.box(self, slot, Style.SLOT)

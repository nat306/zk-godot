# ADR 0001: Recoil simuliert, Godot stellt nur dar

Status: angenommen

## Entscheidung

Recoil führt die gesamte Simulation aus. Godot stellt den Zustand nur dar und sendet Befehle. Es gibt keine zweite Simulation in Godot. Am synchronisierten Zero-K-Code wird nichts geändert; die Bridge liest nur und reicht Befehle über die vorhandenen Wege ein.

## Folgen

Der Client kann keine Spielregeln verletzen und keinen Desync auslösen. Die Darstellung hängt vom Takt der Bridge ab.

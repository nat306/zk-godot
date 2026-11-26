# ADR 0003: Plattformneutral

Status: angenommen

## Entscheidung

Es gibt ein Godot-Projekt (Version 4.7.2) für alle Plattformen. Der Mac ist nur Testgerät, keine Entwicklungsplattform. Keine festen Pfade: Orte kommen aus Konfiguration, Umgebung oder Argumenten. Plattformspezifisches liegt nur in launcher/macos und launcher/windows.

## Folgen

Pfade und Starter sind je Plattform zu testen; der Code im Client bleibt plattformfrei.

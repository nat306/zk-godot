# spring-headless fuer macOS arm64 (ZKG-80)

Stand: Bauweg vorbereitet, **noch nie ausgefuehrt**. Quellen: Mac-Fork `199b752`, Engine-Version 2026.07.04
(Recherche ZKG-34 und ZKG-72 Abschnitt 6). Homebrew-Versionen sind nicht gepinnt; jeder Lauf haelt sie in
`toolchain.txt` fest.

## Lauf
GitHub > Actions > "spring-headless macOS arm64" > Run workflow (Zweig `main`). Nur Handstart.
Ergebnis: Artefakt `spring-headless-arm64-<Lauf>` (3 Tage) mit `.tar.gz`, `SHA256SUMS` und `logs/`.
Die Pruefsummen stehen zusaetzlich in der Zusammenfassung des Laufs.

## Kosten
macos-26 etwa 0,062 USD je Minute, `timeout-minutes: 60`, also hoechstens 3,72 USD je Lauf.
Hoechstens 3 volle Laeufe im Budget von 12 USD. Ein Abbruch behaelt den ccache fuer den naechsten Lauf.

## Grenzen
Keine Chili-Patches (Menuemasse headless falsch). Kein Skirmish-KI-Modul im Paket. Mehrspieler-Synchronitaet ungeprueft.

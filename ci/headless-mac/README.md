# spring-headless fuer macOS arm64 (ZKG-80)

Stand: zwei Bauwege vorbereitet, **noch nie ausgefuehrt**. Quellen: Mac-Fork `199b752`, Engine-Version 2026.07.04
(Recherche ZKG-34 und ZKG-72 Abschnitt 6). Homebrew-Versionen sind nicht gepinnt; jeder Lauf haelt sie in
`toolchain.txt` fest.

## Lokal auf dem Mac (aktueller Weg)
Konto `teambuild`, ohne sudo, alles unter `/Users/teambuild/zk-godot-test/headless`. Erst nach Review und nur im
Umfang der ADR-0007-Ergaenzung. `build.sh`, `headless-apple.cmake`, `package.py`, `sandbox.sb` und
`start-local.sh` liegen dort in `src/`.

```
H=/Users/teambuild/zk-godot-test/headless/src/start-local.sh
/bin/bash $H precheck       # Werkzeuge, Platz, kein Zero-K/spring, Sandbox-Probe
/bin/bash $H start fetch    # nur Quellen holen (mit Netz)
/bin/bash $H start build    # bauen und packen (ohne Netz), ueberlebt das Ende der SSH-Sitzung
/bin/bash $H status         # Log-Ende, belegter und freier Platz
/bin/bash $H stop           # eigenen Lauf abbrechen
```

Einstellbar: `BUILD_JOBS` (1-3, Standard 2), `MAX_HOURS` (Standard 8). Log: `headless/state/run-*.log`, letzte Zeile
`DONE rc=<n>`; 75 = Spiel gestartet, 74 = Platz knapp, 124 = Zeitgrenze, 143 = `stop`.
Ergebnis: `headless/work/out/` und `headless/work/logs/`. Platz: Start ab 20 GB frei, Abbruch unter 5 GB.
Rueckweg: `stop`, `status` zeigt keinen Lauf, dann `rm -rf /Users/teambuild/zk-godot-test/headless`.

## GitHub (zurzeit ohne Kontingent)
GitHub > Actions > "spring-headless macOS arm64" > Run workflow (Zweig `main`). Nur Handstart.
Ergebnis: Artefakt `spring-headless-arm64-<Lauf>` (3 Tage) mit `.tar.gz`, `SHA256SUMS` und `logs/`.
Die Pruefsummen stehen zusaetzlich in der Zusammenfassung des Laufs.
macos-26 etwa 0,062 USD je Minute, `timeout-minutes: 60`, also hoechstens 3,72 USD je Lauf.
Hoechstens 3 volle Laeufe im Budget von 12 USD. Ein Abbruch behaelt den ccache fuer den naechsten Lauf.

## Grenzen
Keine Chili-Patches (Menuemasse headless falsch). Kein Skirmish-KI-Modul im Paket. Mehrspieler-Synchronitaet ungeprueft.
